import os
import sys

import pytest

from recupfacile.disks import Disk, Partition, destination_is_on, parse_lsblk
from recupfacile.rescue import CopyItem, build_plan, copy_plan, inspect_root, recycle_original


def w(path, data=b"x"):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def i_file_v2(original: str) -> bytes:
    name = (original + "\0").encode("utf-16-le")
    return ((2).to_bytes(8, "little") + (123).to_bytes(8, "little") + (0).to_bytes(8, "little")
            + (len(name) // 2).to_bytes(4, "little") + name)


def fake_windows(root):
    j = lambda *p: os.path.join(root, *p)
    os.makedirs(j("Windows", "System32"))
    w(j("Users", "Alice", "Desktop", "liste.txt"), b"courses")
    w(j("Users", "Alice", "Documents", "Impots", "2025.pdf"), b"p" * 1000)
    w(j("Users", "Alice", "Documents", "~$brouillon.docx"))
    w(j("Users", "Alice", "Pictures", "chat.jpg"), b"j" * 3000)
    w(j("Users", "Alice", "Pictures", "desktop.ini"))
    w(j("Users", "Alice", "OneDrive", "Travail", "cv.docx"), b"d" * 500)
    w(j("Users", "Alice", "AppData", "Local", "Google", "Chrome", "User Data", "Default", "Bookmarks"), b"{}")
    w(j("Users", "Alice", "AppData", "Local", "Temp", "junk.dat"), b"z" * 100)
    w(j("Users", "Alice", "NTUSER.DAT"))
    w(j("Users", "Default", "Documents", "modele.txt"))
    w(j("Users", "Public", "Documents", "partage.pdf"), b"q" * 200)
    w(j("$Recycle.Bin", "S-1-5-21-1", "$RAB12CD.jpg"), b"r" * 800)
    w(j("$Recycle.Bin", "S-1-5-21-1", "$IAB12CD.jpg"), i_file_v2(r"C:\Users\Alice\Pictures\vacances.jpg"))
    w(j("Photos 2010", "mariage.jpg"), b"m" * 30000)
    w(j("Program Files", "App", "manuel.pdf"), b"a" * 30000)
    w(j("Windows.old", "Users", "Alice", "Documents", "ancien.doc"), b"o" * 50)


def test_windows_detection_and_plan(tmp_path):
    root = str(tmp_path / "C")
    fake_windows(root)
    src = inspect_root(root, "C: (100 Go)")
    assert src.kind == "windows"
    assert src.users == ["Alice", "Public"]          # Default ignoré
    assert src.old_windows_users == ["Alice"]

    plan = build_plan([src], wide=False)
    rels = sorted(i.rel.replace("\\", "/") for i in plan.items)
    assert "Alice/Bureau/liste.txt" in rels
    assert "Alice/Documents/Impots/2025.pdf" in rels
    assert "Alice/Images/chat.jpg" in rels
    assert "Alice/OneDrive/Travail/cv.docx" in rels
    assert "Alice/Navigateurs/Chrome/Default/Bookmarks" in rels
    assert "Public/Documents/partage.pdf" in rels
    assert "Alice (ancien Windows)/Documents/ancien.doc" in rels
    assert "Corbeille/C/vacances.jpg" in rels         # nom d'origine retrouvé
    assert not any("junk" in r or "desktop.ini" in r or "~$" in r or "NTUSER" in r for r in rels)
    assert not any("mariage" in r for r in rels)      # pas sans la recherche élargie

    wide = build_plan([src], wide=True)
    wrels = [i.rel.replace("\\", "/") for i in wide.items]
    assert "Autres emplacements/C/Photos 2010/mariage.jpg" in wrels
    assert not any("manuel.pdf" in r for r in wrels)  # Program Files exclu


def test_copy_report_and_resume(tmp_path):
    root = str(tmp_path / "C")
    fake_windows(root)
    plan = build_plan([inspect_root(root, "C:")])
    plan.items.append(CopyItem(str(tmp_path / "absent.jpg"), "Alice/Images/absent.jpg", 10))
    dest = str(tmp_path / "Sauvegarde")
    r = copy_plan(plan, dest)
    assert len(r["failed"]) == 1
    assert r["copied"] == len(plan.items) - 1
    with open(os.path.join(dest, "Alice", "Documents", "Impots", "2025.pdf"), "rb") as f:
        assert f.read() == b"p" * 1000
    report = open(os.path.join(dest, "RAPPORT - lisez-moi.txt"), encoding="utf-8-sig").read()
    assert "absent.jpg" in report
    assert not any(n.endswith(".recupfacile-partiel") for _, _, fs in os.walk(dest) for n in fs)

    r2 = copy_plan(plan, dest)                        # relance : rien n'est recopié
    assert r2["skipped"] == len(plan.items) - 1


def test_data_disk(tmp_path):
    root = str(tmp_path / "D")
    w(os.path.join(root, "Films", "a.mkv"), b"v" * 10)
    w(os.path.join(root, "notes.txt"), b"n")
    os.makedirs(os.path.join(root, "System Volume Information"))
    src = inspect_root(root, "D: (1 To)")
    assert src.kind == "data"
    rels = sorted(i.rel.replace("\\", "/") for i in build_plan([src]).items)
    assert rels == ["D/Films/a.mkv", "D/notes.txt"]


def test_recycle_original(tmp_path):
    p = tmp_path / "$IXYZ.txt"
    p.write_bytes(i_file_v2(r"D:\Projets\plan.txt"))
    assert recycle_original(str(p)) == r"D:\Projets\plan.txt"


LSBLK = {"blockdevices": [
    {"name": "nvme0n1", "path": "/dev/nvme0n1", "type": "disk", "size": 512110190592, "model": "Samsung SSD 980",
     "vendor": None, "tran": "nvme", "rm": False, "rota": False, "log-sec": 512, "pttype": "gpt",
     "children": [
         {"name": "nvme0n1p1", "path": "/dev/nvme0n1p1", "type": "part", "size": 104857600, "fstype": "vfat"},
         {"name": "nvme0n1p3", "path": "/dev/nvme0n1p3", "type": "part", "size": 510000000000,
          "fstype": "BitLocker", "mountpoints": [None]}]},
    {"name": "sda", "path": "/dev/sda", "type": "disk", "size": 64000000000, "model": "Cruzer", "vendor": "SanDisk",
     "tran": "usb", "rm": True, "rota": False, "log-sec": 512, "pttype": "gpt",
     "children": [
         {"name": "sda1", "path": "/dev/sda1", "type": "part", "size": 63000000000, "fstype": "exfat",
          "label": "Ventoy", "mountpoints": ["/media/cle"]}]},
    {"name": "loop0", "path": "/dev/loop0", "type": "loop", "size": 1000},
]}


@pytest.mark.skipif(sys.platform == "win32", reason="chemins Linux")
def test_lsblk_and_destination():
    smart = {"/dev/nvme0n1": {"smart_status": {"passed": True},
                              "nvme_smart_health_information_log": {"media_errors": 3},
                              "temperature": {"current": 41}}}
    disks = parse_lsblk(LSBLK, smart)
    assert len(disks) == 2
    pc, cle = disks
    assert pc.health == "Warning" and pc.read_errors == 3
    assert pc.partitions[1].encrypted
    assert cle.is_boot_medium and cle.removable
    assert destination_is_on(cle, "/media/cle/sauvegarde", disks)
    assert not destination_is_on(pc, "/media/cle/sauvegarde", disks)
