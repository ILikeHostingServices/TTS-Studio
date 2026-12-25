# providers/polly.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Amazon Polly: audio and voice list, through boto3 when it is installed (it
# comes inside the Windows app and Linux packages) and the AWS CLI otherwise.
# Both use the credentials and region the AWS tools already have.

import json
import os

import apppaths
from providers import web

NAME = "Polly"
KEY_SERVICE = None
ENGINES = ("neural", "generative", "long-form", "standard")
USES_REGION = True
DEFAULT_VOICE = "Matthew"


def _boto3():
    try:
        import boto3
    except ImportError:
        return None
    return boto3


def _client(boto3, region):
    return boto3.session.Session().client("polly", region_name=region or None)


def _cli(arguments, region):
    aws = apppaths.find_tool("aws")
    if not aws:
        raise web.ProviderError("Polly needs the AWS CLI or the boto3 package. Neither was found.")
    if region:
        arguments = arguments + ["--region", region]
    # The CLI reads file:// text in the Windows code page unless told otherwise
    result = apppaths.run([aws] + arguments, timeout=120,
                          env=dict(os.environ, AWS_CLI_FILE_ENCODING="UTF-8"))
    if result.returncode != 0:
        raise web.ProviderError(f"Polly request failed (exit {result.returncode}): "
                                + result.stderr.decode(errors="replace").strip())
    return result.stdout


def synthesize(request, work_dir):
    text = request["text"]
    text_type = "ssml" if text.lstrip().startswith("<speak") else "text"
    language = request.get("language")
    source = work_dir / "source.pcm"
    boto3 = _boto3()
    if boto3:
        options = {"Engine": request["engine"], "VoiceId": request["voice"], "Text": text,
                   "TextType": text_type, "OutputFormat": "pcm", "SampleRate": "16000"}
        if language:
            options["LanguageCode"] = language
        try:
            reply = _client(boto3, request.get("region")).synthesize_speech(**options)
            source.write_bytes(reply["AudioStream"].read())
        except Exception as error:   # botocore raises many unrelated types
            raise web.ProviderError(f"Polly request failed: {error}") from None
    else:
        text_file = work_dir / "text.txt"
        text_file.write_bytes(text.encode("utf-8"))
        arguments = ["polly", "synthesize-speech", "--engine", request["engine"],
                     "--voice-id", request["voice"], "--output-format", "pcm",
                     "--sample-rate", "16000", "--text-type", text_type,
                     "--text", f"file://{text_file}"]
        if language:
            arguments += ["--language-code", language]
        # The output file must stay last, after any --region the CLI call adds
        region = request.get("region")
        if region:
            arguments += ["--region", region]
        _cli(arguments + [str(source)], "")
    return ["-f", "s16le", "-ar", "16000", "-ac", "1", "-i", str(source)]


def voices(engine="", region=""):
    boto3 = _boto3()
    found = []
    if boto3:
        options = {"Engine": engine} if engine else {}
        try:
            client = _client(boto3, region)
            while True:
                reply = client.describe_voices(**options)
                found += reply["Voices"]
                if not reply.get("NextToken"):
                    break
                options["NextToken"] = reply["NextToken"]
        except Exception as error:
            raise web.ProviderError(f"Polly request failed: {error}") from None
    else:
        arguments = ["polly", "describe-voices", "--output", "json"]
        if engine:
            arguments += ["--engine", engine]
        found = json.loads(_cli(arguments, region).decode("utf-8"))["Voices"]
    return [{"name": v["Name"], "language": v["LanguageCode"], "gender": v.get("Gender", ""),
             "id": v["Id"]} for v in found]
