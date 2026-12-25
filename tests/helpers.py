# tests/helpers.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Shared setup: a private data folder and stand-in providers, so tests use no
# keys, no network, and no real settings. Needs ffmpeg.

import io
import json
import math
import os
import shutil
import struct
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from providers import polly, web  # noqa: E402


def tone(rate=16000, seconds=1.0, level=1600):
    """A quiet 440 Hz tone as 16-bit PCM."""
    return b"".join(struct.pack("<h", int(level * math.sin(2 * math.pi * 440 * i / rate)))
                    for i in range(int(rate * seconds)))


def wav_bytes():
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(16000)
        handle.writeframes(tone())
    return buffer.getvalue()


class Stubs:
    """Stands in for the web APIs and Polly. Set web_error or polly_error to fail."""

    def __init__(self):
        self.calls = []
        self.web_error = ""
        self.polly_error = ""

    def request(self, service, url, headers, body=None):
        self.calls.append({"url": url, "headers": headers, "body": body})
        if self.web_error:
            raise web.ProviderError(f"{service} request failed: {self.web_error}")
        if body is not None:
            return wav_bytes()   # ffmpeg reads the content, not the file extension
        if "/v2/voices" in url:
            if "next_page_token" in url:
                page = {"voices": [{"voice_id": "b2", "name": "Bo"}], "has_more": False}
            else:
                page = {"voices": [{"voice_id": "a1", "name": "Ada", "labels": {"gender": "female"}}],
                        "has_more": True, "next_page_token": "n"}
        else:
            page = {"voices": [{"name": "Clara", "id": "Telnyx.Ultra.Clara", "language": "en-US",
                                "gender": "female"}]}
        return json.dumps(page).encode()

    def client(self, boto3, region):
        return self

    def synthesize_speech(self, **options):
        self.calls.append(options)
        if self.polly_error:
            raise RuntimeError(self.polly_error)
        return {"AudioStream": io.BytesIO(tone())}

    def describe_voices(self, **options):
        return {"Voices": [{"Id": "Joanna", "Name": "Joanna", "LanguageCode": "en-US",
                            "Gender": "Female"}]}


class TestCase(unittest.TestCase):
    def setUp(self):
        self.work = Path(tempfile.mkdtemp(prefix="tts-test-"))
        self.addCleanup(shutil.rmtree, self.work, True)
        self.out = self.work / "out"
        self.out.mkdir()
        self.stubs = Stubs()
        self.patch(mock.patch.dict(os.environ, {
            "TTS_STUDIO_DATA_DIR": str(self.work / "data"),
            "TELNYX_API_KEY": "fake", "ELEVENLABS_API_KEY": "fake-eleven"}))
        self.patch(mock.patch.object(web, "request", self.stubs.request))
        self.patch(mock.patch.object(polly, "_boto3", lambda: object()))
        self.patch(mock.patch.object(polly, "_client", self.stubs.client))

    def patch(self, patcher):
        patcher.start()
        self.addCleanup(patcher.stop)

    def request(self, **changes):
        value = {"provider": "Telnyx", "name": "t", "text": "hi", "voice": "v", "engine": "",
                 "region": "", "language": "", "sample_rate": 8000, "speed": 1.0,
                 "normalize": False}
        value.update(changes)
        return value


def wav_info(path):
    """(sample rate, seconds, peak)"""
    with wave.open(str(path), "rb") as handle:
        frames = handle.readframes(handle.getnframes())
        rate = handle.getframerate()
    samples = struct.unpack(f"<{len(frames) // 2}h", frames)
    return rate, len(samples) / rate, max(map(abs, samples))
