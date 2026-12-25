# providers/web.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# HTTPS for the providers. Redirects are refused, because following one would
# send the API key to wherever it points.

import json
import urllib.error
import urllib.request


class ProviderError(Exception):
    pass


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


_opener = urllib.request.build_opener(_NoRedirect)


def request(service, url, headers, body=None):
    """GET, or POST when body (a dict) is given. Returns the response bytes."""
    headers = dict(headers, **{"User-Agent": "tts-studio"})
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json; charset=utf-8"
    try:
        with _opener.open(urllib.request.Request(url, data=data, headers=headers),
                          timeout=60) as response:
            return response.read()
    except urllib.error.HTTPError as error:
        # The response body says what was wrong (bad voice, no balance, and so on)
        detail = error.read(500).decode("utf-8", errors="replace")
        raise ProviderError(f"{service} request failed: HTTP {error.code} {error.reason} "
                            f"{detail}".strip()) from None
    except (urllib.error.URLError, OSError) as error:
        reason = getattr(error, "reason", error)
        raise ProviderError(f"{service} request failed: {reason}") from None


def parse_json(service, data):
    try:
        return json.loads(data.decode("utf-8"))
    except ValueError:
        raise ProviderError(f"{service} sent a reply that is not JSON.") from None
