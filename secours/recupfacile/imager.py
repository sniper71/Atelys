"""Copie sécurisée d'un disque vers un fichier image.

Principe (inspiré de GNU ddrescue) :
  1. Passe rapide : on copie par gros blocs. Dès qu'un bloc échoue, on le note
     « à reprendre » et on saute plus loin pour ne pas user un disque fragile.
  2. Passe fine : on relit les zones à reprendre secteur par secteur.
  3. Nouvelles tentatives sur les secteurs encore illisibles.

Le disque source n'est JAMAIS ouvert en écriture. Une carte (fichier .map,
JSON) est enregistrée régulièrement : on peut arrêter et reprendre plus tard.
Les secteurs illisibles sont laissés à zéro dans l'image.
"""
from __future__ import annotations

import json
import os
import threading
import time
from dataclasses import dataclass
from typing import Callable, List, Optional

# États d'une zone
UNTRIED = "?"   # pas encore lue
PENDING = "*"   # erreur lors de la passe rapide, à relire finement
BAD = "-"       # illisible après relecture fine
GOOD = "+"      # copiée

MIB = 1024 * 1024


class RegionMap:
    """Liste triée de zones [début, fin) avec un état, fusionnées si possible."""

    def __init__(self, size: int):
        self.size = size
        self.regions: List[list] = [[0, size, UNTRIED]] if size > 0 else []

    def set(self, start: int, end: int, status: str) -> None:
        end = min(end, self.size)
        if start >= end:
            return
        out = []
        for s, e, st in self.regions:
            if e <= start or s >= end:
                out.append([s, e, st])
                continue
            if s < start:
                out.append([s, start, st])
            if e > end:
                out.append([end, e, st])
        out.append([start, end, status])
        out.sort(key=lambda r: r[0])
        merged: List[list] = []
        for r in out:
            if merged and merged[-1][2] == r[2] and merged[-1][1] == r[0]:
                merged[-1][1] = r[1]
            else:
                merged.append(r)
        self.regions = merged

    def of(self, status: str) -> List[tuple]:
        return [(s, e) for s, e, st in self.regions if st == status]

    def total(self, status: str) -> int:
        return sum(e - s for s, e in self.of(status))

    def to_json(self) -> dict:
        return {"size": self.size, "regions": self.regions}

    @classmethod
    def from_json(cls, data: dict) -> "RegionMap":
        m = cls(data["size"])
        m.regions = [list(r) for r in data["regions"]]
        return m


class RawSource:
    """Lecture seule d'un disque physique (\\\\.\\PhysicalDriveN) ou d'un fichier."""

    def __init__(self, path: str, sector_size: int = 512):
        self.path = path
        self.sector_size = sector_size
        flags = os.O_RDONLY | getattr(os, "O_BINARY", 0)
        self.fd = os.open(path, flags)

    def read_at(self, offset: int, length: int) -> bytes:
        os.lseek(self.fd, offset, os.SEEK_SET)
        data = os.read(self.fd, length)
        if len(data) != length:
            raise OSError(f"lecture incomplète à {offset}")
        return data

    def close(self) -> None:
        try:
            os.close(self.fd)
        except OSError:
            pass


@dataclass
class Progress:
    phase: str          # texte affichable
    copied: int         # octets lus avec succès
    bad: int            # octets illisibles ou en attente
    total: int
    rate: float         # octets/s (moyenne récente)
    eta: Optional[float]

    @property
    def percent(self) -> float:
        return 100.0 * (self.copied + self.bad) / self.total if self.total else 100.0


class Imager:
    def __init__(
        self,
        source,                 # objet avec read_at(offset, length) et sector_size
        size: int,
        image_path: str,
        map_path: Optional[str] = None,
        block_size: int = MIB,
        retries: int = 1,
        on_progress: Optional[Callable[[Progress], None]] = None,
    ):
        self.src = source
        self.size = size
        self.sector = getattr(source, "sector_size", 512)
        self.block = max(self.sector, block_size - block_size % self.sector)
        self.image_path = image_path
        self.map_path = map_path or image_path + ".map"
        self.retries = retries
        self.on_progress = on_progress
        self.cancel = threading.Event()
        self._last_save = 0.0
        self._rate_window: list = []
        self.map = self._load_map()

    # ------------------------------------------------------------ carte
    def _load_map(self) -> RegionMap:
        if os.path.exists(self.map_path) and os.path.exists(self.image_path):
            with open(self.map_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            if data.get("size") == self.size:
                m = RegionMap.from_json(data)
                # une relecture interrompue reprend proprement
                return m
        return RegionMap(self.size)

    def save_map(self) -> None:
        tmp = self.map_path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self.map.to_json(), f)
        os.replace(tmp, self.map_path)
        self._last_save = time.monotonic()

    # ------------------------------------------------------------ progrès
    def _report(self, phase: str, force: bool = False) -> None:
        now = time.monotonic()
        if not force and now - getattr(self, "_last_report", 0.0) < 0.25:
            return
        self._last_report = now
        copied = self.map.total(GOOD)
        self._rate_window.append((now, copied))
        self._rate_window = [p for p in self._rate_window if now - p[0] <= 10]
        t0, c0 = self._rate_window[0]
        rate = (copied - c0) / (now - t0) if now > t0 else 0.0
        remaining = self.map.total(UNTRIED)
        eta = remaining / rate if rate > 0 else None
        bad = self.map.total(BAD) + self.map.total(PENDING)
        if self.on_progress:
            self.on_progress(Progress(phase, copied, bad, self.size, rate, eta))
        if now - self._last_save > 5:
            self.save_map()

    # ------------------------------------------------------------ passes
    def run(self) -> RegionMap:
        mode = "r+b" if os.path.exists(self.image_path) else "w+b"
        with open(self.image_path, mode) as out:
            out.truncate(self.size)
            try:
                self._fast_pass(out)
                self._fine_pass(out, PENDING, "Relecture fine des zones difficiles")
                for i in range(self.retries):
                    if not self.map.of(BAD):
                        break
                    self._fine_pass(out, BAD, f"Nouvelle tentative {i + 1}/{self.retries}")
            finally:
                out.flush()
                self.save_map()
        self._report("Terminé" if not self.cancel.is_set() else "Interrompu", force=True)
        return self.map

    def _fast_pass(self, out) -> None:
        skip = self.block
        for start, end in list(self.map.of(UNTRIED)):
            pos = start
            while pos < end and not self.cancel.is_set():
                n = min(self.block, end - pos)
                try:
                    data = self.src.read_at(pos, n)
                except OSError:
                    # zone abîmée : on la met de côté et on saute devant,
                    # de plus en plus loin si les erreurs s'enchaînent
                    jump = min(end, pos + n + skip)
                    self.map.set(pos, jump, PENDING)
                    pos = jump
                    skip = min(skip * 2, 64 * self.block)
                    self._report("Copie rapide (zones abîmées mises de côté)")
                    continue
                out.seek(pos)
                out.write(data)
                self.map.set(pos, pos + n, GOOD)
                pos += n
                skip = self.block
                self._report("Copie rapide")

    def _fine_pass(self, out, status: str, phase: str) -> None:
        for start, end in list(self.map.of(status)):
            pos = start
            while pos < end and not self.cancel.is_set():
                n = min(self.sector, end - pos)
                try:
                    data = self.src.read_at(pos, n)
                    out.seek(pos)
                    out.write(data)
                    self.map.set(pos, pos + n, GOOD)
                except OSError:
                    self.map.set(pos, pos + n, BAD)
                pos += n
                self._report(phase)


def same_target(source_path: str, image_path: str) -> bool:
    """Vrai si l'image désignée est le disque source lui-même."""
    return os.path.normcase(os.path.abspath(source_path)) == os.path.normcase(
        os.path.abspath(image_path)
    )
