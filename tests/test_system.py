# tests/test_system.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# The parts that differ by operating system: the key stores and the HTTPS
# layer. Windows and macOS use the real DPAPI and Keychain; Linux uses a
# stand-in secret-tool, as a build machine has no Secret Service.

import http.server
import os
import subprocess
import sys
import threading
import unittest
from unittest import mock

from helpers import ROOT, TestCase

import apppaths
import keystore

REAL_WEB = __import__("providers.web").web.request


class Keys(TestCase):
    def setUp(self):
        super().setUp()
        os.environ.pop("TELNYX_API_KEY")
        if sys.platform.startswith("linux"):
            tool = self.work / "secret-tool"
            tool.write_text('#!/bin/sh\nf="$0.value"\ncase "$1" in\n'
                            'store) cat > "$f";;\nlookup) cat "$f" 2>/dev/null || exit 1;;\nesac\n')
            tool.chmod(0o755)
            find = apppaths.find_tool
            self.patch(mock.patch.object(
                apppaths, "find_tool",
                lambda n: str(tool) if n == "secret-tool" else find(n)))
        elif sys.platform == "darwin":
            self.patch(mock.patch.object(keystore, "STORE_NAME", "TTS-Studio-test"))
            self.addCleanup(subprocess.run, ["security", "delete-generic-password", "-s",
                                             "TTS-Studio-test"], capture_output=True, check=False)

    def test_missing_key_fails_closed(self):
        with self.assertRaisesRegex(keystore.KeyStoreError, "No telnyx key"):
            keystore.get("telnyx")

    def test_saved_key_reads_back(self):
        keystore.save("telnyx", "  stored-test-value \n")
        self.assertEqual(keystore.get("telnyx"), "stored-test-value")
        if os.name == "nt":
            self.assertNotIn("stored-test-value", keystore.key_file("telnyx").read_text())

    def test_environment_wins_and_is_trimmed(self):
        os.environ["TELNYX_API_KEY"] = " padded \n"
        self.assertEqual(keystore.get("telnyx"), "padded")

    def test_junk_is_refused(self):
        for key in ("", 'a"b', "a\nb", "a\\b"):
            with self.assertRaises(keystore.KeyStoreError):
                keystore.save("telnyx", key)

    @unittest.skipUnless(os.name == "nt", "reads a key written by Windows PowerShell")
    def test_reads_a_version_1_key_file(self):
        path = keystore.key_file("telnyx")
        path.parent.mkdir(parents=True, exist_ok=True)
        script = ("ConvertTo-SecureString 'from-version-1' -AsPlainText -Force | "
                  f"ConvertFrom-SecureString | Set-Content -LiteralPath '{path}'")
        subprocess.run(["powershell.exe", "-NoProfile", "-Command", script], check=True)
        self.assertEqual(keystore.get("telnyx"), "from-version-1")


class Https(unittest.TestCase):
    def setUp(self):
        seen = self.seen = []

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                seen.append(self.path)
                if self.path == "/moved":
                    self.send_response(302)
                    self.send_header("Location", "/stolen")
                    self.end_headers()
                    return
                self.send_response(401 if self.path == "/denied" else 200)
                self.end_headers()
                self.wfile.write(b'{"errors":"bad key"}' if self.path == "/denied" else b"ok")

            def log_message(self, *args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.base = f"http://127.0.0.1:{server.server_port}"
        # Keep a proxy setting from catching the loopback address
        patcher = mock.patch.dict(os.environ, {"no_proxy": "127.0.0.1", "NO_PROXY": "127.0.0.1"})
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_reply_and_error_body(self):
        from providers import web
        self.assertEqual(REAL_WEB("X", self.base + "/", {}), b"ok")
        with self.assertRaisesRegex(web.ProviderError, "X request failed: HTTP 401 .*bad key"):
            REAL_WEB("X", self.base + "/denied", {})

    def test_redirects_are_not_followed(self):
        from providers import web
        with self.assertRaises(web.ProviderError):
            REAL_WEB("X", self.base + "/moved", {"Authorization": "Bearer secret"})
        self.assertNotIn("/stolen", self.seen)


class Command(unittest.TestCase):
    def test_version_runs_as_a_program(self):
        result = subprocess.run([sys.executable, str(ROOT / "ttsstudio.py"), "--version"],
                                capture_output=True, text=True, check=True)
        self.assertIn("TTS Studio v", result.stdout)


if __name__ == "__main__":
    unittest.main()
