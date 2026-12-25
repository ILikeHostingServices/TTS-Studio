#!/usr/bin/env python3
#
# apppaths.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Where settings, keys, logs, and output go on each operating system, and how
# to find the helper programs (ffmpeg and the AWS CLI).

import os
import shutil
import subprocess
import sys
from pathlib import Path

FROZEN = bool(getattr(sys, "frozen", False))
APP_DIR = (Path(sys.executable).resolve().parent if FROZEN
           else Path(__file__).resolve().parent)
BUNDLE_DIR = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parent))


def data_dir():
    """Settings, saved keys, and the log. On Windows this is the folder the
    PowerShell version (1.x) used, so its settings and keys carry over."""
    if os.environ.get("TTS_STUDIO_DATA_DIR"):
        return Path(os.environ["TTS_STUDIO_DATA_DIR"])
    if os.name == "nt":
        return Path(os.environ.get("APPDATA") or Path.home()) / "TTS-Studio"
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "TTS-Studio"
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "tts-studio"


def documents_dir():
    """The user's real Documents folder, including when it has been moved."""
    if os.name == "nt":
        try:
            import ctypes
            from ctypes import wintypes
            buf = ctypes.create_unicode_buffer(wintypes.MAX_PATH)
            if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, buf) == 0 and buf.value:
                return Path(buf.value)
        except (AttributeError, OSError):
            pass
    home = Path(os.environ.get("SNAP_REAL_HOME") or Path.home())
    if sys.platform.startswith("linux") and not os.environ.get("SNAP_REAL_HOME"):
        try:
            out = subprocess.run(["xdg-user-dir", "DOCUMENTS"], capture_output=True,
                                 text=True, timeout=3).stdout.strip()
            if out and Path(out) != home and Path(out).is_absolute():
                return Path(out)
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    return home / "Documents"


def default_output_dir():
    return documents_dir() / "TTS Studio"


def find_tool(name):
    """Full path of a helper program, or None. Looks next to the app, on PATH,
    then where installers put it (PATH is stale right after an install, and
    macOS apps started from Finder do not get Homebrew's folders)."""
    exe = name + (".exe" if os.name == "nt" else "")
    for folder in (APP_DIR / "tools", APP_DIR / "tools" / name / "bin"):
        if (folder / exe).is_file():
            return str(folder / exe)
    found = shutil.which(name)
    if found:
        return found
    if os.name == "nt":
        local = os.environ.get("LOCALAPPDATA", "")
        program_files = os.environ.get("ProgramFiles", "")
        folders = [Path(local) / "Microsoft" / "WinGet" / "Links"] if local else []
        if name == "aws":
            folders += [Path(local) / "Programs" / "Amazon" / "AWSCLIV2",
                        Path(program_files) / "Amazon" / "AWSCLIV2"]
    else:
        folders = [Path("/opt/homebrew/bin"), Path("/usr/local/bin")]
    for folder in folders:
        if (folder / exe).is_file():
            return str(folder / exe)
    return None


def run(args, **kwargs):
    """subprocess.run with captured output and no console window on Windows."""
    if os.name == "nt":
        kwargs.setdefault("creationflags", subprocess.CREATE_NO_WINDOW)
    if "input" not in kwargs:
        kwargs.setdefault("stdin", subprocess.DEVNULL)
    return subprocess.run(args, capture_output=True, **kwargs)
