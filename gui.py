#!/usr/bin/env python3
#
# gui.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# The TTS Studio window. Slow work runs in a thread and reports back through a
# queue that the window thread reads, so Tk is only touched from one thread.

import json
import os
import queue
import subprocess
import sys
import threading
import tkinter as tk
import webbrowser
from pathlib import Path
from tkinter import filedialog, messagebox, simpledialog, ttk

import apppaths
import audio
import core
import keystore
import providers
import theme
import version

PROJECT_URL = "https://github.com/ILikeHostingServices/TTS-Studio"


class VoicePicker(tk.Toplevel):
    def __init__(self, app, voices):
        super().__init__(app.root)
        self.title("Choose a Voice")
        self.geometry("700x440")
        self.transient(app.root)
        self.result = None
        self.voices = sorted(voices, key=lambda v: (v["language"], v["name"]))
        frame = ttk.Frame(self, padding=10)
        frame.pack(fill="both", expand=True)
        frame.columnconfigure(1, weight=1)
        frame.rowconfigure(1, weight=1)
        ttk.Label(frame, text="Filter").grid(row=0, column=0, sticky="w", padx=(0, 8))
        self.filter = tk.StringVar()
        entry = ttk.Entry(frame, textvariable=self.filter)
        entry.grid(row=0, column=1, columnspan=2, sticky="ew")
        self.tree = ttk.Treeview(frame, columns=("name", "language", "gender", "id"),
                                 show="headings", selectmode="browse")
        for column, title, width in (("name", "Name", 160), ("language", "Language", 100),
                                     ("gender", "Gender", 70), ("id", "Voice ID", 320)):
            self.tree.heading(column, text=title)
            self.tree.column(column, width=width, stretch=column == "id")
        self.tree.grid(row=1, column=0, columnspan=2, sticky="nsew", pady=8)
        scroll = ttk.Scrollbar(frame, orient="vertical", command=self.tree.yview)
        scroll.grid(row=1, column=2, sticky="ns", pady=8)
        self.tree.configure(yscrollcommand=scroll.set)
        buttons = ttk.Frame(frame)
        buttons.grid(row=2, column=0, columnspan=3, sticky="e")
        ttk.Button(buttons, text="Use Voice", style="Accent.TButton",
                   command=self.accept).pack(side="left", padx=(0, 8))
        ttk.Button(buttons, text="Cancel", command=self.destroy).pack(side="left")
        self.filter.trace_add("write", lambda *a: self.fill())
        self.tree.bind("<Double-1>", lambda e: self.accept())
        self.bind("<Return>", lambda e: self.accept())
        self.bind("<Escape>", lambda e: self.destroy())
        self.fill()
        app.theme.style_widgets(self)
        self.configure(background=app.theme.colors["bg"])
        theme.set_title_bar_dark(self, app.theme.name == "dark")
        entry.focus_set()

    def fill(self):
        needle = self.filter.get().lower()
        self.tree.delete(*self.tree.get_children())
        for v in self.voices:
            values = (v["name"], v["language"], v["gender"], v["id"])
            if needle in " ".join(values).lower():
                self.tree.insert("", "end", values=values)

    def accept(self):
        chosen = self.tree.selection()
        if chosen:
            self.result = str(self.tree.item(chosen[0], "values")[3])
            self.destroy()


class App:
    def __init__(self, root):
        self.root = root
        self.settings_file = apppaths.data_dir() / "settings.json"
        self.settings = self.load_settings()
        self.queue = queue.Queue()
        self.cancel_event = threading.Event()
        self.busy = False
        self.last_wav = None
        self.last_provider = None
        self.voices_by_provider = {n: self.settings.get(f"{n}Voice") or m.DEFAULT_VOICE
                                   for n, m in providers.ALL.items()}
        self.engines_by_provider = {n: self.settings.get(f"{n}Engine") or ""
                                    for n in providers.ALL}
        root.title(f"{version.APP_NAME} v{version.RELEASE}")
        self.theme = theme.Theme(root, self.settings.get("Theme", "system"))
        self.build()
        self.restore()
        self.theme.apply()
        root.update_idletasks()
        root.minsize(root.winfo_reqwidth(), root.winfo_reqheight())
        root.protocol("WM_DELETE_WINDOW", self.close)
        self.poll_job = root.after(100, self.poll)

    # ------------------------------------------------------------ dialogs
    # Kept as methods so the window test can stand in for them

    def ask_yes_no(self, text):
        return messagebox.askyesno(version.APP_NAME, text, parent=self.root)

    def ask_yes_no_cancel(self, text):
        return messagebox.askyesnocancel(version.APP_NAME, text, parent=self.root)

    def show_error(self, text):
        messagebox.showerror(version.APP_NAME, text, parent=self.root)

    def show_info(self, text):
        messagebox.showinfo(version.APP_NAME, text, parent=self.root)

    def pick_voice(self, voices):
        picker = VoicePicker(self, voices)
        picker.grab_set()
        self.root.wait_window(picker)
        return picker.result

    def fail(self, error):
        self.status.set("Failed")
        core.log(str(error))
        self.show_error(str(error))

    # ------------------------------------------------------------- layout

    def build(self):
        root = self.root
        root.columnconfigure(0, weight=1)
        root.rowconfigure(1, weight=1)

        bar = ttk.Frame(root, style="Menubar.TFrame")
        bar.grid(row=0, column=0, sticky="ew")
        menus = {}
        for title in ("File", "View", "Help"):
            button = ttk.Menubutton(bar, text=title, style="Menubar.TMenubutton")
            button.pack(side="left")
            menus[title] = tk.Menu(button, tearoff=False)
            button["menu"] = menus[title]
        menus["File"].add_command(label="Load Prompt...", command=self.load_prompt)
        menus["File"].add_command(label="Batch CSV...", command=self.batch)
        menus["File"].add_command(label="Open Output Folder", command=self.open_folder)
        menus["File"].add_command(label="Open Log Folder",
                                  command=lambda: self.reveal(apppaths.data_dir()))
        menus["File"].add_separator()
        menus["File"].add_command(label="Exit", command=self.close)
        self.theme_choice = tk.StringVar(value=self.theme.mode)
        for mode in theme.MODES:
            menus["View"].add_radiobutton(label=f"{theme.MODE_LABELS[mode]} Theme", value=mode,
                                          variable=self.theme_choice,
                                          command=lambda: self.theme.set_mode(self.theme_choice.get()))
        menus["Help"].add_command(label="Project Page", command=lambda: webbrowser.open(PROJECT_URL))
        menus["Help"].add_command(label="About", command=lambda: self.show_info(
            f"{version.APP_NAME} v{version.RELEASE}\nILHS Software, LLC\nApache License 2.0"))

        main = ttk.Frame(root, padding=(14, 10))
        main.grid(row=1, column=0, sticky="nsew")
        main.columnconfigure(1, weight=1)
        main.columnconfigure(3, weight=1)

        self.provider = tk.StringVar()
        self.voice = tk.StringVar()
        self.engine = tk.StringVar()
        self.region = tk.StringVar()
        self.name = tk.StringVar()
        self.rate = tk.StringVar(value="8000")
        self.folder = tk.StringVar()
        self.speed = tk.StringVar(value="1.00")
        self.language = tk.StringVar()
        self.normalize = tk.BooleanVar(value=True)
        self.status = tk.StringVar(value="Ready")

        def label(text, row, column):
            ttk.Label(main, text=text).grid(row=row, column=column, sticky="w",
                                            padx=(0 if column == 0 else 12, 8), pady=3)

        label("Provider", 0, 0)
        self.provider_box = ttk.Combobox(main, textvariable=self.provider, state="readonly",
                                         values=list(providers.ALL))
        self.provider_box.grid(row=0, column=1, sticky="w", pady=3)
        self.provider_box.bind("<<ComboboxSelected>>", lambda e: self.provider_changed())
        label("Voice", 1, 0)
        ttk.Entry(main, textvariable=self.voice).grid(row=1, column=1, columnspan=3,
                                                      sticky="ew", pady=3)
        self.voices_button = ttk.Button(main, text="Voices...", command=self.list_voices)
        self.voices_button.grid(row=1, column=4, sticky="ew", padx=(8, 0), pady=3)
        label("Engine or Model", 2, 0)
        self.engine_box = ttk.Combobox(main, textvariable=self.engine, state="readonly", width=24)
        self.engine_box.grid(row=2, column=1, sticky="w", pady=3)
        label("AWS Region", 2, 2)
        self.region_entry = ttk.Entry(main, textvariable=self.region)
        self.region_entry.grid(row=2, column=3, columnspan=2, sticky="ew", pady=3)
        label("File Name", 3, 0)
        ttk.Entry(main, textvariable=self.name).grid(row=3, column=1, sticky="ew", pady=3)
        label("Rate (Hz)", 3, 2)
        ttk.Combobox(main, textvariable=self.rate, state="readonly", width=8,
                     values=[str(r) for r in core.SAMPLE_RATES]).grid(row=3, column=3,
                                                                     sticky="w", pady=3)
        label("Output Folder", 4, 0)
        ttk.Entry(main, textvariable=self.folder).grid(row=4, column=1, columnspan=3,
                                                       sticky="ew", pady=3)
        ttk.Button(main, text="Browse", command=self.browse).grid(row=4, column=4, sticky="ew",
                                                                  padx=(8, 0), pady=3)
        label("Speed", 5, 0)
        ttk.Spinbox(main, textvariable=self.speed, from_=0.5, to=2.0, increment=0.05,
                    format="%.2f", width=8).grid(row=5, column=1, sticky="w", pady=3)
        label("Language", 5, 2)
        ttk.Entry(main, textvariable=self.language, width=10).grid(row=5, column=3,
                                                                  sticky="w", pady=3)
        ttk.Checkbutton(main, text="Even Out Volume", variable=self.normalize).grid(
            row=6, column=1, sticky="w", pady=3)

        label("Text or SSML", 7, 0)
        holder = ttk.Frame(main)
        holder.grid(row=8, column=0, columnspan=5, sticky="nsew", pady=(2, 8))
        holder.columnconfigure(0, weight=1)
        holder.rowconfigure(0, weight=1)
        main.rowconfigure(8, weight=1)
        self.text = tk.Text(holder, height=10, width=72, wrap="word", undo=True)
        self.text.grid(row=0, column=0, sticky="nsew")
        scroll = ttk.Scrollbar(holder, orient="vertical", command=self.text.yview)
        scroll.grid(row=0, column=1, sticky="ns")
        self.text.configure(yscrollcommand=scroll.set)

        buttons = ttk.Frame(main)
        buttons.grid(row=9, column=0, columnspan=5, sticky="ew")
        self.buttons = {}
        for key, text, command, style in (
                ("generate", "Generate", self.generate, "Accent.TButton"),
                ("play", "Play", self.play, "TButton"),
                ("load", "Load Prompt", self.load_prompt, "TButton"),
                ("batch", "Batch CSV", self.batch, "TButton"),
                ("cancel", "Cancel", self.cancel, "TButton"),
                ("key", "Set API Key", self.set_key, "TButton")):
            button = ttk.Button(buttons, text=text, command=command, style=style)
            button.pack(side="right" if key == "key" else "left", padx=(0, 0 if key == "key" else 8))
            self.buttons[key] = button
        self.buttons["play"].state(["disabled"])
        self.buttons["cancel"].state(["disabled"])
        ttk.Label(main, textvariable=self.status).grid(row=10, column=0, columnspan=5,
                                                       sticky="w", pady=(8, 0))
        ttk.Label(main, style="Muted.TLabel",
                  text=f"{version.APP_NAME} - v{version.RELEASE} - Built {version.RELEASE_DATE}"
                  ).grid(row=11, column=0, columnspan=5, sticky="w")

    # ----------------------------------------------------------- settings

    def load_settings(self):
        try:
            saved = json.loads(self.settings_file.read_text(encoding="utf-8-sig"))
            if not isinstance(saved, dict):
                raise ValueError("not a settings file")
        except FileNotFoundError:
            return {}
        except (OSError, ValueError) as error:
            core.log(f"Settings file unreadable: {error}")
            return {}
        # Settings from version 1.1 stored the Polly engine as Engine
        saved.setdefault("PollyEngine", saved.get("Engine", ""))
        return saved

    def restore(self):
        s = self.settings
        self.provider.set(s["Provider"] if s.get("Provider") in providers.ALL else "Telnyx")
        self.provider_changed()
        self.rate.set(str(s.get("SampleRate") or 8000))
        try:
            self.speed.set(f"{float(s.get('Speed') or 1):.2f}")
        except (TypeError, ValueError):
            self.speed.set("1.00")
        self.normalize.set(bool(s.get("Normalize", True)))
        self.region.set(s.get("Region") or "")
        self.language.set(s.get("Language") or "")
        folder = s.get("OutputFolder") or ""
        if not folder:
            default = apppaths.default_output_dir()
            try:
                default.mkdir(parents=True, exist_ok=True)
                folder = str(default)
            except OSError as error:
                core.log(f"Default output folder not created: {error}")
        self.folder.set(folder)

    def save_settings(self):
        self.remember_provider()
        saved = {"Provider": self.provider.get(), "Region": self.region.get(),
                 "SampleRate": self.rate.get(), "Speed": self.speed.get(),
                 "Language": self.language.get(), "Normalize": self.normalize.get(),
                 "OutputFolder": self.folder.get(), "Theme": self.theme.mode}
        for name in providers.ALL:
            saved[f"{name}Voice"] = self.voices_by_provider[name]
            saved[f"{name}Engine"] = self.engines_by_provider[name]
        self.settings_file.parent.mkdir(parents=True, exist_ok=True)
        self.settings_file.write_text(json.dumps(saved, indent=2), encoding="utf-8")

    def remember_provider(self):
        if self.last_provider:
            self.voices_by_provider[self.last_provider] = self.voice.get()
            self.engines_by_provider[self.last_provider] = self.engine.get()

    def provider_changed(self):
        self.remember_provider()
        name = self.provider.get()
        module = providers.ALL[name]
        self.last_provider = name
        self.voice.set(self.voices_by_provider[name])
        self.engine_box["values"] = list(module.ENGINES)
        engine = self.engines_by_provider[name]
        self.engine.set(engine if engine in module.ENGINES else
                        (module.ENGINES[0] if module.ENGINES else ""))
        self.engine_box.state(["!disabled", "readonly"] if module.ENGINES else ["disabled"])
        self.region_entry.state(["!disabled"] if module.USES_REGION else ["disabled"])
        if not self.busy:
            self.buttons["key"].state(["!disabled"] if module.KEY_SERVICE else ["disabled"])

    # ------------------------------------------------------------ actions

    def request(self):
        """The window's fields, without name and text."""
        module = providers.ALL[self.provider.get()]
        try:
            speed = float(self.speed.get())
        except ValueError:
            raise core.PromptError("Speed must be a number from 0.5 to 2.") from None
        return {"provider": self.provider.get(), "voice": self.voice.get().strip(),
                "engine": self.engine.get() if module.ENGINES else "",
                "region": self.region.get().strip() if module.USES_REGION else "",
                "language": self.language.get().strip(), "sample_rate": int(self.rate.get()),
                "speed": speed, "normalize": self.normalize.get()}

    def browse(self):
        folder = filedialog.askdirectory(parent=self.root, initialdir=self.folder.get() or None)
        if folder:
            self.folder.set(folder)

    def reveal(self, folder):
        try:
            Path(folder).mkdir(parents=True, exist_ok=True)
            if os.name == "nt":
                os.startfile(folder)
            else:
                subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", str(folder)])
        except OSError as error:
            self.fail(error)

    def open_folder(self):
        if self.folder.get():
            self.reveal(self.folder.get())

    def set_busy(self, busy, cancellable=False):
        self.busy = busy
        for key in ("generate", "load", "batch", "key"):
            self.buttons[key].state(["disabled" if busy else "!disabled"])
        self.voices_button.state(["disabled" if busy else "!disabled"])
        self.provider_box.state(["disabled"] if busy else ["!disabled", "readonly"])
        self.buttons["cancel"].state(["!disabled" if busy and cancellable else "disabled"])
        if not busy and not providers.ALL[self.provider.get()].KEY_SERVICE:
            self.buttons["key"].state(["disabled"])

    def start(self, work, done, status, cancellable=False):
        """Runs work() in a thread; done(result) runs on the window thread."""
        self.set_busy(True, cancellable)
        self.status.set(status)
        self.cancel_event.clear()

        def target():
            try:
                self.queue.put(("done", done, work()))
            except Exception as error:
                self.queue.put(("error", None, error))

        threading.Thread(target=target, daemon=True).start()

    def poll(self):
        try:
            while True:
                kind, done, value = self.queue.get_nowait()
                if kind == "progress":
                    self.status.set(value)
                    continue
                self.set_busy(False)
                if kind == "error":
                    self.fail(value)
                else:
                    done(value)
        except queue.Empty:
            pass
        self.poll_job = self.root.after(100, self.poll)

    def generate_items(self, items, overwrite):
        folder = self.folder.get()

        def work():
            return core.run_batch(items, folder, overwrite, self.cancel_event,
                                  lambda text: self.queue.put(("progress", None, text)))

        self.start(work, lambda results: self.finished(results, folder), "Generating...",
                   cancellable=len(items) > 1)

    def finished(self, results, folder):
        saved = [r for r in results if r["status"] == "Saved"]
        problems = [r for r in results if r["status"] != "Saved"]
        if saved:
            self.last_wav = saved[-1]["message"]
            self.buttons["play"].state(["!disabled"])
        if len(results) == 1:
            if saved:
                self.status.set(f"Saved {self.last_wav}")
            elif problems[0]["status"] == "Failed":
                self.fail(problems[0]["message"])
            else:
                self.status.set(problems[0]["status"])
            return
        summary = f"Saved {len(saved)} of {len(results)}"
        self.status.set(summary)
        try:
            report = core.write_results(results, folder)
        except OSError as error:
            self.fail(f"{summary}, but the results file was not written: {error}")
            return
        if problems:
            first = "\n".join(f"{r['name']}: {r['status']} {r['message']}" for r in problems[:8])
            self.show_info(f"{summary}. Full list: {report}\n\n{first}")

    def generate(self):
        if self.busy:
            return
        try:
            item = self.request()
            item["name"] = core.prompt_name(self.name.get())
            self.name.set(item["name"])
            item["text"] = self.text.get("1.0", "end-1c")
            folder = self.folder.get()
            target = Path(folder) / f"{item['name']}.wav" if folder else None
            if target and target.exists() and not self.ask_yes_no(
                    f"Replace {target} and its prompt file?"):
                return
            self.generate_items([item], True)
        except Exception as error:
            self.fail(error)

    def batch(self):
        if self.busy:
            return
        path = filedialog.askopenfilename(parent=self.root, filetypes=[("CSV Files", "*.csv")])
        if path:
            self.run_csv(path)

    def run_csv(self, path):
        try:
            folder = self.folder.get()
            if not folder or not Path(folder).is_dir():
                raise core.PromptError("Choose an output folder that exists.")
            items = core.import_batch(path, self.request())
            if not self.ask_yes_no(f"Generate {len(items)} prompts? "
                                   "Each one is billed by its provider."):
                return
            overwrite = False
            conflicts = core.existing(items, folder)
            if conflicts:
                answer = self.ask_yes_no_cancel(
                    f"{len(conflicts)} file(s) already exist. Replace them? "
                    "No keeps them and skips those rows.")
                if answer is None:
                    return
                overwrite = answer
            self.generate_items(items, overwrite)
        except Exception as error:
            self.fail(error)

    def cancel(self):
        self.cancel_event.set()
        self.status.set("Cancelling after the current prompt...")

    def list_voices(self):
        if self.busy:
            return
        try:
            request = self.request()
        except Exception as error:
            self.fail(error)
            return
        module = providers.ALL[request["provider"]]
        engine = request["engine"] if request["provider"] == "Polly" else ""

        def done(voices):
            self.status.set("Ready")
            chosen = self.pick_voice(voices)
            if chosen:
                self.voice.set(chosen)

        self.start(lambda: module.voices(engine, request["region"]), done, "Loading voices...")

    def play(self):
        try:
            audio.play(self.last_wav)
        except Exception as error:
            self.fail(error)

    def set_key(self):
        service = providers.ALL[self.provider.get()].KEY_SERVICE
        if not service:
            return
        key = simpledialog.askstring(version.APP_NAME, f"Paste the {service} API key.",
                                     show="*", parent=self.root)
        if key:
            try:
                keystore.save(service, key)
                self.status.set(f"{service} key saved by your operating system")
            except Exception as error:
                self.fail(error)

    def load_prompt(self):
        if self.busy:
            return
        path = filedialog.askopenfilename(parent=self.root,
                                          filetypes=[("Prompt Files", "*.prompt.json")])
        if path:
            self.open_prompt(path)

    def open_prompt(self, path):
        try:
            p = core.load_prompt(path)
        except Exception as error:
            self.fail(error)
            return
        self.provider.set(p["provider"])
        self.provider_changed()
        self.voice.set(p["voice"])
        if p["engine"]:
            self.engine.set(p["engine"])
        self.region.set(p["region"])
        self.rate.set(str(p["sample_rate"]))
        self.speed.set(f"{p['speed']:.2f}")
        self.language.set(p["language"])
        self.normalize.set(p["normalize"])
        self.name.set(p["name"])
        self.text.delete("1.0", "end")
        self.text.insert("1.0", p["text"])
        self.folder.set(str(Path(path).parent))

    def close(self):
        if self.busy:
            self.status.set("Still working. Click Cancel, or wait, then close.")
            return
        try:
            self.save_settings()
        except OSError as error:
            core.log(f"Settings not saved: {error}")
            self.show_error(f"Settings were not saved: {error}")
        self.theme.stop()
        self.root.after_cancel(self.poll_job)
        self.root.destroy()


def main():
    if os.name == "nt":
        import ctypes
        try:  # must be set before any window exists
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("ILHS.TTSStudio.GUI")
            ctypes.windll.shcore.SetProcessDpiAwareness(1)
        except (AttributeError, OSError):
            pass
    # className sets the Linux WM_CLASS used to match the .desktop menu entry
    root = tk.Tk(className="TtsStudio")
    icon = apppaths.BUNDLE_DIR / "assets" / "icon.png"
    if icon.is_file():
        root._icon_image = tk.PhotoImage(file=str(icon))
        root.iconphoto(True, root._icon_image)
    app = App(root)
    if "--smoke-test" in sys.argv[1:]:   # package tests: open, report, close
        root.update()
        if sys.stdout:   # the Windows window program has no console
            print(root.title(), flush=True)
        app.theme.stop()
        root.after_cancel(app.poll_job)
        root.destroy()
        return
    root.mainloop()


if __name__ == "__main__":
    main()
