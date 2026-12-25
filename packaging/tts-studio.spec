# -*- mode: python ; coding: utf-8 -*-
#
# tts-studio.spec
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# PyInstaller recipe for the Windows app: one folder with a window program
# ("TTS Studio.exe") and a command line program (tts-studio.exe) sharing one
# bundled Python, Tkinter, and boto3. FFmpeg is not bundled (its license); the
# installer offers to install it with winget.
#
#   python -m PyInstaller packaging/tts-studio.spec --noconfirm --clean

from pathlib import Path

ROOT = Path(SPECPATH).parent                     # noqa: F821 (set by PyInstaller)
ICON = str(ROOT / "assets" / "icon.ico")
datas = [(str(ROOT / "assets" / "icon.ico"), "assets"), (str(ROOT / "assets" / "icon.png"), "assets"),
         (str(ROOT / "LICENSE"), "."), (str(ROOT / "NOTICE"), ".")]
excludes = ["unittest", "pydoc_data", "test", "PIL"]

gui = Analysis([str(ROOT / "ttsstudio_gui.pyw")], pathex=[str(ROOT)], datas=datas, excludes=excludes)
cli = Analysis([str(ROOT / "ttsstudio.py")], pathex=[str(ROOT)], excludes=excludes)
gui_exe = EXE(PYZ(gui.pure), gui.scripts, [], exclude_binaries=True, name="TTS Studio",
              console=False, icon=ICON, upx=False)
cli_exe = EXE(PYZ(cli.pure), cli.scripts, [], exclude_binaries=True, name="tts-studio",
              console=True, icon=ICON, upx=False)
COLLECT(gui_exe, gui.binaries, gui.datas, cli_exe, cli.binaries, cli.datas,
        name="TTS-Studio", upx=False)
