#!/usr/bin/env python3
#
# build_packages.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Builds the .deb and .rpm packages with nfpm from the layout stage.sh makes.
#   python3 packaging/linux/build_packages.py --out release

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import version  # noqa: E402

NAME = "tts-studio"
DEPENDS = {
    "deb": {"depends": ["python3 (>= 3.9)", "python3-tk", "ffmpeg"],
            "recommends": ["python3-boto3", "libsecret-tools", "pulseaudio-utils | alsa-utils",
                           "xdg-utils"]},
    "rpm": {"depends": ["python3 >= 3.9", "(python3-tkinter or python3-tk)", "/usr/bin/ffmpeg"],
            "recommends": ["python3-boto3", "/usr/bin/secret-tool", "xdg-utils"]},
}


def nfpm_config(kind, stage):
    contents = [{"dst": f"/usr/share/{d}", "type": "dir", "file_info": {"mode": 0o755}}
                for d in (NAME, f"{NAME}/assets", f"{NAME}/providers", f"doc/{NAME}")]
    for path in sorted(p for p in stage.rglob("*") if p.is_file()):
        mode = 0o755 if os.access(path, os.X_OK) else 0o644
        contents.append({"src": str(path), "dst": "/" + path.relative_to(stage).as_posix(),
                         "file_info": {"mode": mode}})
    return {
        "name": NAME, "arch": "all" if kind == "deb" else "noarch", "platform": "linux",
        "version": version.RELEASE, "release": "1", "section": "sound", "priority": "optional",
        "maintainer": "ILHS Software, LLC <337515992+ILHS-Owner@users.noreply.github.com>",
        "vendor": "ILHS Software, LLC",
        "homepage": "https://github.com/ILikeHostingServices/TTS-Studio",
        "license": "Apache-2.0",
        "description": "Makes phone system recordings from text.\n"
                       "Turns text into mono WAV prompts with Telnyx, Amazon Polly, or ElevenLabs.",
        "contents": contents, **DEPENDS[kind],
    }


def build(kind, out, nfpm):
    work = ROOT / "build" / "linux" / kind
    shutil.rmtree(work, ignore_errors=True)
    stage = work / "stage"
    subprocess.run(["bash", str(ROOT / "packaging/linux/stage.sh"), str(stage), kind], check=True)
    config = work / "nfpm.json"      # JSON is valid YAML, which nfpm reads
    config.write_text(json.dumps(nfpm_config(kind, stage), indent=2), encoding="utf-8")
    out.mkdir(parents=True, exist_ok=True)
    subprocess.run([nfpm, "package", "--config", str(config), "--packager", kind,
                    "--target", str(out)], check=True)


def main(argv=None):
    p = argparse.ArgumentParser(description="Build the .deb and .rpm packages.")
    p.add_argument("--out", default="release")
    p.add_argument("--nfpm", default=shutil.which("nfpm") or "nfpm")
    args = p.parse_args(argv)
    for kind in ("deb", "rpm"):
        build(kind, (ROOT / args.out).resolve(), args.nfpm)


if __name__ == "__main__":
    sys.exit(main())
