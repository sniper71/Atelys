import os

import pytest

from recupfacile.cloner import CloneError, DiskCloner, check_clone, clone_targets, finalize_clone
from recupfacile.disks import Disk


class Mem:
    sector_size = 512

    def __init__(self, data, bad=()):
        self.data, self.bad = data, set(bad)

    def read_at(self, off, n):
        for s in range(off // 512, (off + n - 1) // 512 + 1):
            if s in self.bad:
                raise OSError("illisible")
        return self.data[off:off + n]


def test_clone_copies_into_larger_target_without_truncating(tmp_path):
    data = os.urandom(512 * 64)
    target = tmp_path / "ssd.bin"
    target.write_bytes(b"\xAA" * (512 * 100))         # disque plus grand, déjà « rempli »
    c = DiskCloner(Mem(data, bad={10}), len(data), str(target), map_path=str(tmp_path / "c.map"), block_size=4096)
    m = c.run()
    out = target.read_bytes()
    assert len(out) == 512 * 100                       # pas tronqué
    assert out[:512 * 10] == data[:512 * 10]
    assert out[512 * 11:len(data)] == data[512 * 11:]
    assert out[len(data):] == b"\xAA" * (512 * 36)     # au-delà : intact
    assert m.total("-") == 512


def test_targets_and_checks():
    src = Disk(number=0, name="HDD", size=500, path="/dev/sda")
    small = Disk(number=1, name="SSD 256", size=256, path="/dev/sdb")
    big = Disk(number=2, name="SSD 1 To", size=1000, path="/dev/sdc")
    key = Disk(number=3, name="Clé", size=2000, path="/dev/sdd", is_boot_medium=True)
    assert clone_targets(src, [src, small, big, key]) == [big]
    with pytest.raises(CloneError):
        check_clone(src, small)
    with pytest.raises(CloneError):
        check_clone(src, key)
    check_clone(src, big)


def test_finalize_skips_mbr(monkeypatch):
    calls = []
    monkeypatch.setattr("shutil.which", lambda n: "/usr/sbin/" + n)
    finalize_clone("/dev/sdc", "MBR", run=lambda a, **k: calls.append(a))
    assert ["sgdisk", "-e", "/dev/sdc"] not in calls
