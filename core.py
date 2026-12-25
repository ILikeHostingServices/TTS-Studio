#!/usr/bin/env python3
#
# core.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Prompts and CSV batches, with no window code. The window and the command
# line both use these functions.

import csv
import datetime
import io
import json
import os
import re
import shutil
import tempfile
from pathlib import Path

import apppaths
import audio
import providers

SAMPLE_RATES = (8000, 16000)
RESERVED = re.compile(r"^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$", re.IGNORECASE)


class PromptError(Exception):
    pass


def log(message):
    """One line in the log file. Never raises: logging must not hide the real error."""
    try:
        folder = apppaths.data_dir()
        folder.mkdir(parents=True, exist_ok=True)
        with open(folder / "tts-studio.log", "a", encoding="utf-8") as handle:
            handle.write(f"{datetime.datetime.now():%Y-%m-%d %H:%M} {message}\n")
    except OSError:
        pass


def prompt_name(name):
    """A file name that works on every OS, so prompts can be moved between them."""
    clean = re.sub(r"\.wav$", "", str(name).strip(), flags=re.IGNORECASE).strip()
    if (not clean or clean.endswith(".") or RESERVED.match(clean)
            or any(c in '<>:"/\\|?*' or ord(c) < 32 for c in clean)):
        raise PromptError("Enter a valid file name.")
    return clean


def new_prompt(request, output_folder):
    """Creates <name>.wav and <name>.prompt.json. Returns the WAV path."""
    provider = providers.ALL.get(request.get("provider"))
    if not provider:
        raise PromptError(f"Unknown provider '{request.get('provider')}'.")
    name = prompt_name(request.get("name", ""))
    text = request.get("text", "")
    speed = float(request.get("speed") or 1)
    sample_rate = int(request.get("sample_rate") or 8000)
    if not text.strip():
        raise PromptError("Enter some text.")
    if not request.get("voice"):
        raise PromptError("Enter a voice.")
    if not 0.5 <= speed <= 2:
        raise PromptError("Speed must be from 0.5 to 2.")
    if sample_rate not in SAMPLE_RATES:
        raise PromptError("Rate must be 8000 or 16000.")
    if not str(output_folder) or not Path(output_folder).is_dir():
        raise PromptError("Choose an output folder that exists.")
    audio.ffmpeg()   # fail before paying for audio that cannot be converted

    folder = Path(output_folder)
    wav = folder / f"{name}.wav"
    with tempfile.TemporaryDirectory(prefix="tts-") as work:
        work = Path(work)
        input_args = provider.synthesize(dict(request, name=name), work)
        audio.convert(input_args, work / "out.wav", sample_rate, speed,
                      bool(request.get("normalize")))
        # Only replace an existing file after everything has succeeded
        part = folder / f".{name}.wav.part"
        try:
            shutil.copyfile(work / "out.wav", part)
            os.replace(part, wav)
        finally:
            part.unlink(missing_ok=True)
    # Same keys as version 1.x, so its prompt files load here and the reverse
    saved = {"Name": name, "Provider": provider.NAME, "Voice": request["voice"],
             "Engine": request.get("engine", ""), "Region": request.get("region", ""),
             "SampleRate": sample_rate, "Speed": speed, "Language": request.get("language", ""),
             "Normalize": bool(request.get("normalize")), "Text": text}
    (folder / f"{name}.prompt.json").write_text(
        json.dumps(saved, indent=2, ensure_ascii=False), encoding="utf-8")
    return wav


def load_prompt(path):
    """A saved .prompt.json as a request dictionary."""
    try:
        saved = json.loads(Path(path).read_text(encoding="utf-8-sig"))
        if saved["Provider"] not in providers.ALL:
            raise PromptError(f"Unknown provider '{saved['Provider']}'.")
        return {"provider": saved["Provider"], "name": saved["Name"], "text": saved["Text"],
                "voice": saved.get("Voice") or "", "engine": saved.get("Engine") or "",
                "region": saved.get("Region") or "", "language": saved.get("Language") or "",
                "sample_rate": int(saved.get("SampleRate") or 8000),
                "speed": float(saved.get("Speed") or 1),
                "normalize": bool(saved.get("Normalize"))}
    except (ValueError, KeyError, TypeError) as error:
        raise PromptError(f"Not a prompt file: {error}") from None


def _row_request(row, defaults):
    value = {key: (row.get(key) or "").strip() for key in
             ("Name", "Provider", "Voice", "Engine", "Region", "Language", "SampleRate",
              "Speed", "Normalize")}
    wanted = value["Provider"] or defaults.get("provider", "")
    provider = next((n for n in providers.ALL if n.lower() == wanted.lower()), None)
    if not provider:
        raise PromptError(f"unknown provider '{wanted}'")
    module = providers.ALL[provider]
    # Voice, engine, and language defaults only make sense for the same provider
    same = provider == defaults.get("provider")
    item = {
        "provider": provider,
        "voice": (same and defaults.get("voice")) or module.DEFAULT_VOICE,
        "engine": (same and defaults.get("engine")) or (module.ENGINES[0] if module.ENGINES else ""),
        "language": (same and defaults.get("language")) or "",
        "region": defaults.get("region") or "",
        "sample_rate": defaults.get("sample_rate") or 8000,
        "speed": defaults.get("speed") or 1.0,
        "normalize": bool(defaults.get("normalize")),
    }
    for key, column in (("voice", "Voice"), ("engine", "Engine"), ("region", "Region"),
                        ("language", "Language")):
        if value[column]:
            item[key] = value[column]
    try:
        if value["SampleRate"]:
            item["sample_rate"] = int(value["SampleRate"])
        if value["Speed"]:
            item["speed"] = float(value["Speed"])
    except ValueError:
        raise PromptError("SampleRate and Speed must be numbers") from None
    if value["Normalize"]:
        if value["Normalize"].lower() not in ("yes", "no", "true", "false", "1", "0"):
            raise PromptError("Normalize must be yes or no")
        item["normalize"] = value["Normalize"].lower() in ("yes", "true", "1")
    item["name"] = prompt_name(value["Name"])
    item["text"] = row.get("Text") or ""
    if not item["text"].strip():
        raise PromptError("no text")
    if not item["voice"]:
        raise PromptError("no voice")
    if item["sample_rate"] not in SAMPLE_RATES:
        raise PromptError("SampleRate must be 8000 or 16000")
    if not 0.5 <= item["speed"] <= 2:
        raise PromptError("Speed must be from 0.5 to 2")
    return item


def import_batch(path, defaults):
    """Reads a CSV into requests. Checks every row before anything is billed."""
    try:
        content = Path(path).read_bytes().decode("utf-8-sig")
    except UnicodeDecodeError:
        raise PromptError('The CSV is not UTF-8. In Excel, save it as "CSV UTF-8".') from None
    reader = csv.DictReader(io.StringIO(content, newline=""))
    for required in ("Name", "Text"):
        if required not in (reader.fieldnames or []):
            raise PromptError(f"The CSV needs a '{required}' column.")
    items, errors, seen = [], [], set()
    for row in reader:
        try:
            item = _row_request(row, defaults)
            if item["name"].lower() in seen:
                raise PromptError(f"name '{item['name']}' is used twice")
            seen.add(item["name"].lower())
            items.append(item)
        except PromptError as error:
            errors.append(f"Line {reader.line_num}: {error}")
    if errors:
        raise PromptError("Nothing was generated. Fix the CSV:\n" + "\n".join(errors))
    if not items:
        raise PromptError("The CSV has no rows.")
    return items


def existing(items, output_folder):
    return [i["name"] for i in items if (Path(output_folder) / f"{i['name']}.wav").exists()]


def run_batch(items, output_folder, overwrite=False, cancel=None, progress=None):
    """One result per item: name, status (Saved, Skipped, Failed, Cancelled), message."""
    results = []
    for index, item in enumerate(items, 1):
        status, message = "Saved", ""
        if cancel is not None and cancel.is_set():
            status = "Cancelled"
        else:
            if progress:
                progress(f"Generating {index} of {len(items)}: {item['name']}")
            try:
                if not overwrite and (Path(output_folder) / f"{item['name']}.wav").exists():
                    status, message = "Skipped", "File already exists"
                else:
                    message = str(new_prompt(item, output_folder))
            except Exception as error:   # one bad row must not stop the rest
                status, message = "Failed", str(error)
        if status != "Saved":
            log(f"{item['name']}: {status} {message}".strip())
        results.append({"name": item["name"], "status": status, "message": message})
    return results


def _cell(value):
    # A spreadsheet runs cells that start like a formula; make them plain text
    return "'" + value if value[:1] in ("=", "+", "-", "@") else value


def write_results(results, output_folder):
    path = Path(output_folder) / "batch-results.csv"
    with open(path, "w", newline="", encoding="utf-8-sig") as handle:
        writer = csv.writer(handle)
        writer.writerow(["Name", "Status", "Message"])
        for r in results:
            writer.writerow([_cell(r["name"]), r["status"], _cell(r["message"])])
    return path
