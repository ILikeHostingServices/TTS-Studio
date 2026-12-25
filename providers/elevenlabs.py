# providers/elevenlabs.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# ElevenLabs: audio and voice list. The engine value is the model ID.

from urllib.parse import quote

import keystore
from providers import web

NAME = "ElevenLabs"
KEY_SERVICE = "elevenlabs"
ENGINES = ("eleven_multilingual_v2", "eleven_flash_v2_5", "eleven_v4")
USES_REGION = False
DEFAULT_VOICE = ""
BASE = "https://api.elevenlabs.io"


def _headers():
    return {"xi-api-key": keystore.get("elevenlabs")}


def synthesize(request, work_dir):
    if request["text"].lstrip().startswith("<speak"):
        raise web.ProviderError("ElevenLabs does not take <speak> SSML. Switch to Polly, "
                                "or remove the SSML tags.")
    body = {"text": request["text"]}
    if request.get("engine"):
        body["model_id"] = request["engine"]
    if request.get("language"):
        body["language_code"] = request["language"]
    url = (f"{BASE}/v1/text-to-speech/{quote(request['voice'], safe='')}"
           "?output_format=mp3_44100_128")
    source = work_dir / "source.mp3"
    source.write_bytes(web.request(NAME, url, _headers(), body))
    return ["-i", str(source)]


def voices(engine="", region=""):
    found, token = [], ""
    while True:
        url = f"{BASE}/v2/voices?page_size=100"
        if token:
            url += f"&next_page_token={quote(token, safe='')}"
        page = web.parse_json(NAME, web.request(NAME, url, _headers()))
        for voice in page.get("voices", []):
            labels = voice.get("labels") or {}
            found.append({"name": voice.get("name") or "", "language": labels.get("language", ""),
                          "gender": labels.get("gender", ""), "id": voice.get("voice_id") or ""})
        token = page.get("next_page_token") if page.get("has_more") else ""
        if not token:
            return found
