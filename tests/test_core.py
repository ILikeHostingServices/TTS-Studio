# tests/test_core.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Prompts, providers, batches, and the command line.

import contextlib
import io
import json
import threading
import unittest
from unittest import mock

from helpers import TestCase, wav_info

import apppaths
import core
import providers
import ttsstudio
from providers import polly, web


class Prompts(TestCase):
    def test_wav_and_prompt_file(self):
        wav = core.new_prompt(self.request(text='Caf\u00e9 "there"'), self.out)
        self.assertEqual(wav_info(wav)[0], 8000)
        saved = core.load_prompt(self.out / "t.prompt.json")
        self.assertEqual(saved["text"], 'Caf\u00e9 "there"')
        self.assertEqual([p.name for p in self.out.iterdir() if p.suffix == ".part"], [])

    def test_loads_a_version_1_prompt_file(self):
        path = self.work / "old.prompt.json"
        path.write_bytes(b"\xef\xbb\xbf" + json.dumps(
            {"Name": "old", "Provider": "Polly", "Voice": "Matthew", "Engine": "neural",
             "Region": None, "SampleRate": 16000, "Text": "hi"}).encode())
        old = core.load_prompt(path)
        self.assertEqual((old["speed"], old["normalize"], old["sample_rate"]), (1.0, False, 16000))

    def test_speed_and_even_volume(self):
        slow = core.new_prompt(self.request(name="slow", speed=0.5), self.out)
        self.assertAlmostEqual(wav_info(slow)[1], 2, delta=0.2)
        plain = core.new_prompt(self.request(name="plain"), self.out)
        loud = core.new_prompt(self.request(name="loud", normalize=True), self.out)
        self.assertGreater(wav_info(loud)[2], 2 * wav_info(plain)[2])
        self.assertEqual(wav_info(loud)[0], 8000)

    def test_bad_input_is_refused(self):
        for changes, message in (({"speed": 3}, "Speed"), ({"text": " "}, "text"),
                                 ({"voice": ""}, "voice"), ({"sample_rate": 44100}, "Rate"),
                                 ({"provider": "Nope"}, "Unknown")):
            with self.assertRaisesRegex(core.PromptError, message):
                core.new_prompt(self.request(**changes), self.out)
        for name in ("a/b", "a\\b", "..\\x", "CON", "com1.backup", "trailing.", "", "a:b"):
            with self.assertRaisesRegex(core.PromptError, "valid file name"):
                core.prompt_name(name)
        self.assertEqual(core.prompt_name(" greet.WAV "), "greet")

    def test_failure_keeps_the_old_wav(self):
        wav = core.new_prompt(self.request(), self.out)
        before = wav.read_bytes()
        self.stubs.web_error = "Unauthorized"
        with self.assertRaisesRegex(web.ProviderError, "Telnyx request failed: Unauthorized"):
            core.new_prompt(self.request(), self.out)
        self.assertEqual(wav.read_bytes(), before)


class Providers(TestCase):
    def test_telnyx_ssml_and_language(self):
        core.new_prompt(self.request(text="<speak>hi</speak>", voice="AWS.Polly.Joanna",
                                     language="en-US"), self.out)
        body = self.stubs.calls[-1]["body"]
        self.assertEqual((body["text_type"], body["language"]), ("ssml", "en-US"))
        with self.assertRaisesRegex(web.ProviderError, "only with AWS"):
            core.new_prompt(self.request(text="<speak>hi</speak>", voice="Telnyx.Ultra.Clara"),
                            self.out)

    def test_elevenlabs_request(self):
        core.new_prompt(self.request(provider="ElevenLabs", voice="a/1", language="es",
                                     engine="eleven_flash_v2_5"), self.out)
        call = self.stubs.calls[-1]
        self.assertIn("/v1/text-to-speech/a%2F1?output_format=mp3_44100_128", call["url"])
        self.assertEqual(call["body"]["model_id"], "eleven_flash_v2_5")
        self.assertEqual(call["body"]["language_code"], "es")
        self.assertEqual(call["headers"]["xi-api-key"], "fake-eleven")

    def test_polly_through_boto3(self):
        core.new_prompt(self.request(provider="Polly", engine="neural", voice="Matthew",
                                     text="<speak>hi</speak>", language="en-US"), self.out)
        call = self.stubs.calls[-1]
        self.assertEqual((call["TextType"], call["LanguageCode"], call["OutputFormat"]),
                         ("ssml", "en-US", "pcm"))
        self.stubs.polly_error = "denied"
        with self.assertRaisesRegex(web.ProviderError, "Polly request failed: denied"):
            core.new_prompt(self.request(provider="Polly", engine="neural"), self.out)

    def test_polly_through_the_aws_cli(self):
        seen = {}
        real_run = apppaths.run

        def run(args, **kwargs):
            if args[0] != "fake-aws":
                return real_run(args, **kwargs)
            text = args[args.index("--text") + 1].removeprefix("file://")
            with open(text, "rb") as handle:
                seen["text"] = handle.read().decode("utf-8")
            seen["encoding"] = kwargs["env"]["AWS_CLI_FILE_ENCODING"]
            seen["args"] = args
            with open(args[-1], "wb") as handle:
                handle.write(b"\x00\x01" * 16000)
            return mock.Mock(returncode=0, stdout=b"", stderr=b"")

        self.patch(mock.patch.object(polly, "_boto3", lambda: None))
        self.patch(mock.patch.object(apppaths, "run", run))
        find = apppaths.find_tool
        self.patch(mock.patch.object(apppaths, "find_tool",
                                     lambda n: "fake-aws" if n == "aws" else find(n)))
        core.new_prompt(self.request(provider="Polly", engine="neural", text="Caf\u00e9 \u2019",
                                     region="us-east-1"), self.out)
        self.assertEqual((seen["text"], seen["encoding"]), ("Caf\u00e9 \u2019", "UTF-8"))
        self.assertIn("us-east-1", seen["args"])

    def test_voice_lists(self):
        self.assertEqual(providers.ALL["Telnyx"].voices()[0]["id"], "Telnyx.Ultra.Clara")
        self.assertEqual(providers.ALL["Polly"].voices("neural")[0]["id"], "Joanna")
        self.assertEqual([v["id"] for v in providers.ALL["ElevenLabs"].voices()], ["a1", "b2"])


class Batches(TestCase):
    DEFAULTS = {"provider": "Telnyx", "voice": "Telnyx.Ultra.Clara", "sample_rate": 8000}

    def csv(self, text, encoding="utf-8-sig"):
        path = self.work / "batch.csv"
        path.write_bytes(text.encode(encoding))
        return path

    def items(self):
        return core.import_batch(self.csv(
            'Name,Text,Provider,Voice,Speed\nmain,"Caf\u00e9, press 1\nor 2",,,\n'
            "hours,Open daily,polly,Joanna,1.25\n"), self.DEFAULTS)

    def test_rows_use_defaults_and_overrides(self):
        first, second = self.items()
        self.assertEqual((first["voice"], first["text"]),
                         ("Telnyx.Ultra.Clara", "Caf\u00e9, press 1\nor 2"))
        self.assertEqual((second["provider"], second["engine"], second["speed"]),
                         ("Polly", "neural", 1.25))

    def test_run_skip_cancel_and_failure(self):
        items = self.items()
        self.assertEqual([r["status"] for r in core.run_batch(items, self.out)], ["Saved"] * 2)
        self.assertEqual([r["status"] for r in core.run_batch(items, self.out)], ["Skipped"] * 2)
        stop = threading.Event()
        stop.set()
        self.assertEqual([r["status"] for r in core.run_batch(items, self.out, True, stop)],
                         ["Cancelled"] * 2)
        self.stubs.polly_error = "denied"
        self.assertEqual([r["status"] for r in core.run_batch(items, self.out, True)],
                         ["Saved", "Failed"])

    def test_every_problem_is_listed(self):
        with self.assertRaises(core.PromptError) as caught:
            core.import_batch(self.csv("Name,Text,Speed\na,hi,\nA,hi,\nb,,\nc,hi,9\n"),
                              self.DEFAULTS)
        for line in ("Line 3", "Line 4", "Line 5"):
            self.assertIn(line, str(caught.exception))

    def test_ansi_and_empty_files_are_refused(self):
        with self.assertRaisesRegex(core.PromptError, "not UTF-8"):
            core.import_batch(self.csv("Name,Text\na,caf\u00e9\n", "cp1252"), self.DEFAULTS)
        with self.assertRaisesRegex(core.PromptError, "no rows"):
            core.import_batch(self.csv("Name,Text\n"), self.DEFAULTS)

    def test_results_file_cannot_run_formulas(self):
        path = core.write_results([{"name": "=1+1", "status": "Failed", "message": "@x"}],
                                  self.out)
        self.assertIn("'=1+1,Failed,'@x", path.read_text(encoding="utf-8-sig"))


class CommandLine(TestCase):
    def run_main(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = ttsstudio.main(list(args))
        return code, out.getvalue(), err.getvalue()

    def test_batch_exit_codes(self):
        path = self.work / "cli.csv"
        path.write_text("Name,Text\nmain,hi\n", encoding="utf-8")
        args = ("--batch", str(path), "--output", str(self.out), "--voice", "v")
        self.assertEqual(self.run_main(*args)[0], 0)
        code, out, _ = self.run_main(*args)
        self.assertEqual(code, 1)
        self.assertIn("Skipped", out)
        self.assertEqual(self.run_main(*args, "--force")[0], 0)

    def test_errors_are_reported(self):
        code, _, err = self.run_main("--batch", "missing.csv", "--output", str(self.out))
        self.assertEqual(code, 1)
        self.assertIn("Error:", err)
        self.assertIn("missing.csv", (self.work / "data" / "tts-studio.log").read_text())

    def test_voice_list(self):
        code, out, _ = self.run_main("--voices")
        self.assertEqual(code, 0)
        self.assertIn("Telnyx.Ultra.Clara", out)


if __name__ == "__main__":
    unittest.main()
