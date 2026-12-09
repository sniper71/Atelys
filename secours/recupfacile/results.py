"""Tri des fichiers retrouvés et restauration vers un dossier choisi."""
from __future__ import annotations

import glob
import os
import shutil
from dataclasses import dataclass
from datetime import datetime
from typing import Callable, Dict, Iterable, List, Optional

CATEGORIES: Dict[str, set] = {
    "Photos": {"jpg", "jpeg", "png", "gif", "bmp", "tif", "tiff", "heic", "webp",
               "cr2", "cr3", "nef", "arw", "dng", "orf", "rw2", "raf", "psd"},
    "Vidéos": {"mp4", "mov", "avi", "mkv", "wmv", "m4v", "3gp", "mts", "m2ts", "mpg", "flv"},
    "Musique": {"mp3", "wav", "flac", "m4a", "aac", "ogg", "wma", "aif", "aiff"},
    "Documents": {"pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "odt", "ods",
                  "odp", "rtf", "txt", "csv", "pages", "numbers", "key", "epub"},
    "Archives": {"zip", "rar", "7z", "gz", "tar", "bz2", "xz", "iso", "cab"},
    "E-mails": {"pst", "ost", "eml", "msg", "mbox", "dbx"},
}
OTHER = "Autres"
CATEGORY_ORDER = list(CATEGORIES) + [OTHER]


def category_of(path: str) -> str:
    ext = os.path.splitext(path)[1].lower().lstrip(".")
    for cat, exts in CATEGORIES.items():
        if ext in exts:
            return cat
    return OTHER


@dataclass
class FoundFile:
    path: str
    size: int
    mtime: float
    category: str

    @property
    def name(self) -> str:
        return os.path.basename(self.path)

    @property
    def date(self) -> str:
        return datetime.fromtimestamp(self.mtime).strftime("%d/%m/%Y")

    @property
    def year(self) -> str:
        return datetime.fromtimestamp(self.mtime).strftime("%Y")


def scan_results(out_dir: str, min_size: int = 0) -> List[FoundFile]:
    found: List[FoundFile] = []
    dirs = glob.glob(os.path.join(out_dir, "recup_dir.*")) or [out_dir]
    for d in dirs:
        for root, _, files in os.walk(d):
            for f in files:
                if f.lower() in ("photorec.log", "report.xml"):
                    continue
                p = os.path.join(root, f)
                try:
                    st = os.stat(p)
                except OSError:
                    continue
                if st.st_size < min_size:
                    continue
                found.append(FoundFile(p, st.st_size, st.st_mtime, category_of(p)))
    found.sort(key=lambda x: (CATEGORY_ORDER.index(x.category), -x.mtime))
    return found


def summarize(files: Iterable[FoundFile]) -> Dict[str, tuple]:
    out: Dict[str, list] = {c: [0, 0] for c in CATEGORY_ORDER}
    for f in files:
        out[f.category][0] += 1
        out[f.category][1] += f.size
    return {k: tuple(v) for k, v in out.items() if v[0]}


def _unique(path: str) -> str:
    if not os.path.exists(path):
        return path
    base, ext = os.path.splitext(path)
    i = 2
    while os.path.exists(f"{base} ({i}){ext}"):
        i += 1
    return f"{base} ({i}){ext}"


def restore(
    files: List[FoundFile],
    dest: str,
    by_year: bool = True,
    on_progress: Optional[Callable[[int, int], None]] = None,
) -> int:
    """Copie les fichiers choisis dans dest/Catégorie/Année/. Renvoie le nombre copié."""
    done = 0
    for i, f in enumerate(files, 1):
        sub = os.path.join(dest, f.category, f.year) if by_year else os.path.join(dest, f.category)
        os.makedirs(sub, exist_ok=True)
        shutil.copy2(f.path, _unique(os.path.join(sub, f.name)))
        done += 1
        if on_progress:
            on_progress(i, len(files))
    return done
