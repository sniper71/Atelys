import os

from recupfacile.engines import photorec_command
from recupfacile.results import category_of, restore, scan_results, summarize


def test_categories():
    assert category_of("f123.JPG") == "Photos"
    assert category_of("f9.docx") == "Documents"
    assert category_of("f1.xyz") == "Autres"


def test_scan_and_restore(tmp_path):
    out = tmp_path / "out"
    (out / "recup_dir.1").mkdir(parents=True)
    (out / "recup_dir.2").mkdir()
    (out / "recup_dir.1" / "f1.jpg").write_bytes(b"x" * 100)
    (out / "recup_dir.1" / "f2.pdf").write_bytes(b"y" * 50)
    (out / "recup_dir.2" / "f1.jpg").write_bytes(b"z" * 10)
    (out / "recup_dir.1" / "report.xml").write_text("<x/>")

    files = scan_results(str(out))
    assert len(files) == 3
    s = summarize(files)
    assert s["Photos"] == (2, 110) and s["Documents"] == (1, 50)

    dest = tmp_path / "dest"
    n = restore(files, str(dest), by_year=False)
    assert n == 3
    photos = sorted(os.listdir(dest / "Photos"))
    assert photos == ["f1 (2).jpg", "f1.jpg"]   # pas d'écrasement


def test_photorec_command_is_read_only_scan():
    cmd = photorec_command("photorec_win.exe", r"\\.\PhysicalDrive1", r"D:\recup\recup_dir")
    assert cmd[cmd.index("/cmd") + 1] == r"\\.\PhysicalDrive1"
    assert cmd[-1].startswith("partition_none") and cmd[-1].endswith("search")
