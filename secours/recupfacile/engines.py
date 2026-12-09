"""Pilotage de PhotoRec et TestDisk (CGSecurity, licence GPL v2+).

Les exécutables ne sont pas modifiés : ils sont livrés à côté de l'application
dans le dossier tools/ et lancés comme programmes séparés.
"""
from __future__ import annotations

import glob
import os
import shlex
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from typing import List, Optional


def app_dir() -> str:
    if getattr(sys, "frozen", False):          # exécutable PyInstaller
        return os.path.dirname(sys.executable)
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def find_tool(exe_name: str) -> Optional[str]:
    patterns = [
        os.path.join(app_dir(), "tools", exe_name),
        os.path.join(app_dir(), "tools", "*", exe_name),
    ]
    for pat in patterns:
        hits = sorted(glob.glob(pat))
        if hits:
            return hits[-1]
    return None


def photorec_path() -> Optional[str]:
    if sys.platform != "win32":
        return shutil.which("photorec")
    return find_tool("photorec_win.exe")


def testdisk_path() -> Optional[str]:
    if sys.platform != "win32":
        return shutil.which("testdisk")
    return find_tool("testdisk_win.exe")


def photorec_command(exe: str, source: str, out_prefix: str) -> List[str]:
    """Analyse de tout l'espace de `source` (disque ou image), tous types de fichiers.

    `partition_none` = traiter le support comme un seul bloc, sans se fier à
    une table des partitions éventuellement détruite. PhotoRec n'écrit jamais
    sur la source.
    """
    return [
        exe, "/log", "/d", out_prefix, "/cmd", source,
        "partition_none,options,keep_corrupted_file_no,fileopt,everything,enable,search",
    ]


@dataclass
class CarveStats:
    files: int
    bytes: int
    elapsed: float
    running: bool
    returncode: Optional[int]


class PhotoRecJob:
    def __init__(self, source: str, out_dir: str, exe: Optional[str] = None):
        self.exe = exe or photorec_path()
        if not self.exe:
            raise FileNotFoundError(
                "PhotoRec est introuvable. Il doit se trouver dans le dossier « tools » de l'application.")
        self.source = source
        self.out_dir = out_dir
        os.makedirs(out_dir, exist_ok=True)
        self.prefix = os.path.join(out_dir, "recup_dir")
        self.proc: Optional[subprocess.Popen] = None
        self.started = 0.0
        self._cache = (0.0, 0, 0)

    def start(self) -> None:
        cmd = photorec_command(self.exe, self.source, self.prefix)
        kwargs = {"cwd": self.out_dir}           # photorec.log est écrit ici
        if sys.platform == "win32":
            # PhotoRec a besoin d'une console : on lui en donne une, masquée.
            si = subprocess.STARTUPINFO()
            si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
            si.wShowWindow = 0  # SW_HIDE
            kwargs.update(startupinfo=si, creationflags=subprocess.CREATE_NEW_CONSOLE)
        else:
            # PhotoRec veut un terminal : `script` lui en fournit un invisible.
            cmd = ["script", "-qfec", shlex.join(cmd), "/dev/null"]
            kwargs.update(stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL, env={**os.environ, "TERM": "xterm"},
                          start_new_session=True)
        self.proc = subprocess.Popen(cmd, **kwargs)
        self.started = time.monotonic()

    def stats(self) -> CarveStats:
        now = time.monotonic()
        t, files, size = self._cache
        if now - t > 2:
            files, size = 0, 0
            for d in glob.glob(self.prefix + ".*"):
                for entry in os.scandir(d):
                    if entry.is_file():
                        files += 1
                        try:
                            size += entry.stat().st_size
                        except OSError:
                            pass
            self._cache = (now, files, size)
        rc = self.proc.poll() if self.proc else None
        return CarveStats(files, size, now - self.started, self.proc is not None and rc is None, rc)

    def stop(self) -> None:
        if self.proc and self.proc.poll() is None:
            if sys.platform != "win32":
                import signal
                try:
                    os.killpg(self.proc.pid, signal.SIGTERM)
                except OSError:
                    pass
            self.proc.terminate()
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                self.proc.kill()


def open_testdisk(source: str, work_dir: str) -> subprocess.Popen:
    """Ouvre TestDisk dans une console visible (mode expert, guidé par l'interface)."""
    exe = testdisk_path()
    if not exe:
        raise FileNotFoundError(
            "TestDisk est introuvable. Il doit se trouver dans le dossier « tools » de l'application.")
    os.makedirs(work_dir, exist_ok=True)
    kwargs = {"cwd": work_dir}
    if sys.platform == "win32":
        kwargs["creationflags"] = subprocess.CREATE_NEW_CONSOLE
        return subprocess.Popen([exe, "/log", source], **kwargs)
    return subprocess.Popen(["xterm", "-fa", "Monospace", "-fs", "12", "-geometry", "110x35",
                             "-T", "TestDisk", "-e", exe, "/log", source], **kwargs)
