# providers/telnyx.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Telnyx text-to-speech: audio and voice list.

import re

import keystore
from providers import web

NAME = "Telnyx"
KEY_SERVICE = "telnyx"
ENGINES = ()
USES_REGION = False
DEFAULT_VOICE = ""
BASE = "https://api.telnyx.com/v2/text-to-speech"


def _headers():
    return {"Authorization": f"Bearer {keystore.get('telnyx')}"}


def synthesize(request, work_dir):
    body = {"text": request["text"], "voice": request["voice"]}
    if request.get("language"):
        body["language"] = request["language"]
    if request["text"].lstrip().startswith("<speak"):
        # Telnyx accepts SSML only for its AWS Polly and Azure voices
        if not re.match(r"(AWS|Azure)\.", request["voice"], re.IGNORECASE):
            raise web.ProviderError("Telnyx accepts SSML only with AWS. or Azure. voices. "
                                    "Change the voice, or remove the SSML tags.")
        body["text_type"] = "ssml"
    source = work_dir / "source.mp3"
    source.write_bytes(web.request(NAME, f"{BASE}/speech", _headers(), body))
    return ["-i", str(source)]


def voices(engine="", region=""):
    reply = web.parse_json(NAME, web.request(NAME, f"{BASE}/voices", _headers()))
    return [{"name": v.get("name") or "", "language": v.get("language") or "",
             "gender": v.get("gender") or "", "id": v.get("id") or ""}
            for v in reply.get("voices", [])]
