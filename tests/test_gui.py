# tests/test_gui.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Drives the real window with stand-in providers. Set TTS_STUDIO_SHOTS to a
# folder to save screenshots (needs Pillow).

import os
import time
import tkinter as tk
import unittest
from pathlib import Path

from helpers import TestCase

import gui


class Window(TestCase):
    def setUp(self):
        super().setUp()
        self.root = tk.Tk()
        self.app = gui.App(self.root)
        self.messages = []
        self.app.ask_yes_no = lambda text: True
        self.app.ask_yes_no_cancel = lambda text: True
        self.app.show_error = self.messages.append
        self.app.show_info = self.messages.append
        self.app.folder.set(str(self.out))
        self.addCleanup(self.destroy)

    def destroy(self):
        if self.root is not None:
            self.app.busy = False
            self.app.close()
            self.root = None

    def wait(self):
        deadline = time.time() + 60
        self.root.update()
        while self.app.busy and time.time() < deadline:
            self.root.update()
            time.sleep(0.02)
        self.assertFalse(self.app.busy, "the window stayed busy")

    def shot(self, window, name):
        folder = os.environ.get("TTS_STUDIO_SHOTS")
        if not folder:
            return
        from PIL import ImageGrab
        window.lift()
        for _ in range(20):
            window.update()
            time.sleep(0.02)
        x, y = window.winfo_rootx(), window.winfo_rooty()
        box = (x, y, x + window.winfo_width(), y + window.winfo_height())
        Path(folder).mkdir(parents=True, exist_ok=True)
        ImageGrab.grab(bbox=box).save(Path(folder) / f"{name}.png")

    def fill(self):
        self.app.voice.set("Telnyx.Ultra.Clara")
        self.app.name.set("welcome.wav")
        self.app.text.insert("1.0", "Thank you for calling. For sales, press 1.")

    def test_generate(self):
        self.fill()
        self.app.buttons["generate"].invoke()
        self.wait()
        self.assertTrue((self.out / "welcome.wav").is_file())
        self.assertIn("welcome.wav", self.app.status.get())
        self.assertFalse(self.app.buttons["play"].instate(["disabled"]))
        self.assertEqual(self.messages, [])
        self.app.theme.set_mode("light")
        self.shot(self.root, "main-light")
        self.app.theme.set_mode("dark")
        self.shot(self.root, "main-dark")

    def test_provider_error_is_shown(self):
        self.fill()
        self.stubs.web_error = "Unauthorized"
        self.app.buttons["generate"].invoke()
        self.wait()
        self.assertIn("Telnyx request failed: Unauthorized", self.messages[0])

    def test_voice_is_kept_per_provider(self):
        self.app.voice.set("mine")
        for name in ("Polly", "ElevenLabs", "Telnyx"):
            self.app.provider.set(name)
            self.app.provider_changed()
        self.assertEqual(self.app.voice.get(), "mine")
        self.app.provider.set("Polly")
        self.app.provider_changed()
        self.assertTrue(self.app.buttons["key"].instate(["disabled"]))
        self.assertEqual(self.app.engine.get(), "neural")

    def test_voice_picker(self):
        picker = gui.VoicePicker(self.app, [
            {"name": "Clara", "language": "en-US", "gender": "female", "id": "Telnyx.Ultra.Clara"},
            {"name": "Joanna", "language": "en-US", "gender": "female", "id": "AWS.Polly.Joanna"}])
        self.shot(picker, "voices")
        picker.filter.set("cla")
        rows = picker.tree.get_children()
        self.assertEqual(len(rows), 1)
        picker.tree.selection_set(rows[0])
        picker.accept()
        self.assertEqual(picker.result, "Telnyx.Ultra.Clara")

    def test_list_voices_button(self):
        picked = []
        self.app.pick_voice = lambda voices: picked.extend(voices) or "Telnyx.Ultra.Clara"
        self.app.voices_button.invoke()
        self.wait()
        self.assertEqual((picked[0]["name"], self.app.voice.get()), ("Clara", "Telnyx.Ultra.Clara"))

    def test_batch_and_load_prompt(self):
        path = self.work / "menu.csv"
        path.write_text("Name,Text\none,hi\ntwo,hello\n", encoding="utf-8")
        self.app.voice.set("v")
        self.app.run_csv(path)
        self.wait()
        self.assertEqual(self.app.status.get(), "Saved 2 of 2")
        self.assertTrue((self.out / "batch-results.csv").is_file())
        self.app.voice.set("changed")
        self.app.open_prompt(self.out / "two.prompt.json")
        self.assertEqual((self.app.voice.get(), self.app.text.get("1.0", "end-1c")), ("v", "hello"))

    def test_settings_are_kept(self):
        self.app.voice.set("kept")
        self.destroy()
        self.root = tk.Tk()
        self.app = gui.App(self.root)
        self.assertEqual((self.app.voice.get(), self.app.folder.get()), ("kept", str(self.out)))


if __name__ == "__main__":
    unittest.main()
