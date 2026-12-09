"""Inventaire des disques Windows et diagnostic en langage simple.

Les informations viennent de PowerShell (module Storage, présent depuis
Windows 8) : aucune dépendance à installer.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
from dataclasses import dataclass, field
from typing import Dict, List, Optional

PS_SCRIPT = r"""
$ErrorActionPreference = 'SilentlyContinue'
$disks = Get-Disk | Select-Object Number, FriendlyName, SerialNumber, Size,
    PartitionStyle, OperationalStatus, HealthStatus, BusType, IsBoot, IsSystem,
    LogicalSectorSize
$parts = Get-Partition | ForEach-Object {
    $v = $null
    if ($_.DriveLetter) { $v = Get-Volume -DriveLetter $_.DriveLetter }
    [pscustomobject]@{
        DiskNumber = $_.DiskNumber; PartitionNumber = $_.PartitionNumber
        DriveLetter = [string]$_.DriveLetter; Size = $_.Size; Type = [string]$_.Type
        FileSystem = [string]$v.FileSystem; Label = [string]$v.FileSystemLabel
        VolumeHealth = [string]$v.HealthStatus
    }
}
$phys = Get-PhysicalDisk | ForEach-Object {
    $r = $_ | Get-StorageReliabilityCounter
    [pscustomobject]@{
        DeviceId = [string]$_.DeviceId; MediaType = [string]$_.MediaType
        ReadErrors = $r.ReadErrorsUncorrected; Temperature = $r.Temperature
        Wear = $r.Wear; PowerOnHours = $r.PowerOnHours
    }
}
[pscustomobject]@{ Disks = @($disks); Partitions = @($parts); Physical = @($phys) } |
    ConvertTo-Json -Depth 4 -Compress
"""


@dataclass
class Partition:
    number: int
    size: int
    letter: str = ""
    filesystem: str = ""
    label: str = ""
    health: str = ""
    device: str = ""                       # Linux : /dev/sda3
    mountpoints: List[str] = field(default_factory=list)

    @property
    def unreadable(self) -> bool:
        # RAW = Windows ne reconnaît plus le système de fichiers
        return self.filesystem.upper() in ("", "RAW") and self.size > 64 * 1024 * 1024

    @property
    def encrypted(self) -> bool:
        return self.filesystem.lower() in ("bitlocker", "crypto_luks")


@dataclass
class Disk:
    number: int
    name: str
    size: int
    sector_size: int = 512
    bus: str = ""
    media: str = ""
    partition_style: str = ""
    status: str = ""
    health: str = ""
    is_system: bool = False
    read_errors: Optional[int] = None
    temperature: Optional[int] = None
    power_on_hours: Optional[int] = None
    partitions: List[Partition] = field(default_factory=list)
    path: str = ""                         # Linux : /dev/sda
    removable: bool = False
    is_boot_medium: bool = False           # la clé Atelys Secours elle-même

    @property
    def device_path(self) -> str:
        return self.path or rf"\\.\PhysicalDrive{self.number}"

    @property
    def mountpoints(self) -> List[str]:
        out = [f"{p.letter}:\\" for p in self.partitions if p.letter]
        for p in self.partitions:
            out.extend(p.mountpoints)
        return out

    @property
    def letters(self) -> List[str]:
        return [p.letter for p in self.partitions if p.letter]

    @property
    def label(self) -> str:
        lettres = ", ".join(f"{l}:" for l in self.letters) or "aucune lettre"
        sys_ = " — disque système" if self.is_system else ""
        return f"Disque {self.number} · {self.name} · {human_size(self.size)} · {lettres}{sys_}"


@dataclass
class Diagnosis:
    level: str                 # "ok", "attention", "danger"
    summary: str
    details: List[str]
    image_first: bool          # faut-il imposer une copie avant toute analyse ?
    suggested: str             # "deleted", "partition", "failing"


def human_size(n: float) -> str:
    for unit in ("o", "Ko", "Mo", "Go", "To"):
        if n < 1024 or unit == "To":
            return f"{n:.0f} {unit}" if unit == "o" else f"{n:.1f} {unit}".replace(".", ",")
        n /= 1024
    return str(n)


def _as_list(x) -> list:
    if x is None:
        return []
    return x if isinstance(x, list) else [x]


def parse_inventory(raw: dict) -> List[Disk]:
    phys: Dict[str, dict] = {str(p.get("DeviceId")): p for p in _as_list(raw.get("Physical"))}
    disks: Dict[int, Disk] = {}
    for d in _as_list(raw.get("Disks")):
        n = int(d["Number"])
        p = phys.get(str(n), {})
        disks[n] = Disk(
            number=n,
            name=(d.get("FriendlyName") or "Disque inconnu").strip(),
            size=int(d.get("Size") or 0),
            sector_size=int(d.get("LogicalSectorSize") or 512),
            bus=str(d.get("BusType") or ""),
            media=str(p.get("MediaType") or ""),
            partition_style=str(d.get("PartitionStyle") or ""),
            status=str(d.get("OperationalStatus") or ""),
            health=str(d.get("HealthStatus") or ""),
            is_system=bool(d.get("IsSystem") or d.get("IsBoot")),
            read_errors=p.get("ReadErrors"),
            temperature=p.get("Temperature"),
            power_on_hours=p.get("PowerOnHours"),
        )
    for pt in _as_list(raw.get("Partitions")):
        disk = disks.get(int(pt["DiskNumber"]))
        if disk is None:
            continue
        disk.partitions.append(Partition(
            number=int(pt.get("PartitionNumber") or 0),
            size=int(pt.get("Size") or 0),
            letter=(pt.get("DriveLetter") or "").strip().strip("\x00"),
            filesystem=pt.get("FileSystem") or "",
            label=pt.get("Label") or "",
            health=pt.get("VolumeHealth") or "",
        ))
    return [disks[k] for k in sorted(disks)]


def list_disks() -> List[Disk]:
    if sys.platform.startswith("linux"):
        return list_disks_linux()
    if sys.platform != "win32":
        return []
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    res = subprocess.run(
        ["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
         "-Command", PS_SCRIPT],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
        timeout=60, creationflags=flags,
    )
    out = res.stdout.strip()
    if not out:
        raise RuntimeError("Impossible de lire la liste des disques.\n" + res.stderr.strip())
    return parse_inventory(json.loads(out))


def diagnose(disk: Disk) -> Diagnosis:
    details: List[str] = []
    level = "ok"
    image_first = False
    suggested = "deleted"

    health = disk.health.lower()
    if health in ("unhealthy",) or (disk.read_errors or 0) > 0:
        level = "danger"
        image_first = True
        suggested = "failing"
        if disk.read_errors:
            details.append(f"{disk.read_errors} erreur(s) de lecture non corrigées signalées par le disque.")
        if health == "unhealthy":
            details.append("Le disque se signale lui-même en mauvaise santé.")
    elif health == "warning":
        level = "attention"
        image_first = True
        details.append("Le disque signale des secteurs abîmés ou un avertissement de santé.")

    if disk.partition_style.upper() == "RAW" or not disk.partitions:
        if level != "danger":
            level = "attention"
        suggested = "partition" if suggested != "failing" else suggested
        details.append("Aucune partition reconnue : la table des partitions est peut-être effacée ou abîmée.")
    for p in disk.partitions:
        if p.unreadable:
            if level == "ok":
                level = "attention"
            if suggested == "deleted":
                suggested = "partition"
            name = f"{p.letter}:" if p.letter else f"n°{p.number}"
            details.append(f"La partition {name} ({human_size(p.size)}) est illisible (RAW).")
    for p in disk.partitions:
        if p.encrypted:
            details.append(f"Une partition de {human_size(p.size)} est chiffrée (BitLocker) : "
                           "la clé de récupération sera nécessaire.")

    if disk.temperature and disk.temperature >= 60:
        details.append(f"Température élevée : {disk.temperature} °C. Laissez refroidir, travaillez par sessions courtes.")
        image_first = True
    if disk.media.upper() == "SSD":
        details.append("C'est un SSD : les fichiers supprimés peuvent être effacés rapidement (TRIM). "
                       "Agissez vite et n'écrivez rien dessus.")
    if disk.is_system:
        details.append("C'est le disque où Windows est installé : chaque minute d'utilisation peut écraser des données.")

    summary = {
        "ok": "Le disque répond normalement.",
        "attention": "Le disque fonctionne mais quelque chose cloche.",
        "danger": "Le disque montre des signes de panne. Copiez-le avant toute autre chose.",
    }[level]
    return Diagnosis(level, summary, details, image_first, suggested)


def drive_letter_of(path: str) -> str:
    drive = os.path.splitdrive(os.path.abspath(path))[0]
    return drive[:1].upper() if len(drive) >= 2 and drive[1] == ":" else ""


def _owner_mount(path: str, all_mounts: List[str]) -> str:
    path = os.path.realpath(path)
    best = ""
    for m in all_mounts:
        m2 = m.rstrip("/") or "/"
        if (path == m2 or path.startswith(m2.rstrip("/") + "/")) and len(m2) > len(best):
            best = m2
    return best


def destination_is_on(disk: Disk, path: str, all_disks: Optional[List[Disk]] = None) -> bool:
    """Vrai si `path` se trouve sur le disque à récupérer (à interdire)."""
    letter = drive_letter_of(path)
    if letter:
        return letter in [l.upper() for l in disk.letters]
    mounts = [m for m in disk.mountpoints if m.startswith("/")]
    if not mounts:
        return False
    everything = mounts + [m for d in (all_disks or []) for m in d.mountpoints if m.startswith("/")]
    return _owner_mount(path, everything) in [m.rstrip("/") or "/" for m in mounts]


# ------------------------------------------------------------------ Linux
LSBLK_COLS = "NAME,PATH,TYPE,SIZE,MODEL,VENDOR,TRAN,RM,ROTA,LOG-SEC,FSTYPE,LABEL,MOUNTPOINTS,PTTYPE"


def parse_lsblk(raw: dict, smart: Optional[Dict[str, dict]] = None) -> List[Disk]:
    smart = smart or {}
    disks: List[Disk] = []
    n = 0
    for dev in raw.get("blockdevices", []):
        if dev.get("type") != "disk" or int(dev.get("size") or 0) == 0:
            continue
        if str(dev.get("name", "")).startswith(("zram", "loop", "sr", "ram")):
            continue
        model = " ".join(x for x in (dev.get("vendor") or "", dev.get("model") or "") if x).strip()
        d = Disk(
            number=n, name=" ".join(model.split()) or dev.get("name", "?"),
            size=int(dev["size"]), sector_size=int(dev.get("log-sec") or 512),
            bus=(dev.get("tran") or "").upper(), media="HDD" if dev.get("rota") else "SSD",
            partition_style=(dev.get("pttype") or "RAW").upper().replace("DOS", "MBR"),
            path=dev.get("path") or f"/dev/{dev.get('name')}",
            removable=bool(dev.get("rm")),
        )
        n += 1
        for i, ch in enumerate(dev.get("children") or [], 1):
            mps = [m for m in (ch.get("mountpoints") or []) if m]
            fs = ch.get("fstype") or ""
            d.partitions.append(Partition(
                number=i, size=int(ch.get("size") or 0), filesystem=fs,
                label=ch.get("label") or "", device=ch.get("path") or "", mountpoints=mps))
            if any(m.startswith("/run/live") for m in mps) or (ch.get("label") or "") in ("Ventoy", "VTOYEFI") \
                    or fs == "iso9660":
                d.is_boot_medium = True
        if not d.partitions and dev.get("fstype"):      # clé formatée sans table de partitions
            d.partitions.append(Partition(1, d.size, filesystem=dev.get("fstype") or "", device=d.path,
                                          mountpoints=[m for m in (dev.get("mountpoints") or []) if m]))
        apply_smart(d, smart.get(d.path))
        disks.append(d)
    return disks


def apply_smart(d: Disk, sm: Optional[dict]) -> None:
    if not sm:
        return
    status = sm.get("smart_status", {})
    attrs = {a.get("id"): a.get("raw", {}).get("value", 0)
             for a in sm.get("ata_smart_attributes", {}).get("table", [])}
    nvme = sm.get("nvme_smart_health_information_log", {})
    errors = (attrs.get(187) or 0) + (attrs.get(198) or 0) + (nvme.get("media_errors") or 0)
    weak = (attrs.get(5) or 0) + (attrs.get(197) or 0)
    d.read_errors = errors
    d.temperature = sm.get("temperature", {}).get("current")
    d.power_on_hours = sm.get("power_on_time", {}).get("hours")
    if status.get("passed") is False:
        d.health = "Unhealthy"
    elif weak or errors:
        d.health = "Warning"
    elif status.get("passed"):
        d.health = "Healthy"


def list_disks_linux() -> List[Disk]:
    res = subprocess.run(["lsblk", "-J", "-b", "-o", LSBLK_COLS], capture_output=True, text=True, timeout=30)
    raw = json.loads(res.stdout or "{}")
    smart: Dict[str, dict] = {}
    for dev in raw.get("blockdevices", []):
        if dev.get("type") == "disk":
            path = dev.get("path") or f"/dev/{dev.get('name')}"
            try:
                r = subprocess.run(["smartctl", "-j", "-H", "-A", path], capture_output=True, text=True, timeout=30)
                smart[path] = json.loads(r.stdout or "{}")
            except (OSError, ValueError, subprocess.TimeoutExpired):
                pass
    return parse_lsblk(raw, smart)


def free_space(path: str) -> int:
    import shutil
    p = os.path.abspath(path)
    while not os.path.exists(p):
        parent = os.path.dirname(p)
        if parent == p:
            break
        p = parent
    return shutil.disk_usage(p).free
