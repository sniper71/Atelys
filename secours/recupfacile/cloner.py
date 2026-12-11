"""Clonage d'un disque entier vers un autre (passage à un SSD).

Reprend le moteur de copie sécurisée (imager) : passe rapide, zones abîmées mises
de côté puis relues finement. La cible est un disque, pas un fichier : on ne la
tronque pas, et on vérifie qu'elle est au moins aussi grande que la source.
Après la copie, sur un disque GPT, la table de secours est déplacée à la fin du
nouveau disque (sgdisk -e) ; l'espace en plus s'ajoute ensuite à C: depuis Windows
(outil Atelys « Agrandir C: après un clonage »).
"""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
from typing import Callable, List, Optional

from .disks import Disk
from .imager import Imager, Progress, RawSource


class CloneError(Exception):
    pass


def clone_targets(source: Disk, disks: List[Disk]) -> List[Disk]:
    """Disques qui peuvent recevoir le clone : autres que la source et la clé, assez grands."""
    return [d for d in disks
            if d.number != source.number and d.path != source.path
            and not d.is_boot_medium and d.size >= source.size]


def check_clone(source: Disk, target: Disk) -> None:
    if target.number == source.number and target.path == source.path:
        raise CloneError("La source et la cible sont le même disque.")
    if target.is_boot_medium:
        raise CloneError("La cible est la clé Atelys Secours elle-même.")
    if target.size < source.size:
        raise CloneError(
            "Le nouveau disque est plus petit que l'ancien : le clonage complet est impossible. "
            "Solution : réduire la partition C: depuis Windows (Gestion des disques) pour qu'elle "
            "tienne, ou réinstaller Windows et transférer les données.")
    if any(target.mountpoints):
        raise CloneError("Le nouveau disque est monté : démontez-le avant de cloner.")


class DiskCloner(Imager):
    """Copie sécurisée vers un disque (ou un fichier existant, pour les tests)."""

    def run(self):
        if not os.path.exists(self.image_path):
            raise CloneError(f"Cible introuvable : {self.image_path}")
        with open(self.image_path, "r+b") as out:
            try:
                self._fast_pass(out)
                self._fine_pass(out, "*", "Relecture fine des zones difficiles")
                for i in range(self.retries):
                    if not self.map.of("-"):
                        break
                    self._fine_pass(out, "-", f"Nouvelle tentative {i + 1}/{self.retries}")
            finally:
                out.flush()
                try:
                    os.fsync(out.fileno())
                except OSError:
                    pass
                self.save_map()
        self._report("Terminé" if not self.cancel.is_set() else "Interrompu", force=True)
        return self.map


def finalize_clone(target_path: str, partition_style: str = "",
                   run: Callable = subprocess.run) -> List[str]:
    """Après la copie : table GPT de secours à la fin du nouveau disque, relecture des partitions."""
    notes = []
    if partition_style.upper() != "MBR" and shutil.which("sgdisk"):
        r = run(["sgdisk", "-e", target_path], capture_output=True, text=True)
        notes.append("Table GPT ajustée à la taille du nouveau disque." if r.returncode == 0
                     else f"sgdisk -e a échoué ({r.returncode}) : Windows réparera la table au démarrage.")
    if shutil.which("partprobe"):
        run(["partprobe", target_path], capture_output=True, text=True)
    return notes


def start_clone(source: Disk, target: Disk, on_progress: Optional[Callable[[Progress], None]] = None,
                work_dir: Optional[str] = None) -> DiskCloner:
    check_clone(source, target)
    work = work_dir or tempfile.gettempdir()
    map_path = os.path.join(work, f"clone-{source.number}-vers-{target.number}.map")
    src = RawSource(source.device_path, source.sector_size)
    return DiskCloner(src, source.size, target.device_path, map_path=map_path, retries=1, on_progress=on_progress)
