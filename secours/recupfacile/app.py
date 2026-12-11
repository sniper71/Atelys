"""Interface « assistant » d'Atelys Secours (Tkinter, inclus dans Python pour Windows)."""
from __future__ import annotations

import ctypes
import os
import queue
import subprocess
import sys
import threading
import time
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
from typing import List, Optional

from . import APP_NAME, __version__
from .disks import (Diagnosis, Disk, Partition, destination_is_on, diagnose, free_space, human_size,
                    list_disks)
from . import rescue as rsc
from .engines import PhotoRecJob, open_testdisk, photorec_path, testdisk_path
from .imager import Imager, Progress, RawSource
from .cloner import CloneError, check_clone, clone_targets, finalize_clone, start_clone
from .results import CATEGORY_ORDER, FoundFile, restore, scan_results, summarize

SCENARIOS = {
    "rescue": ("Sauver tous mes fichiers (PC en panne)",
               "Le PC ne démarre plus, ou vous voulez tout mettre à l'abri d'un coup : "
               "bureau, documents, photos, vidéos, e-mails, favoris."),
    "deleted": ("J'ai supprimé des fichiers ou formaté",
                "Corbeille vidée, carte SD ou clé formatée, fichiers disparus."),
    "partition": ("Mon disque ou ma partition est illisible",
                  "Windows demande de formater, lecteur « RAW », partition disparue."),
    "failing": ("Mon disque est en train de lâcher",
                "Bruits, lenteurs extrêmes, erreurs de lecture, copie qui bloque."),
    "clone": ("Remplacer le disque par un SSD (clonage)",
              "Copie tout le disque (Windows, logiciels, fichiers) vers un nouveau disque "
              "de taille égale ou supérieure. Le PC redémarre ensuite comme avant, en plus rapide."),
}
COLORS = {"ok": "#1e7b34", "attention": "#b26a00", "danger": "#b3261e"}
FONT = "Segoe UI" if sys.platform == "win32" else "DejaVu Sans"


def fmt_duration(s: Optional[float]) -> str:
    if s is None:
        return "calcul en cours…"
    s = int(s)
    h, m = divmod(s // 60, 60)
    if h:
        return f"{h} h {m:02d} min"
    if m:
        return f"{m} min"
    return f"{s} s"


class App(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title(f"{APP_NAME} {__version__}")
        self.geometry("900x640")
        self.minsize(820, 580)
        self._style()

        self.scenario: Optional[str] = None
        self.disks: List[Disk] = []
        self.disk: Optional[Disk] = None
        self.diag: Optional[Diagnosis] = None
        self.work_dir = tk.StringVar()
        self.make_image = tk.BooleanVar(value=True)
        self.events: "queue.Queue" = queue.Queue()
        self.imager: Optional[Imager] = None
        self.carver: Optional[PhotoRecJob] = None
        self.found: List[FoundFile] = []
        self.busy = False
        self.live = is_live()
        self.mounter = rsc.Mounter() if sys.platform.startswith("linux") else None
        self.bl_keys: dict = {}
        self.sources: List[rsc.Source] = []
        self.plan: Optional[rsc.Plan] = None
        self.copy_cancel = threading.Event()
        self.wide = tk.BooleanVar(value=False)
        self.user_vars: dict = {}
        if self.live:
            self._live_bar()

        self.container = ttk.Frame(self, padding=24)
        self.container.pack(fill="both", expand=True)
        self.protocol("WM_DELETE_WINDOW", self.on_close)
        self.space_lbl = None
        self.start_btn = None
        self.work_dir.trace_add("write", lambda *_: self._check_dest())
        self.after(100, self._pump)
        self.show_home()

    # ---------------------------------------------------------------- outils
    def _style(self):
        s = ttk.Style(self)
        s.configure(".", font=(FONT, 10))
        s.configure("Title.TLabel", font=(FONT, 18, "bold"))
        s.configure("Sub.TLabel", font=(FONT, 10), foreground="#555")
        s.configure("H2.TLabel", font=(FONT, 12, "bold"))
        s.configure("Big.TButton", font=(FONT, 11, "bold"), padding=(16, 12))
        s.configure("Accent.TButton", font=(FONT, 10, "bold"), padding=(14, 6))

    def clear(self):
        for w in self.container.winfo_children():
            w.destroy()

    def header(self, title: str, sub: str = "", step: str = ""):
        top = ttk.Frame(self.container)
        top.pack(fill="x", pady=(0, 16))
        if step:
            ttk.Label(top, text=step, style="Sub.TLabel").pack(anchor="w")
        ttk.Label(top, text=title, style="Title.TLabel").pack(anchor="w")
        if sub:
            ttk.Label(top, text=sub, style="Sub.TLabel", wraplength=820, justify="left").pack(anchor="w", pady=(4, 0))

    def footer(self, back=None, next_text=None, next_cmd=None):
        bar = ttk.Frame(self.container)
        bar.pack(side="bottom", fill="x", pady=(16, 0))
        if back:
            ttk.Button(bar, text="← Retour", command=back).pack(side="left")
        btn = None
        if next_text:
            btn = ttk.Button(bar, text=next_text, style="Accent.TButton", command=next_cmd)
            btn.pack(side="right")
        return btn

    def banner(self, parent, text, color):
        f = tk.Frame(parent, bg=color, padx=12, pady=8)
        f.pack(fill="x", pady=(0, 12))
        tk.Label(f, text=text, bg=color, fg="white", font=(FONT, 10, "bold"),
                 wraplength=800, justify="left").pack(anchor="w")
        return f

    # ---------------------------------------------------------------- écran 1
    def show_home(self):
        self.clear()
        self.header("Que s'est-il passé ?",
                    "Choisissez la situation qui ressemble le plus à la vôtre. "
                    "Atelys Secours ne modifie jamais le disque à récupérer.")
        self.banner(self.container,
                    "Important : n'enregistrez rien et n'installez rien sur le disque concerné. "
                    "Chaque écriture peut effacer définitivement ce qui reste à récupérer.",
                    "#3a4a6b")
        for key, (title, desc) in SCENARIOS.items():
            row = ttk.Frame(self.container)
            row.pack(fill="x", pady=6)
            ttk.Button(row, text=title, style="Big.TButton", width=42,
                       command=lambda k=key: self.pick_scenario(k)).pack(side="left")
            ttk.Label(row, text=desc, style="Sub.TLabel", wraplength=380).pack(side="left", padx=16)
        missing = [n for n, p in (("PhotoRec", photorec_path()), ("TestDisk", testdisk_path())) if not p]
        if missing:
            ttk.Label(self.container, foreground=COLORS["danger"],
                      text="Attention : " + " et ".join(missing) +
                      " introuvable(s) dans le dossier « tools ». Réinstallez l'application.").pack(anchor="w", pady=12)

    def pick_scenario(self, key):
        self.scenario = key
        self.show_disks()

    # ---------------------------------------------------------------- écran 2
    def show_disks(self):
        self.clear()
        self.header("Quel disque voulez-vous récupérer ?",
                    "Branchez le disque, la clé ou la carte mémoire, puis sélectionnez-le.",
                    step="Étape 1 sur 3")
        cols = ("disque", "taille", "lettres", "etat")
        tree = ttk.Treeview(self.container, columns=cols, show="headings", height=7, selectmode="browse")
        for c, t, w in zip(cols, ("Disque", "Taille", "Lecteurs", "État Windows"), (380, 110, 130, 140)):
            tree.heading(c, text=t)
            tree.column(c, width=w, anchor="w")
        tree.pack(fill="x")
        self.diag_frame = ttk.Frame(self.container)
        self.diag_frame.pack(fill="both", expand=True, pady=12)

        actions = ttk.Frame(self.container)
        actions.pack(fill="x")
        ttk.Button(actions, text="↻ Actualiser la liste", command=lambda: self._load_disks(tree)).pack(side="left")
        self.next_btn = self.footer(back=self.show_home, next_text="Continuer →",
                                    next_cmd=self.show_rescue_sources if self.scenario == "rescue"
                                    else self.show_clone_target if self.scenario == "clone"
                                    else self.show_destination)
        self.next_btn.state(["disabled"])
        tree.bind("<<TreeviewSelect>>", lambda e: self._on_disk_selected(tree))
        self._load_disks(tree)

    def _load_disks(self, tree):
        tree.delete(*tree.get_children())
        try:
            self.disks = list_disks()
        except Exception as exc:  # noqa: BLE001
            messagebox.showerror(APP_NAME, f"Lecture des disques impossible :\n{exc}")
            self.disks = []
        for d in self.disks:
            name = f"Disque {d.number} · {d.name}" + ("  (Windows)" if d.is_system else "")
            tree.insert("", "end", iid=str(d.number),
                        values=(name, human_size(d.size), ", ".join(f"{l}:" for l in d.letters) or "—",
                                {"Healthy": "Bon", "Warning": "Avertissement", "Unhealthy": "Mauvais"}
                                .get(d.health, d.health or "?")))

    def _on_disk_selected(self, tree):
        sel = tree.selection()
        if not sel:
            return
        self.disk = next(d for d in self.disks if str(d.number) == sel[0])
        self.diag = diagnose(self.disk)
        for w in self.diag_frame.winfo_children():
            w.destroy()
        self.banner(self.diag_frame, self.diag.summary, COLORS[self.diag.level])
        for line in self.diag.details:
            ttk.Label(self.diag_frame, text="• " + line, wraplength=820, justify="left").pack(anchor="w", pady=1)
        if self.disk.is_boot_medium:
            ttk.Label(self.diag_frame, foreground=COLORS["danger"], wraplength=820,
                      text="C'est la clé Atelys Secours elle-même. Choisissez le disque de l'ordinateur.").pack(anchor="w")
        if self.scenario == "rescue":
            if self.diag.level == "danger":
                ttk.Label(self.diag_frame, foreground=COLORS["danger"], wraplength=820, justify="left",
                          text="Ce disque montre des signes de panne. Une copie fichier par fichier peut l'achever. "
                               "Si c'est possible, revenez en arrière et choisissez « Mon disque est en train de "
                               "lâcher » pour en faire d'abord une copie complète.").pack(anchor="w", pady=(8, 0))
        elif self.scenario != "clone" and self.diag.suggested != self.scenario:
            ttk.Label(self.diag_frame, foreground="#555", wraplength=820, justify="left",
                      text=f"Conseil : d'après l'analyse, la situation ressemble plutôt à "
                           f"« {SCENARIOS[self.diag.suggested][0]} ». La démarche reste sûre dans tous les cas."
                      ).pack(anchor="w", pady=(8, 0))
        self.next_btn.state(["!disabled"])

    # ---------------------------------------------------------------- écran 3
    def show_destination(self):
        assert self.disk and self.diag
        self.clear()
        self.header("Où enregistrer les fichiers retrouvés ?",
                    "Choisissez un dossier sur un AUTRE disque que celui à récupérer "
                    "(par exemple un disque externe), avec beaucoup d'espace libre.",
                    step="Étape 2 sur 3")
        self.dest_picker(self.container)

        forced = self.diag.image_first or self.scenario in ("failing", "partition")
        self.make_image.set(True if forced else self.make_image.get())
        box = ttk.LabelFrame(self.container, text=" Copie de sécurité ", padding=12)
        box.pack(fill="x", pady=8)
        cb = ttk.Checkbutton(box, variable=self.make_image, command=self._check_dest,
                             text=f"Copier d'abord tout le disque dans une image ({human_size(self.disk.size)})")
        cb.pack(anchor="w")
        expl = ("Obligatoire ici : le disque est fragile ou illisible. On le lit une seule fois, "
                "en douceur, puis tout le travail se fait sur la copie."
                if forced else
                "Recommandé. Plus sûr et permet de recommencer sans toucher au disque. "
                "Décochez si vous manquez de place : l'analyse se fera alors directement sur le disque, en lecture seule.")
        ttk.Label(box, text=expl, style="Sub.TLabel", wraplength=780, justify="left").pack(anchor="w", pady=(4, 0))
        if forced:
            cb.state(["disabled"])

        self.start_btn = self.footer(back=self.show_disks, next_text="Lancer la récupération",
                                     next_cmd=self.start_work)
        self._check_dest()

    def _browse_work(self):
        d = filedialog.askdirectory(title="Dossier de récupération")
        if d:
            self.work_dir.set(os.path.normpath(d))

    def _check_dest(self) -> bool:
        if not (self.space_lbl and self.space_lbl.winfo_exists()):
            return False
        path = self.work_dir.get().strip()
        ok, msg, color = False, "Choisissez un dossier.", "#555"
        if path:
            need = (self.disk.size if self.make_image.get() else 0) + 1024 ** 3
            try:
                free = free_space(path)
            except OSError:
                free = -1
            if destination_is_on(self.disk, path, self.disks):
                msg, color = "Ce dossier est sur le disque à récupérer : c'est interdit, choisissez un autre disque.", COLORS["danger"]
            elif free < 0:
                msg, color = "Ce dossier n'est pas accessible.", COLORS["danger"]
            elif free < need:
                msg, color = (f"Espace insuffisant : {human_size(free)} libres, il faut au moins "
                              f"{human_size(need)}."), COLORS["danger"]
            else:
                ok, msg, color = True, f"Espace libre : {human_size(free)} — c'est bon.", COLORS["ok"]
        self.space_lbl.configure(text=msg, foreground=color)
        if self.start_btn and self.start_btn.winfo_exists():
            self.start_btn.state(["!disabled"] if ok else ["disabled"])
        return ok

    # ---------------------------------------------------------------- écran 4
    def start_work(self):
        if not self._check_dest():
            return
        if not photorec_path():
            messagebox.showerror(APP_NAME, "PhotoRec est introuvable dans le dossier « tools ».")
            return
        stamp = time.strftime("%Y-%m-%d_%Hh%M")
        self.session_dir = os.path.join(self.work_dir.get(), f"AtelysSecours_{stamp}")
        os.makedirs(self.session_dir, exist_ok=True)
        self.image_path = os.path.join(self.session_dir, f"disque{self.disk.number}.img")
        self.found_dir = os.path.join(self.session_dir, "fichiers_bruts")

        self.clear()
        self.header("Récupération en cours", "Vous pouvez laisser l'ordinateur travailler. "
                    "Ne débranchez pas les disques.", step="Étape 3 sur 3")
        self.phase_lbl = ttk.Label(self.container, text="", style="H2.TLabel")
        self.phase_lbl.pack(anchor="w")
        self.bar = ttk.Progressbar(self.container, maximum=1000, length=820)
        self.bar.pack(fill="x", pady=8)
        self.stat_lbl = ttk.Label(self.container, text="", wraplength=820, justify="left")
        self.stat_lbl.pack(anchor="w")
        self.expert = ttk.Frame(self.container)
        self.expert.pack(fill="x", pady=16)
        bar = ttk.Frame(self.container)
        bar.pack(side="bottom", fill="x")
        self.stop_btn = ttk.Button(bar, text="Arrêter", command=self.stop_work)
        self.stop_btn.pack(side="left")
        self.results_btn = ttk.Button(bar, text="Voir les fichiers retrouvés →", style="Accent.TButton",
                                      command=self.show_results)
        self.results_btn.pack(side="right")
        self.results_btn.state(["disabled"])

        self.busy = True
        if self.make_image.get():
            threading.Thread(target=self._run_imaging, daemon=True).start()
        else:
            self._start_carving(self.disk.device_path)

    def _run_imaging(self):
        src = None
        try:
            src = RawSource(self.disk.device_path, self.disk.sector_size)
            self.imager = Imager(src, self.disk.size, self.image_path, retries=1,
                                 on_progress=lambda p: self.events.put(("img", p)))
            m = self.imager.run()
            self.events.put(("img_done", (self.imager.cancel.is_set(), m.total("-"))))
        except PermissionError:
            self.events.put(("error", "Accès refusé au disque. Relancez Atelys Secours en tant qu'administrateur."))
        except Exception as exc:  # noqa: BLE001
            self.events.put(("error", f"Erreur pendant la copie : {exc}"))
        finally:
            if src:
                src.close()

    def _start_carving(self, source):
        try:
            self.carver = PhotoRecJob(source, self.found_dir)
            self.carver.start()
        except Exception as exc:  # noqa: BLE001
            self.events.put(("error", f"Impossible de lancer la recherche : {exc}"))
            return
        self.phase_lbl.configure(text="Recherche des fichiers (photos, documents, vidéos…)")
        self.bar.configure(mode="indeterminate")
        self.bar.start(15)
        self.results_btn.state(["!disabled"])
        if self.scenario == "partition":
            self._show_expert(source)

    def _show_expert(self, source):
        f = ttk.LabelFrame(self.expert, text=" Mode expert : réparer la partition ", padding=12)
        f.pack(fill="x")
        ttk.Label(f, wraplength=780, justify="left", text=(
            "La recherche ci-dessus retrouve les fichiers sans leurs noms d'origine, ce qui fonctionne "
            "même si la partition est détruite. Pour retrouver les noms et l'arborescence, TestDisk peut "
            "rechercher l'ancienne partition sur la copie : Analyse → Recherche rapide → sélectionner la "
            "partition → touche P pour lister et copier les fichiers. N'utilisez « Write » que si vous "
            "savez ce que vous faites et seulement sur le disque d'origine.")).pack(anchor="w")
        ttk.Button(f, text="Ouvrir TestDisk sur la copie" if source == self.image_path else "Ouvrir TestDisk",
                   command=lambda: self._open_testdisk(source)).pack(anchor="w", pady=(8, 0))

    def _open_testdisk(self, source):
        try:
            open_testdisk(source, os.path.join(self.session_dir, "testdisk"))
        except Exception as exc:  # noqa: BLE001
            messagebox.showerror(APP_NAME, str(exc))

    def stop_work(self):
        if not messagebox.askyesno(APP_NAME, "Arrêter maintenant ? Les fichiers déjà retrouvés "
                                             "et la partie déjà copiée du disque sont conservés."):
            return
        if self.imager:
            self.imager.cancel.set()
        if self.carver:
            self.carver.stop()
        self.busy = False

    # ---------------------------------------------------------------- clonage
    def show_clone_target(self):
        self.clear()
        self.header("Vers quel nouveau disque ?",
                    f"Source : {self.disk.label}. Le nouveau disque doit être au moins aussi grand "
                    "(branché en USB avec un adaptateur, ou à la place du lecteur DVD).",
                    step="Étape 2 sur 3")
        self.banner(self.container, "TOUT le contenu du nouveau disque sera effacé et remplacé par la copie.",
                    COLORS["danger"])
        cols = ("disque", "taille")
        tree = ttk.Treeview(self.container, columns=cols, show="headings", height=6, selectmode="browse")
        for c, t, w in zip(cols, ("Nouveau disque", "Taille"), (520, 140)):
            tree.heading(c, text=t)
            tree.column(c, width=w, anchor="w")
        tree.pack(fill="x")
        targets = clone_targets(self.disk, self.disks)
        for d in targets:
            tree.insert("", "end", iid=str(d.number), values=(f"Disque {d.number} · {d.name}", human_size(d.size)))
        if not targets:
            ttk.Label(self.container, foreground=COLORS["danger"], wraplength=820, justify="left",
                      text="Aucun disque assez grand n'est branché. Branchez le nouveau disque, revenez en arrière "
                           "et actualisez la liste. Un disque plus petit que l'ancien ne peut pas recevoir un clone complet."
                      ).pack(anchor="w", pady=8)
        ttk.Label(self.container, text="Pour confirmer, tapez EFFACER :").pack(anchor="w", pady=(14, 2))
        self.clone_confirm = tk.StringVar(value="")
        ttk.Entry(self.container, textvariable=self.clone_confirm, width=20).pack(anchor="w")
        btn = self.footer(back=self.show_disks, next_text="Cloner →", next_cmd=lambda: self.start_clone(tree))
        btn.state(["disabled"])

        def refresh(*_):
            ok = bool(tree.selection()) and self.clone_confirm.get().strip().upper() == "EFFACER"
            btn.state(["!disabled"] if ok else ["disabled"])
        tree.bind("<<TreeviewSelect>>", refresh)
        self.clone_confirm.trace_add("write", refresh)

    def start_clone(self, tree):
        sel = tree.selection()
        if not sel:
            return
        self.clone_target = next(d for d in self.disks if str(d.number) == sel[0])
        try:
            check_clone(self.disk, self.clone_target)
        except CloneError as exc:
            messagebox.showerror(APP_NAME, str(exc))
            return
        self.clear()
        self.header("Clonage en cours", "Ne débranchez pas les disques et n'éteignez pas l'ordinateur.", step="Étape 3 sur 3")
        self.phase_lbl = ttk.Label(self.container, text="", style="H2.TLabel")
        self.phase_lbl.pack(anchor="w")
        self.bar = ttk.Progressbar(self.container, maximum=1000, length=820)
        self.bar.pack(fill="x", pady=8)
        self.stat_lbl = ttk.Label(self.container, text="", wraplength=820, justify="left")
        self.stat_lbl.pack(anchor="w")
        bar = ttk.Frame(self.container)
        bar.pack(side="bottom", fill="x")
        self.stop_btn = ttk.Button(bar, text="Arrêter", command=self.stop_work)
        self.stop_btn.pack(side="left")
        self.busy = True
        threading.Thread(target=self._run_clone, daemon=True).start()

    def _run_clone(self):
        self.imager = None
        try:
            self.imager = start_clone(self.disk, self.clone_target, on_progress=lambda p: self.events.put(("img", p)))
            m = self.imager.run()
            notes = [] if self.imager.cancel.is_set() else finalize_clone(self.clone_target.device_path,
                                                                           self.disk.partition_style)
            self.events.put(("clone_done", (self.imager.cancel.is_set(), m.total("-"), notes)))
        except PermissionError:
            self.events.put(("error", "Accès refusé aux disques. Relancez Atelys Secours en tant qu'administrateur."))
        except Exception as exc:  # noqa: BLE001
            self.events.put(("error", f"Erreur pendant le clonage : {exc}"))
        finally:
            try:
                if self.imager:
                    self.imager.src.close()
            except Exception:  # noqa: BLE001
                pass

    def _show_clone_done(self, data):
        cancelled, bad, notes = data
        self.busy = False
        self.stop_btn.state(["disabled"])
        if cancelled:
            self.phase_lbl.configure(text="Clonage interrompu : le nouveau disque n'est PAS utilisable en l'état.")
            return
        self.bar.configure(value=1000)
        self.phase_lbl.configure(text="Clonage terminé.")
        txt = ""
        if bad:
            txt += (f"Attention : {human_size(bad)} illisibles sur l'ancien disque ont été laissés vides. "
                    "Lancez une vérification (Atelys › SFC + DISM, CHKDSK) après le démarrage.\n\n")
        txt += "\n".join(notes)
        txt += ("\n\nÉtapes suivantes :\n"
                "1. Éteignez et mettez le nouveau disque à la place de l'ancien (gardez l'ancien quelques jours).\n"
                "2. Démarrez Windows normalement.\n"
                "3. Si le nouveau disque est plus grand : Atelys › Boîte à outils › « Agrandir C: après un clonage ».\n"
                "4. Lancez une révision Atelys : le compte rendu montrera le gain de vitesse.")
        self.stat_lbl.configure(text=txt)

    def _pump(self):
        try:
            while True:
                kind, data = self.events.get_nowait()
                if kind == "img":
                    self._show_img_progress(data)
                elif kind == "img_done":
                    cancelled, bad = data
                    if cancelled:
                        self.phase_lbl.configure(text="Copie interrompue. La partie déjà copiée est conservée "
                                                      "dans le dossier de récupération.")
                    else:
                        if bad:
                            self.stat_lbl.configure(text=f"Copie terminée. {human_size(bad)} illisibles "
                                                         "(zones abîmées, laissées vides dans la copie).")
                        self._start_carving(self.image_path)
                elif kind == "clone_done":
                    self._show_clone_done(data)
                elif kind == "error":
                    self.busy = False
                    messagebox.showerror(APP_NAME, data)
                elif kind == "sources":
                    self._show_sources(data)
                elif kind == "plan_tick":
                    if self.plan_lbl.winfo_exists():
                        self.plan_lbl.configure(text=f"{data} fichiers trouvés…")
                elif kind == "plan":
                    self._show_plan(data)
                elif kind == "copy":
                    self._show_copy(data)
                elif kind == "copy_done":
                    self._show_copy_done(data)
        except queue.Empty:
            pass
        if self.carver:
            st = self.carver.stats()
            self.stat_lbl.configure(text=f"{st.files} fichiers retrouvés ({human_size(st.bytes)}) · "
                                         f"temps écoulé : {fmt_duration(st.elapsed)}")
            if not st.running and self.busy:
                self.busy = False
                self.bar.stop()
                self.bar.configure(mode="determinate", value=1000)
                self.phase_lbl.configure(text="Recherche terminée.")
                self.stop_btn.state(["disabled"])
        self.after(500, self._pump)

    def _show_img_progress(self, p: Progress):
        self.phase_lbl.configure(text=f"Copie de sécurité du disque — {p.phase}")
        self.bar.configure(value=int(p.percent * 10))
        txt = (f"{p.percent:.1f} % · {human_size(p.copied)} sur {human_size(p.total)} · "
               f"{human_size(p.rate)}/s · reste environ {fmt_duration(p.eta)}")
        if p.bad:
            txt += f"\nZones difficiles : {human_size(p.bad)} (elles seront relues à la fin)"
        self.stat_lbl.configure(text=txt)

    # ---------------------------------------------------------------- écran 5
    def show_results(self):
        self.found = scan_results(self.found_dir)
        win = tk.Toplevel(self)
        win.title("Fichiers retrouvés")
        win.geometry("940x600")
        frame = ttk.Frame(win, padding=16)
        frame.pack(fill="both", expand=True)
        summary = summarize(self.found)
        ttk.Label(frame, style="H2.TLabel",
                  text=f"{len(self.found)} fichiers retrouvés" + ("" if not self.busy else " (la recherche continue)")
                  ).pack(anchor="w")
        ttk.Label(frame, style="Sub.TLabel", wraplength=880, justify="left",
                  text="Les noms d'origine ne sont généralement pas récupérables : les fichiers sont "
                       "rangés par type et par date. Certains peuvent être partiellement abîmés.").pack(anchor="w", pady=(0, 8))

        filt = ttk.Frame(frame)
        filt.pack(fill="x")
        cat_vars = {}
        for cat in CATEGORY_ORDER:
            if cat in summary:
                n, size = summary[cat]
                v = tk.BooleanVar(value=cat != "Autres")
                cat_vars[cat] = v
                ttk.Checkbutton(filt, variable=v, text=f"{cat} ({n}, {human_size(size)})",
                                command=lambda: refresh()).pack(side="left", padx=(0, 12))
        small = tk.BooleanVar(value=True)
        ttk.Checkbutton(frame, variable=small, command=lambda: refresh(),
                        text="Masquer les très petits fichiers (moins de 10 Ko : vignettes, icônes…)").pack(anchor="w", pady=6)

        cols = ("nom", "type", "taille", "date")
        tree = ttk.Treeview(frame, columns=cols, show="headings")
        for c, t, w in zip(cols, ("Fichier", "Type", "Taille", "Date"), (380, 120, 100, 110)):
            tree.heading(c, text=t)
            tree.column(c, width=w, anchor="w")
        sb = ttk.Scrollbar(frame, orient="vertical", command=tree.yview)
        tree.configure(yscrollcommand=sb.set)
        tree.pack(side="left", fill="both", expand=True)
        sb.pack(side="left", fill="y")
        tree.bind("<Double-1>", lambda e: self._open_file(tree))

        visible: List[FoundFile] = []

        def refresh():
            tree.delete(*tree.get_children())
            visible.clear()
            for i, f in enumerate(self.found):
                if not cat_vars.get(f.category, tk.BooleanVar(value=False)).get():
                    continue
                if small.get() and f.size < 10 * 1024:
                    continue
                visible.append(f)
                if len(visible) <= 5000:   # la liste reste fluide ; la restauration prend tout
                    tree.insert("", "end", iid=str(i), values=(f.name, f.category, human_size(f.size), f.date))
            count.configure(text=f"{len(visible)} fichiers sélectionnés")

        bottom = ttk.Frame(win, padding=(16, 0, 16, 16))
        bottom.pack(fill="x")
        count = ttk.Label(bottom, text="")
        count.pack(side="left")
        ttk.Button(bottom, text="Ouvrir le dossier brut",
                   command=lambda: open_path(self.found_dir)
                   ).pack(side="right", padx=(8, 0))
        ttk.Button(bottom, text="Restaurer la sélection…", style="Accent.TButton",
                   command=lambda: self._restore(list(visible), win)).pack(side="right")
        refresh()

    def _open_file(self, tree):
        sel = tree.selection()
        if sel:
            open_path(self.found[int(sel[0])].path)

    def _restore(self, files: List[FoundFile], parent):
        if not files:
            return
        dest = filedialog.askdirectory(parent=parent, title="Où ranger les fichiers restaurés ?")
        if not dest:
            return
        if destination_is_on(self.disk, dest, self.disks):
            messagebox.showerror(APP_NAME, "Ce dossier est sur le disque en cours de récupération. "
                                           "Choisissez un autre disque.", parent=parent)
            return
        dest = os.path.join(dest, "Fichiers récupérés")
        n = restore(files, dest)
        messagebox.showinfo(APP_NAME, f"{n} fichiers copiés dans :\n{dest}\n\nIls sont rangés par type puis par année.",
                            parent=parent)
        open_path(dest)

    # ================================================================ mode clé USB
    def _live_bar(self):
        try:
            self.attributes("-zoomed", True)
        except tk.TclError:
            pass
        bar = tk.Frame(self, bg="#1f2a3c", padx=12, pady=6)
        bar.pack(side="bottom", fill="x")
        tk.Label(bar, text="Atelys Secours — démarré depuis la clé USB. Rien n'est modifié sur l'ordinateur.",
                 bg="#1f2a3c", fg="white", font=(FONT, 9)).pack(side="left")
        for text, cmd in (("Éteindre", self._poweroff), ("Redémarrer", self._reboot),
                          ("Explorer les fichiers", lambda: open_path("/mnt"))):
            ttk.Button(bar, text=text, command=cmd).pack(side="right", padx=4)

    def _power(self, action: str, question: str):
        if self.busy and not messagebox.askyesno(APP_NAME, "Une opération est en cours. Continuer quand même ?"):
            return
        if not messagebox.askyesno(APP_NAME, question):
            return
        self.copy_cancel.set()
        if self.imager:
            self.imager.cancel.set()
        if self.carver:
            self.carver.stop()
        os.sync()
        if self.mounter:
            self.mounter.unmount_all()
        os.sync()
        subprocess.Popen(["systemctl", action])

    def _poweroff(self):
        self._power("poweroff", "Éteindre l'ordinateur ? Vous pourrez ensuite retirer la clé.")

    def _reboot(self):
        self._power("reboot", "Redémarrer l'ordinateur ? Retirez la clé pour démarrer sur Windows.")

    # ================================================================ choix de la destination
    def dest_picker(self, parent):
        """Choix du dossier de destination. Sur la clé : liste des disques où l'on peut écrire."""
        if not sys.platform.startswith("linux"):
            row = ttk.Frame(parent)
            row.pack(fill="x")
            ttk.Entry(row, textvariable=self.work_dir).pack(side="left", fill="x", expand=True)
            ttk.Button(row, text="Parcourir…", command=self._browse_work).pack(side="left", padx=(8, 0))
        else:
            box = ttk.Frame(parent)
            box.pack(fill="x")
            self.dest_choice = tk.StringVar(value="")
            self.dest_list = ttk.Frame(box)
            self.dest_list.pack(fill="x")
            row = ttk.Frame(box)
            row.pack(fill="x", pady=(6, 0))
            ttk.Button(row, text="↻ J'ai branché un disque", command=self._refresh_dest).pack(side="left")
            ttk.Button(row, text="Autre dossier…", command=self._browse_work).pack(side="left", padx=8)
            self._refresh_dest(relist=False)
        self.space_lbl = ttk.Label(parent, text="", wraplength=820, justify="left")
        self.space_lbl.pack(anchor="w", pady=8)

    def _refresh_dest(self, relist: bool = True):
        if relist:
            try:
                fresh = list_disks()
            except Exception:  # noqa: BLE001
                fresh = self.disks
            # conserver les montages déjà faits
            known = {p.device: p.mountpoints for d in self.disks for p in d.partitions if p.mountpoints}
            for d in fresh:
                for p in d.partitions:
                    if not p.mountpoints and p.device in known:
                        p.mountpoints = known[p.device]
            self.disks = fresh
            self.disk = next((d for d in fresh if d.device_path == self.disk.device_path), self.disk)
        for w in self.dest_list.winfo_children():
            w.destroy()
        cands = [(d, p) for d in self.disks if d.device_path != self.disk.device_path for p in d.partitions
                 if p.filesystem.lower() in ("ntfs", "exfat", "vfat", "ext4", "ext3", "btrfs", "xfs")
                 and p.size > 1024 ** 3]
        if not cands:
            ttk.Label(self.dest_list, foreground=COLORS["danger"], wraplength=820, justify="left",
                      text="Aucun disque disponible pour enregistrer. Branchez un disque dur externe "
                           "ou une clé USB assez grande, puis cliquez sur « J'ai branché un disque ».").pack(anchor="w")
            return
        for d, p in cands:
            who = "la clé Atelys Secours" if d.is_boot_medium else d.name
            text = f"{who} — {p.label or os.path.basename(p.device)} ({human_size(p.size)}, {p.filesystem})"
            ttk.Radiobutton(self.dest_list, text=text, value=p.device, variable=self.dest_choice,
                            command=lambda part=p: self._mount_dest(part)).pack(anchor="w", pady=2)

    def _mount_dest(self, part: Partition):
        try:
            self.config(cursor="watch")
            self.update_idletasks()
            root = self.mounter.mount_writable(part)
        except rsc.MountError as exc:
            self.dest_choice.set("")
            messagebox.showerror(APP_NAME, str(exc))
            return
        finally:
            self.config(cursor="")
        self.work_dir.set(os.path.join(root, "AtelysSecours"))

    # ================================================================ sauvetage automatique
    def show_rescue_sources(self):
        assert self.disk
        self.make_image.set(False)
        self.clear()
        self.header("Recherche de vos fichiers", "Atelys Secours ouvre le disque en lecture seule et cherche "
                    "Windows et les comptes utilisateurs.", step="Étape 2 sur 4")
        self.src_frame = ttk.Frame(self.container)
        self.src_frame.pack(fill="both", expand=True)
        ttk.Label(self.src_frame, text="Analyse en cours…", style="H2.TLabel").pack(anchor="w")
        self.rescue_next = self.footer(back=self.show_disks, next_text="Continuer →", next_cmd=self.show_rescue_dest)
        self.rescue_next.state(["disabled"])
        self.busy = True
        threading.Thread(target=self._scan_sources, daemon=True).start()

    def _scan_sources(self):
        try:
            self.events.put(("sources", rsc.find_sources(self.disk, self.mounter, self.bl_keys)))
        except Exception as exc:  # noqa: BLE001
            self.events.put(("error", f"Analyse impossible : {exc}"))

    def _show_sources(self, res):
        self.busy = False
        sources, locked, errors = res
        self.sources = sources
        f = self.src_frame
        for w in f.winfo_children():
            w.destroy()
        canvas_parent = f
        for p in locked:
            box = ttk.LabelFrame(canvas_parent, text=f" Partition chiffrée par BitLocker ({human_size(p.size)}) ",
                                 padding=10)
            box.pack(fill="x", pady=6)
            ttk.Label(box, wraplength=780, justify="left", text=(
                "Pour l'ouvrir, il faut la clé de récupération BitLocker (8 groupes de 6 chiffres). "
                "Depuis un téléphone ou un autre ordinateur, connectez-vous sur "
                "aka.ms/myrecoverykey avec le compte Microsoft du PC. Elle peut aussi être "
                "imprimée sur papier ou enregistrée sur une clé USB.")).pack(anchor="w")
            row = ttk.Frame(box)
            row.pack(fill="x", pady=(6, 0))
            key = tk.StringVar(value=self.bl_keys.get(p.device, ""))
            ttk.Entry(row, textvariable=key, width=60).pack(side="left")
            ttk.Button(row, text="Déverrouiller", style="Accent.TButton",
                       command=lambda d=p.device, k=key: self._unlock(d, k.get())).pack(side="left", padx=8)
            if p.device in self.bl_keys:
                ttk.Label(box, foreground=COLORS["danger"], text="Cette clé n'a pas fonctionné. Vérifiez-la.").pack(anchor="w")
        for e in errors:
            ttk.Label(canvas_parent, foreground=COLORS["danger"], wraplength=820, justify="left",
                      text="• " + e).pack(anchor="w")

        self.user_vars = {}
        for src in sources:
            if src.kind == "windows":
                box = ttk.LabelFrame(canvas_parent, text=f" Windows trouvé sur {src.title} ", padding=10)
                box.pack(fill="x", pady=6)
                ttk.Label(box, text="Comptes à sauver :").pack(anchor="w")
                row = ttk.Frame(box)
                row.pack(fill="x")
                for u in src.users:
                    v = tk.BooleanVar(value=True)
                    self.user_vars[(src.root, u)] = v
                    label = "Dossiers partagés (Public)" if u.lower() == "public" else u
                    ttk.Checkbutton(row, text=label, variable=v).pack(side="left", padx=(0, 16))
                if src.old_windows_users:
                    ttk.Label(box, style="Sub.TLabel", text="Un ancien Windows (Windows.old) a aussi été trouvé : "
                              "ses fichiers seront sauvés à part.").pack(anchor="w", pady=(4, 0))
            else:
                box = ttk.LabelFrame(canvas_parent, text=f" Disque de données {src.title} ", padding=10)
                box.pack(fill="x", pady=6)
                ttk.Label(box, text="Tout son contenu sera sauvé.").pack(anchor="w")

        if sources:
            ttk.Checkbutton(canvas_parent, variable=self.wide,
                            text="Chercher aussi les photos, vidéos et documents rangés ailleurs sur le disque "
                                 "(plus long)").pack(anchor="w", pady=(10, 0))
            ttk.Label(canvas_parent, style="Sub.TLabel", wraplength=820, justify="left",
                      text="Sont sauvés pour chaque compte : Bureau, Documents, Images, Vidéos, Musique, "
                           "Téléchargements, OneDrive, favoris des navigateurs, e-mails Outlook/Thunderbird "
                           "et le contenu de la Corbeille.").pack(anchor="w", pady=(4, 0))
            self.rescue_next.state(["!disabled"])
        elif not locked:
            ttk.Label(canvas_parent, wraplength=820, justify="left", style="H2.TLabel",
                      text="Aucune partition lisible n'a été trouvée sur ce disque.").pack(anchor="w")
            ttk.Label(canvas_parent, wraplength=820, justify="left",
                      text="La partition est peut-être abîmée ou effacée. La récupération en profondeur "
                           "peut encore retrouver vos fichiers.").pack(anchor="w", pady=4)
            ttk.Button(canvas_parent, text="Lancer la récupération en profondeur", style="Accent.TButton",
                       command=self._fallback_deep).pack(anchor="w", pady=6)
        if sys.platform == "win32":
            ttk.Label(canvas_parent, style="Sub.TLabel", wraplength=820, justify="left",
                      text="Une partition chiffrée par BitLocker n'apparaît pas ? Déverrouillez-la d'abord dans "
                           "l'Explorateur Windows, puis revenez en arrière et recommencez.").pack(anchor="w", pady=(8, 0))

    def _unlock(self, device: str, key: str):
        if key.strip():
            self.bl_keys[device] = key.strip()
            self.show_rescue_sources()

    def _fallback_deep(self):
        self.scenario = "partition"
        self.show_destination()

    def show_rescue_dest(self):
        self.clear()
        self.header("Où mettre vos fichiers à l'abri ?",
                    "Choisissez un disque externe ou une clé USB assez grande. "
                    "Le disque de l'ordinateur n'est jamais proposé.", step="Étape 3 sur 4")
        self.dest_picker(self.container)
        self.start_btn = self.footer(back=self.show_rescue_sources, next_text="Faire l'inventaire →",
                                     next_cmd=self._start_plan)
        self._check_dest()

    def _start_plan(self):
        if not self._check_dest():
            return
        users = {}
        for (root, user), v in self.user_vars.items():
            if v.get():
                users.setdefault(root, []).append(user)
        for src in self.sources:
            users.setdefault(src.root, [])
        self.clear()
        self.header("Inventaire de vos fichiers", "Atelys Secours liste tout ce qui doit être sauvé.",
                    step="Étape 4 sur 4")
        self.plan_lbl = ttk.Label(self.container, text="0 fichier trouvé…", style="H2.TLabel")
        self.plan_lbl.pack(anchor="w")
        bar = ttk.Progressbar(self.container, mode="indeterminate", length=820)
        bar.pack(fill="x", pady=8)
        bar.start(15)
        self.copy_cancel.clear()
        self.busy = True
        threading.Thread(target=lambda: self.events.put(("plan", rsc.build_plan(
            self.sources, users, self.wide.get(),
            on_tick=lambda n: self.events.put(("plan_tick", n)), cancel=self.copy_cancel))), daemon=True).start()

    def _show_plan(self, plan: "rsc.Plan"):
        self.busy = False
        self.plan = plan
        self.clear()
        self.header("Prêt à sauvegarder", f"{len(plan.items)} fichiers, {human_size(plan.total)} au total.",
                    step="Étape 4 sur 4")
        tree = ttk.Treeview(self.container, columns=("n", "taille"), show="tree headings", height=10)
        tree.heading("#0", text="Catégorie")
        tree.heading("n", text="Fichiers")
        tree.heading("taille", text="Taille")
        tree.column("#0", width=420)
        for g, (n, b) in sorted(plan.per_group.items(), key=lambda kv: -kv[1][1]):
            tree.insert("", "end", text=g, values=(n, human_size(b)))
        tree.pack(fill="x")
        if plan.cloud_only:
            ttk.Label(self.container, style="Sub.TLabel", wraplength=820, justify="left",
                      text=f"{plan.cloud_only} fichiers OneDrive ne sont que dans le cloud : ils ne sont pas sur "
                           "ce disque mais restent disponibles sur onedrive.live.com.").pack(anchor="w", pady=4)
        free = free_space(self.work_dir.get())
        ok = free > plan.total + 512 * 1024 ** 2
        ttk.Label(self.container, foreground=COLORS["ok" if ok else "danger"], wraplength=820, justify="left",
                  text=(f"Espace libre sur la destination : {human_size(free)} — c'est suffisant." if ok else
                        f"Pas assez de place : il faut {human_size(plan.total)}, il reste {human_size(free)}. "
                        "Choisissez un disque plus grand, ou décochez des comptes.")).pack(anchor="w", pady=8)
        btn = self.footer(back=self.show_rescue_dest, next_text="Lancer la sauvegarde", next_cmd=self._start_copy)
        if not ok:
            btn.state(["disabled"])

    def _start_copy(self):
        stamp = time.strftime("%Y-%m-%d %Hh%M")
        self.rescue_dest = os.path.join(self.work_dir.get(), f"Sauvegarde du {stamp}")
        self.clear()
        self.header("Sauvegarde en cours", "Ne débranchez pas les disques. Vous pouvez arrêter à tout moment : "
                    "en relançant vers le même dossier, la copie reprendra où elle en était.")
        self.copy_lbl = ttk.Label(self.container, text="", style="H2.TLabel")
        self.copy_lbl.pack(anchor="w")
        self.copy_bar = ttk.Progressbar(self.container, maximum=1000, length=820)
        self.copy_bar.pack(fill="x", pady=8)
        self.copy_stat = ttk.Label(self.container, text="", wraplength=820, justify="left")
        self.copy_stat.pack(anchor="w")
        bar = ttk.Frame(self.container)
        bar.pack(side="bottom", fill="x")
        ttk.Button(bar, text="Arrêter", command=self.copy_cancel.set).pack(side="left")
        self.copy_cancel.clear()
        self.busy = True

        def run():
            rep = rsc.copy_plan(self.plan, self.rescue_dest, cancel=self.copy_cancel,
                                on_progress=lambda p: self.events.put(("copy", p)))
            if hasattr(os, "sync"):
                os.sync()
            self.events.put(("copy_done", rep))
        threading.Thread(target=run, daemon=True).start()

    def _show_copy(self, p: "rsc.CopyProgress"):
        self.copy_lbl.configure(text=f"{p.percent:.0f} % — {p.done_files} fichiers sur {p.total_files}")
        self.copy_bar.configure(value=int(p.percent * 10))
        remaining = (p.total_bytes - p.done_bytes) / p.rate if p.rate else None
        txt = (f"{human_size(p.done_bytes)} sur {human_size(p.total_bytes)} · {human_size(p.rate)}/s · "
               f"reste environ {fmt_duration(remaining)}\n{p.current}")
        if p.failed:
            txt += f"\n{p.failed} fichier(s) illisible(s), listés dans le rapport final."
        self.copy_stat.configure(text=txt)

    def _show_copy_done(self, r: dict):
        self.busy = False
        self.clear()
        if r["cancelled"]:
            self.header("Sauvegarde interrompue", "Relancez la sauvegarde vers le même disque pour la terminer : "
                        "les fichiers déjà copiés ne seront pas recopiés.")
        else:
            self.header("C'est terminé !", "Vos fichiers sont à l'abri." +
                        (" Vous pouvez éteindre l'ordinateur et retirer la clé." if self.live else ""))
        lines = [f"{r['copied']} fichiers sauvés dans :", self.rescue_dest]
        if r["failed"]:
            lines.append(f"{len(r['failed'])} fichiers n'ont pas pu être lus (liste dans le rapport). "
                         "S'ils sont importants, essayez la récupération en profondeur.")
        if r["cloud_only"]:
            lines.append(f"{r['cloud_only']} fichiers OneDrive sont uniquement dans le cloud.")
        for l in lines:
            ttk.Label(self.container, text=l, wraplength=820, justify="left").pack(anchor="w", pady=2)
        row = ttk.Frame(self.container)
        row.pack(anchor="w", pady=16)
        ttk.Button(row, text="Ouvrir le dossier", style="Accent.TButton",
                   command=lambda: open_path(self.rescue_dest)).pack(side="left")
        ttk.Button(row, text="Lire le rapport",
                   command=lambda: open_path(os.path.join(self.rescue_dest, "RAPPORT - lisez-moi.txt"))
                   ).pack(side="left", padx=8)
        if self.live:
            ttk.Button(row, text="Éteindre l'ordinateur", command=self._poweroff).pack(side="left")
        self.footer(back=self.show_home)

    def on_close(self):
        if self.busy and not messagebox.askyesno(APP_NAME, "Une récupération est en cours. Quitter quand même ?"):
            return
        if self.imager:
            self.imager.cancel.set()
        if self.carver:
            self.carver.stop()
        self.copy_cancel.set()
        if self.mounter:
            self.mounter.unmount_all()
        self.destroy()


def open_path(path: str) -> None:
    if hasattr(os, "startfile"):
        os.startfile(path)
    else:
        for opener in ("pcmanfm", "xdg-open"):
            try:
                subprocess.Popen([opener, path])
                return
            except OSError:
                continue


def is_live() -> bool:
    return os.environ.get("RECUPFACILE_LIVE") == "1" or os.path.isdir("/run/live/medium")


def ensure_admin() -> bool:
    """Relance l'application en administrateur si besoin (accès brut aux disques)."""
    if sys.platform.startswith("linux"):
        if os.geteuid() != 0:
            root = tk.Tk()
            root.withdraw()
            messagebox.showerror(APP_NAME, "Atelys Secours doit être lancé en administrateur : sudo python3 -m recupfacile")
            root.destroy()
            return False
        return True
    if sys.platform != "win32":
        return True
    try:
        if ctypes.windll.shell32.IsUserAnAdmin():
            return True
    except Exception:  # noqa: BLE001
        return True
    params = " ".join(f'"{a}"' for a in sys.argv[1:])
    exe = sys.executable
    workdir = os.path.dirname(exe)
    if not getattr(sys, "frozen", False):   # lancé avec « python -m recupfacile »
        params = f'-m recupfacile {params}'
        workdir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ctypes.windll.shell32.ShellExecuteW(None, "runas", exe, params, workdir, 1)
    return False


def main():
    if sys.platform == "win32":
        try:
            ctypes.windll.shcore.SetProcessDpiAwareness(1)   # texte net sur écrans haute résolution
        except Exception:  # noqa: BLE001
            pass
    if not ensure_admin():
        return
    App().mainloop()
