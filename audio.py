#!/usr/bin/env python3
#
# audio.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# ffmpeg conversion (speed, even volume, mono 16-bit WAV) and playback.

import json
import os
import subprocess
import sys

import apppaths

# Integrated loudness target (LUFS) and true peak ceiling (dBTP) for Even Volume
LOUDNESS_TARGET = -16
PEAK_CEILING = -1.5


class AudioError(Exception):
    pass


def ffmpeg():
    tool = apppaths.find_tool("ffmpeg")
    if not tool:
        raise AudioError("ffmpeg was not found. Install it, then restart TTS Studio.")
    return tool


def _run(arguments):
    result = apppaths.run([ffmpeg()] + arguments, timeout=300)
    errors = result.stderr.decode("utf-8", errors="replace")
    if result.returncode != 0:
        raise AudioError(f"ffmpeg failed (exit {result.returncode}): {errors.strip()[-800:]}")
    return errors


def filters(input_args, speed=1.0, normalize=False):
    """The -af value for speed and Even Volume, or '' for neither."""
    chain = [f"atempo={speed:g}"] if speed != 1 else []
    if normalize:
        target = f"loudnorm=I={LOUDNESS_TARGET}:TP={PEAK_CEILING}:LRA=11"
        report = _run(["-nostdin", "-hide_banner", "-nostats"] + input_args
                      + ["-af", ",".join(chain + [f"{target}:print_format=json"]),
                         "-f", "null", "-"])
        try:
            measured = json.loads(report[report.rindex("{"):report.rindex("}") + 1])
            values = [measured[k] for k in
                      ("input_i", "input_tp", "input_lra", "input_thresh", "target_offset")]
        except (ValueError, KeyError):
            raise AudioError("ffmpeg did not report a loudness measurement.") from None
        # Silence or a clip under about half a second cannot be measured: leave it
        if "inf" not in values[0] and "nan" not in values[0]:
            chain.append(f"{target}:measured_I={values[0]}:measured_TP={values[1]}"
                         f":measured_LRA={values[2]}:measured_thresh={values[3]}"
                         f":offset={values[4]}:linear=true")
    return ",".join(chain)


def convert(input_args, output, sample_rate, speed=1.0, normalize=False):
    chain = filters(input_args, speed, normalize)
    _run(["-nostdin", "-loglevel", "error", "-y"] + input_args
         + (["-af", chain] if chain else [])
         + ["-ar", str(sample_rate), "-ac", "1", "-c:a", "pcm_s16le", str(output)])


def play(path):
    """Starts playing a WAV file without waiting for it to finish."""
    if os.name == "nt":
        import winsound
        winsound.PlaySound(str(path), winsound.SND_FILENAME | winsound.SND_ASYNC)
        return
    players = ([["afplay"]] if sys.platform == "darwin" else
               [["paplay"], ["aplay", "-q"], ["ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet"]])
    for player in players:
        tool = apppaths.find_tool(player[0])
        if tool:
            subprocess.Popen([tool] + player[1:] + [str(path)], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
    raise AudioError("No audio player was found (paplay, aplay, or ffplay).")
