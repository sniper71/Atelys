import os
import random

import pytest

from recupfacile.imager import BAD, GOOD, Imager, RawSource, RegionMap


class FaultyDisk:
    """Faux disque : certains secteurs lèvent une erreur, d'autres seulement la 1re fois."""

    def __init__(self, data: bytes, bad=(), flaky=(), sector_size=512):
        self.data = data
        self.sector_size = sector_size
        self.bad = set(bad)
        self.flaky = set(flaky)
        self.reads = 0

    def read_at(self, offset, length):
        self.reads += 1
        first = offset // self.sector_size
        last = (offset + length - 1) // self.sector_size
        for s in range(first, last + 1):
            if s in self.bad:
                raise OSError("secteur illisible")
            if s in self.flaky:
                self.flaky.discard(s)
                raise OSError("erreur passagère")
        return self.data[offset:offset + length]


def make_data(n):
    rnd = random.Random(42)
    return bytes(rnd.getrandbits(8) for _ in range(n))


def test_region_map_merge():
    m = RegionMap(100)
    m.set(0, 50, GOOD)
    m.set(50, 100, GOOD)
    assert m.regions == [[0, 100, GOOD]]
    m.set(10, 20, BAD)
    assert m.of(BAD) == [(10, 20)]
    assert m.total(GOOD) == 90


def test_clean_copy(tmp_path):
    data = make_data(64 * 1024)
    disk = FaultyDisk(data)
    img = tmp_path / "disk.img"
    Imager(disk, len(data), str(img), block_size=8192).run()
    assert img.read_bytes() == data


def test_bad_sectors_are_isolated(tmp_path):
    data = make_data(128 * 1024)  # 256 secteurs
    bad = {40, 41, 200}
    flaky = {100}
    disk = FaultyDisk(data, bad=bad, flaky=flaky)
    img = tmp_path / "disk.img"
    m = Imager(disk, len(data), str(img), block_size=16384, retries=2).run()

    assert m.total(BAD) == len(bad) * 512
    out = img.read_bytes()
    for s in range(len(data) // 512):
        chunk = out[s * 512:(s + 1) * 512]
        if s in bad:
            assert chunk == b"\0" * 512
        else:
            assert chunk == data[s * 512:(s + 1) * 512], f"secteur {s}"


def test_resume_after_cancel(tmp_path):
    data = make_data(256 * 1024)
    disk = FaultyDisk(data)
    img = tmp_path / "disk.img"

    calls = {"n": 0}

    def stop_soon(p):
        calls["n"] += 1

    im = Imager(disk, len(data), str(img), block_size=4096, on_progress=stop_soon)
    # on interrompt au milieu de la passe rapide
    orig = disk.read_at

    def read_and_cancel(off, ln):
        if off >= 100 * 1024:
            im.cancel.set()
        return orig(off, ln)

    disk.read_at = read_and_cancel
    m = im.run()
    assert 0 < m.total(GOOD) < len(data)
    assert os.path.exists(str(img) + ".map")

    # reprise : la carte est relue, seul le reste est copié
    disk2 = FaultyDisk(data)
    m2 = Imager(disk2, len(data), str(img), block_size=4096).run()
    assert m2.total(GOOD) == len(data)
    assert img.read_bytes() == data
    assert disk2.reads < len(data) // 4096


def test_raw_source_reads_file(tmp_path):
    p = tmp_path / "src.bin"
    p.write_bytes(b"abcdef" * 100)
    src = RawSource(str(p))
    assert src.read_at(6, 6) == b"abcdef"
    src.close()
