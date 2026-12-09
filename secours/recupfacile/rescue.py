"""Sauvetage automatique de tous les fichiers personnels d'un PC.

Fonctionne dans deux situations :
  * depuis la clé de démarrage (Linux) : les partitions Windows sont montées
    en LECTURE SEULE, y compris si Windows est en veille prolongée ou si la
    partition est chiffrée par BitLocker (avec la clé de récupération) ;
  * depuis un autre Windows, le disque du PC en panne étant branché en USB.

Ce qui est sauvé, pour chaque utilisateur : Bureau, Documents, Images, Vidéos,
Musique, Téléchargements, Favoris, dossiers OneDrive présents sur le disque,
Corbeille, favoris des navigateurs, fichiers Outlook (.pst) et Thunderbird.
En option, une recherche élargie récupère aussi les photos, vidéos et documents
rangés ailleurs sur le disque (hors dossiers de Windows et des programmes).
"""
from __future__ import annotations

import glob
import ntpath
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime
from typing import Callable, Dict, List, Optional

from .disks import Disk, Partition, human_size
from .results import CATEGORIES, category_of

MOUNT_BASE = "/mnt/recupfacile"

PERSONAL_DIRS = {
    "Desktop": "Bureau", "Documents": "Documents", "Pictures": "Images", "Videos": "Vidéos",
    "Music": "Musique", "Downloads": "Téléchargements", "Favorites": "Favoris",
    "Contacts": "Contacts", "Saved Games": "Jeux sauvegardés", "Links": "Liens",
}
APP_DATA = {  # motif relatif au profil -> dossier de destination
    "AppData/Local/Google/Chrome/User Data/*/Bookmarks": "Navigateurs/Chrome",
    "AppData/Local/Microsoft/Edge/User Data/*/Bookmarks": "Navigateurs/Edge",
    "AppData/Roaming/Mozilla/Firefox/Profiles/*/places.sqlite": "Navigateurs/Firefox",
    "AppData/Local/Microsoft/Outlook/*.pst": "E-mails/Outlook",
    "AppData/Roaming/Thunderbird/Profiles": "E-mails/Thunderbird",
    "AppData/Roaming/Microsoft/Signatures": "E-mails/Signatures Outlook",
    "AppData/Roaming/Microsoft/Sticky Notes": "Pense-bêtes",
    "AppData/Local/Packages/Microsoft.MicrosoftStickyNotes_8wekyb3d8bbwe/LocalState": "Pense-bêtes",
}
SKIP_USERS = {"default", "default user", "all users", "defaultuser0", "defaultuser100000",
              "wdagutilityaccount", "desktop.ini"}
SKIP_FILES = {"desktop.ini", "thumbs.db", "ntuser.dat", "iconcache.db"}
SKIP_EXT = {".lnk", ".tmp", ".crdownload", ".part"}
WIDE_EXCLUDE = {"windows", "program files", "program files (x86)", "programdata", "users",
                "$recycle.bin", "system volume information", "recovery", "$winreagent",
                "$windows.~bt", "$windows.~ws", "msocache", "intel", "amd", "nvidia", "perflogs",
                "config.msi", "boot", "efi", "$sysreset", "onedrivetemp", "windows.old"}
WIDE_EXTS = set().union(*(CATEGORIES[c] for c in ("Photos", "Vidéos", "Musique", "Documents", "E-mails")))


# ---------------------------------------------------------------- utilitaires
def ci_path(base: str, *parts: str) -> Optional[str]:
    """Chemin insensible à la casse (Linux voit NTFS en sensible à la casse)."""
    cur = base
    for part in parts:
        target = os.path.join(cur, part)
        if os.path.exists(target):
            cur = target
            continue
        try:
            match = next((e for e in os.listdir(cur) if e.lower() == part.lower()), None)
        except OSError:
            return None
        if match is None:
            return None
        cur = os.path.join(cur, match)
    return cur


def long_path(p: str) -> str:
    if sys.platform == "win32" and not p.startswith("\\\\?\\"):
        p = os.path.abspath(p)
        return "\\\\?\\UNC\\" + p[2:] if p.startswith("\\\\") else "\\\\?\\" + p
    return p


def safe_name(s: str) -> str:
    return re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", s).strip(" .") or "sans_nom"


def is_cloud_only(st: os.stat_result) -> bool:
    attrs = getattr(st, "st_file_attributes", 0)
    return bool(attrs & (0x400000 | 0x40000 | 0x1000))  # RECALL_ON_DATA_ACCESS / RECALL_ON_OPEN / OFFLINE


# ---------------------------------------------------------------- montage (Linux)
class MountError(Exception):
    pass


class BitLockerLocked(MountError):
    pass


class Mounter:
    """Monte les partitions en lecture seule et les démonte à la fin."""

    def __init__(self, base: str = MOUNT_BASE):
        self.base = base
        self.mounted: List[str] = []      # dans l'ordre de montage
        self.dislocker: List[str] = []

    def _run(self, cmd: List[str]) -> subprocess.CompletedProcess:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=120)

    def mount_writable(self, part: Partition) -> str:
        """Monte un disque de DESTINATION en écriture (jamais le disque à sauver)."""
        if part.mountpoints:
            return part.mountpoints[0]
        target = os.path.join(self.base, "destination_" + safe_name(os.path.basename(part.device)))
        os.makedirs(target, exist_ok=True)
        fs = part.filesystem.lower()
        cmd = (["mount", "-t", "ntfs-3g", part.device, target] if fs == "ntfs"
               else ["mount", "-o", "utf8", part.device, target] if fs == "vfat"
               else ["mount", part.device, target])
        r = self._run(cmd)
        if r.returncode != 0:
            msg = (r.stderr or r.stdout).strip()
            if "busy" in msg.lower() and part.label == "Ventoy":
                raise MountError("Sur cet ordinateur, la clé Atelys Secours ne peut pas recevoir de fichiers. "
                                 "Branchez un disque externe et choisissez-le.")
            if "hibernat" in msg.lower() or "unclean" in msg.lower():
                raise MountError("Ce disque contient un Windows en veille prolongée ou mal arrêté : "
                                 "impossible d'y écrire sans risque. Choisissez un autre disque.")
            raise MountError(f"Impossible d'ouvrir {part.device} en écriture : {msg}")
        self.mounted.append(target)
        part.mountpoints = [target]
        return target

    def mount(self, part: Partition, bitlocker_key: str = "") -> str:
        if part.mountpoints:
            return part.mountpoints[0]
        name = safe_name(os.path.basename(part.device))
        target = os.path.join(self.base, name)
        os.makedirs(target, exist_ok=True)
        source = part.device
        fs = part.filesystem.lower()

        if fs == "bitlocker":
            if not bitlocker_key:
                raise BitLockerLocked(part.device)
            bl_dir = os.path.join(self.base, f"bitlocker_{name}")
            os.makedirs(bl_dir, exist_ok=True)
            key = bitlocker_key.strip().replace(" ", "")
            opt = f"-p{key}" if re.fullmatch(r"(\d{6}-){7}\d{6}", key) else f"-u{bitlocker_key}"
            r = self._run(["dislocker", "-r", "-V", part.device, opt, "--", bl_dir])
            if r.returncode != 0:
                raise MountError("Clé BitLocker refusée ou partition illisible.")
            self.dislocker.append(bl_dir)
            source, fs = os.path.join(bl_dir, "dislocker-file"), "ntfs"

        attempts = {
            "ntfs": [["mount", "-t", "ntfs-3g", "-o", "ro,loop" if source.endswith("dislocker-file") else "ro",
                      source, target],
                     ["mount", "-t", "ntfs3", "-o", "ro,force", source, target]],
            "exfat": [["mount", "-t", "exfat", "-o", "ro", source, target]],
            "vfat": [["mount", "-t", "vfat", "-o", "ro,utf8", source, target]],
        }.get(fs, [["mount", "-o", "ro", source, target]])
        last = ""
        for cmd in attempts:
            r = self._run(cmd)
            if r.returncode == 0:
                self.mounted.append(target)
                part.mountpoints = [target]
                return target
            last = (r.stderr or r.stdout).strip()
        raise MountError(f"Impossible d'ouvrir la partition {part.device} : {last}")

    def unmount_all(self) -> None:
        for t in reversed(self.mounted):
            self._run(["umount", t])
        for d in reversed(self.dislocker):
            self._run(["umount", d])
        self.mounted.clear()
        self.dislocker.clear()


# ---------------------------------------------------------------- détection
@dataclass
class Source:
    """Une partition lisible : installation Windows ou simple disque de données."""
    root: str
    title: str
    kind: str                     # "windows" ou "data"
    users: List[str] = field(default_factory=list)
    old_windows_users: List[str] = field(default_factory=list)


def inspect_root(root: str, title: str) -> Optional[Source]:
    users_dir = ci_path(root, "Users")
    if ci_path(root, "Windows", "System32") and users_dir:
        src = Source(root, title, "windows")
        src.users = list_users(users_dir)
        old = ci_path(root, "Windows.old", "Users")
        if old:
            src.old_windows_users = list_users(old)
        return src
    try:
        entries = [e for e in os.listdir(root) if e.lower() not in WIDE_EXCLUDE]
    except OSError:
        return None
    return Source(root, title, "data") if entries else None


def list_users(users_dir: str) -> List[str]:
    try:
        names = sorted(os.listdir(users_dir), key=str.lower)
    except OSError:
        return []
    return [n for n in names if n.lower() not in SKIP_USERS and os.path.isdir(os.path.join(users_dir, n))]


def find_sources(disk: Disk, mounter: Optional[Mounter], keys: Dict[str, str]) -> tuple:
    """Renvoie (sources trouvées, partitions BitLocker verrouillées, erreurs)."""
    sources: List[Source] = []
    locked: List[Partition] = []
    errors: List[str] = []
    for p in disk.partitions:
        if p.size < 512 * 1024 * 1024:            # petites partitions système (EFI, MSR…)
            continue
        title = f"{p.letter}:" if p.letter else (p.label or os.path.basename(p.device) or f"partition {p.number}")
        title += f" ({human_size(p.size)})"
        root = ""
        if p.letter:
            root = f"{p.letter}:\\"
        elif mounter is not None and p.device:
            try:
                root = mounter.mount(p, keys.get(p.device, ""))
            except BitLockerLocked:
                locked.append(p)
                continue
            except MountError as exc:
                errors.append(str(exc))
                continue
        if root:
            src = inspect_root(root, title)
            if src:
                sources.append(src)
    return sources, locked, errors


# ---------------------------------------------------------------- plan de copie
@dataclass
class CopyItem:
    src: str
    rel: str          # chemin relatif dans la destination
    size: int


@dataclass
class Plan:
    items: List[CopyItem] = field(default_factory=list)
    cloud_only: int = 0
    per_group: Dict[str, List[int]] = field(default_factory=dict)   # groupe -> [nb, octets]
    _rels: set = field(default_factory=set, repr=False)

    @property
    def total(self) -> int:
        return sum(i.size for i in self.items)

    def add(self, src: str, rel: str, st: os.stat_result, group: str) -> None:
        if rel.lower() in self._rels:                 # deux fichiers du même nom
            base, ext = os.path.splitext(rel)
            i = 2
            while f"{base} ({i}){ext}".lower() in self._rels:
                i += 1
            rel = f"{base} ({i}){ext}"
        self._rels.add(rel.lower())
        self.items.append(CopyItem(src, rel, st.st_size))
        g = self.per_group.setdefault(group, [0, 0])
        g[0] += 1
        g[1] += st.st_size


def _walk_into(plan: Plan, src_dir: str, rel_dir: str, group: str, seen: set,
               tick: Callable[[], None], cancel: threading.Event) -> None:
    for dirpath, dirnames, filenames in os.walk(src_dir, onerror=lambda e: None):
        if cancel.is_set():
            return
        # ne pas suivre les jonctions Windows (« Mes images » dans Documents, etc.)
        dirnames[:] = [d for d in dirnames if not os.path.islink(os.path.join(dirpath, d))]
        sub = os.path.relpath(dirpath, src_dir)
        for f in filenames:
            low = f.lower()
            if low in SKIP_FILES or os.path.splitext(low)[1] in SKIP_EXT or low.startswith("~$"):
                continue
            p = os.path.join(dirpath, f)
            try:
                st = os.stat(p)
            except OSError:
                continue
            key = (st.st_dev, st.st_ino) if st.st_ino else p
            if key in seen:
                continue
            seen.add(key)
            if is_cloud_only(st):
                plan.cloud_only += 1
                continue
            rel = os.path.normpath(os.path.join(rel_dir, sub, f))
            plan.add(p, rel, st, group)
        tick()


def build_plan(sources: List[Source], users: Optional[Dict[str, List[str]]] = None,
               wide: bool = False, on_tick: Optional[Callable[[int], None]] = None,
               cancel: Optional[threading.Event] = None) -> Plan:
    """users : {source.root: [utilisateurs choisis]} (None = tous)."""
    plan = Plan()
    seen: set = set()
    cancel = cancel or threading.Event()
    counter = [0]

    def tick():
        counter[0] += 1
        if on_tick and counter[0] % 50 == 0:
            on_tick(len(plan.items))

    for src in sources:
        top = safe_name(src.title.split(" (")[0].rstrip(":") or "Disque")
        if src.kind == "data":
            for e in sorted(os.listdir(src.root)):
                if e.lower() in WIDE_EXCLUDE:
                    continue
                full = os.path.join(src.root, e)
                if os.path.isdir(full):
                    _walk_into(plan, full, os.path.join(top, e), "Disque de données", seen, tick, cancel)
                else:
                    try:
                        plan.add(full, os.path.join(top, e), os.stat(full), "Disque de données")
                    except OSError:
                        pass
            continue

        chosen = users.get(src.root, src.users) if users else src.users
        for base_parts, user_list, suffix in (
            (("Users",), chosen, ""),
            (("Windows.old", "Users"), [u for u in src.old_windows_users if u in chosen], " (ancien Windows)"),
        ):
            udir = ci_path(src.root, *base_parts)
            if not udir:
                continue
            for user in user_list:
                profile = os.path.join(udir, user)
                udest = safe_name(user + suffix)
                for win, fr in PERSONAL_DIRS.items():
                    d = ci_path(profile, win)
                    if d:
                        _walk_into(plan, d, os.path.join(udest, fr), fr, seen, tick, cancel)
                for e in _listdir(profile):           # dossiers OneDrive synchronisés
                    if e.lower().startswith("onedrive") and os.path.isdir(os.path.join(profile, e)):
                        _walk_into(plan, os.path.join(profile, e), os.path.join(udest, e), "OneDrive", seen, tick, cancel)
                for pattern, dest in APP_DATA.items():
                    for hit in glob.glob(os.path.join(profile, *pattern.split("/"))):
                        rel = os.path.join(udest, *dest.split("/"))
                        if os.path.isdir(hit):
                            _walk_into(plan, hit, rel, "Navigateurs et e-mails", seen, tick, cancel)
                        else:
                            prof = os.path.basename(os.path.dirname(hit))
                            try:
                                plan.add(hit, os.path.join(rel, safe_name(prof), os.path.basename(hit)),
                                         os.stat(hit), "Navigateurs et e-mails")
                            except OSError:
                                pass
        # Corbeille : ce qui a été supprimé récemment
        rb = ci_path(src.root, "$Recycle.Bin")
        if rb:
            for sid in _listdir(rb):
                _plan_recycle_bin(plan, os.path.join(rb, sid), os.path.join("Corbeille", top), seen, tick, cancel)
        if wide:
            _wide_scan(plan, src.root, os.path.join("Autres emplacements", top), seen, tick, cancel)
    return plan


def recycle_original(i_file: str) -> Optional[str]:
    """Lit le chemin d'origine d'un élément de la Corbeille dans son fichier $I."""
    try:
        with open(i_file, "rb") as f:
            b = f.read(4096)
        version = int.from_bytes(b[0:8], "little")
        if version == 2:
            n = int.from_bytes(b[24:28], "little")
            return b[28:28 + 2 * n].decode("utf-16-le").rstrip("\0") or None
        if version == 1:
            return b[24:24 + 520].decode("utf-16-le").split("\0")[0] or None
    except (OSError, UnicodeDecodeError):
        pass
    return None


def _plan_recycle_bin(plan, sid_dir, rel_root, seen, tick, cancel):
    for e in _listdir(sid_dir):
        if not e.upper().startswith("$R"):
            continue
        full = os.path.join(sid_dir, e)
        orig = recycle_original(os.path.join(sid_dir, "$I" + e[2:]))
        name = safe_name(ntpath.basename(orig)) if orig else e
        if os.path.isdir(full):
            _walk_into(plan, full, os.path.join(rel_root, name), "Corbeille", seen, tick, cancel)
        else:
            try:
                plan.add(full, os.path.join(rel_root, name), os.stat(full), "Corbeille")
            except OSError:
                pass


def _listdir(p: str) -> List[str]:
    try:
        return sorted(os.listdir(p))
    except OSError:
        return []


def _wide_scan(plan, root, rel_root, seen, tick, cancel):
    for e in _listdir(root):
        if e.lower() in WIDE_EXCLUDE:
            continue
        full = os.path.join(root, e)
        if not os.path.isdir(full) or os.path.islink(full):
            continue
        for dirpath, dirnames, filenames in os.walk(full, onerror=lambda err: None):
            if cancel.is_set():
                return
            dirnames[:] = [d for d in dirnames if not d.startswith("$") and d.lower() not in ("node_modules", ".git")]
            for f in filenames:
                if os.path.splitext(f)[1].lower().lstrip(".") not in WIDE_EXTS:
                    continue
                p = os.path.join(dirpath, f)
                try:
                    st = os.stat(p)
                except OSError:
                    continue
                key = (st.st_dev, st.st_ino) if st.st_ino else p
                if key in seen or st.st_size < 20 * 1024:
                    continue
                seen.add(key)
                plan.add(p, os.path.join(rel_root, os.path.relpath(p, root)), st, "Autres emplacements")
            tick()


# ---------------------------------------------------------------- copie
@dataclass
class CopyProgress:
    done_files: int
    total_files: int
    done_bytes: int
    total_bytes: int
    failed: int
    current: str
    rate: float

    @property
    def percent(self) -> float:
        return 100.0 * self.done_bytes / self.total_bytes if self.total_bytes else 100.0


def copy_plan(plan: Plan, dest: str, on_progress: Optional[Callable[[CopyProgress], None]] = None,
              cancel: Optional[threading.Event] = None, chunk: int = 4 * 1024 * 1024) -> dict:
    cancel = cancel or threading.Event()
    failed: List[tuple] = []
    done_b, done_f, skipped = 0, 0, 0
    t0 = time.monotonic()
    last = 0.0
    for it in plan.items:
        if cancel.is_set():
            break
        target = os.path.join(dest, it.rel)
        try:
            if os.path.exists(target) and os.path.getsize(target) == it.size:
                skipped += 1                          # déjà copié lors d'une session précédente
            else:
                os.makedirs(os.path.dirname(target), exist_ok=True)
                tmp = target + ".recupfacile-partiel"
                with open(long_path(it.src), "rb") as fi, open(long_path(tmp), "wb") as fo:
                    while True:
                        if cancel.is_set():
                            break
                        buf = fi.read(chunk)
                        if not buf:
                            break
                        fo.write(buf)
                if cancel.is_set():
                    os.remove(tmp)
                    break
                os.replace(tmp, target)
                try:
                    st = os.stat(it.src)
                    os.utime(target, (st.st_atime, st.st_mtime))
                except OSError:
                    pass
        except OSError as exc:
            failed.append((it.src, getattr(exc, "strerror", None) or str(exc)))
            try:
                os.remove(target + ".recupfacile-partiel")
            except OSError:
                pass
        done_f += 1
        done_b += it.size
        now = time.monotonic()
        if on_progress and (now - last > 0.25 or done_f == len(plan.items)):
            last = now
            rate = done_b / (now - t0) if now > t0 else 0.0
            on_progress(CopyProgress(done_f, len(plan.items), done_b, plan.total, len(failed), it.rel, rate))
    report = {"copied": done_f - len(failed), "skipped": skipped, "failed": failed,
              "cloud_only": plan.cloud_only, "cancelled": cancel.is_set(),
              "duration": time.monotonic() - t0, "per_group": plan.per_group}
    write_report(dest, report)
    return report


def write_report(dest: str, r: dict) -> str:
    os.makedirs(dest, exist_ok=True)
    path = os.path.join(dest, "RAPPORT - lisez-moi.txt")
    lines = [
        "Atelys Secours — rapport de sauvetage",
        f"Date : {datetime.now():%d/%m/%Y %H:%M}",
        "",
        f"Fichiers sauvés : {r['copied']}" + (f" (dont {r['skipped']} déjà présents)" if r["skipped"] else ""),
        f"Fichiers illisibles : {len(r['failed'])}",
    ]
    if r["cloud_only"]:
        lines.append(f"Fichiers uniquement dans le cloud (OneDrive) : {r['cloud_only']} — "
                     "ils ne sont pas sur le disque mais restent disponibles sur onedrive.live.com.")
    if r["cancelled"]:
        lines.append("La copie a été interrompue : relancez-la vers le même dossier pour la terminer.")
    lines += ["", "Par catégorie :"]
    for g, (n, b) in sorted(r["per_group"].items()):
        lines.append(f"  - {g} : {n} fichiers, {human_size(b)}")
    if r["failed"]:
        lines += ["", "Fichiers qui n'ont pas pu être lus (disque abîmé ?) :"]
        lines += [f"  {src}  →  {err}" for src, err in r["failed"]]
    with open(path, "w", encoding="utf-8-sig", newline="\r\n") as f:
        f.write("\n".join(lines) + "\n")
    return path
