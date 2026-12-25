#!/usr/bin/env python3
#
# ttsstudio.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# The command line: generate a CSV of prompts, list voices, or save a key.
# Exit code 0 means everything asked for was done, 1 means something was not.

import argparse
import getpass
import sys
from pathlib import Path

import core
import keystore
import providers
import version


def parser():
    p = argparse.ArgumentParser(
        prog="tts-studio", description=f"{version.APP_NAME}: phone system prompts from text.")
    p.add_argument("--version", action="version", version=f"{version.APP_NAME} v{version.RELEASE}")
    action = p.add_mutually_exclusive_group(required=True)
    action.add_argument("--batch", metavar="CSV", help="Generate every row of a CSV file")
    action.add_argument("--voices", action="store_true", help="List the provider's voices")
    action.add_argument("--set-key", choices=keystore.SERVICES, help="Save an API key")
    p.add_argument("--output", metavar="FOLDER", help="Where the WAV files go (with --batch)")
    p.add_argument("--provider", choices=list(providers.ALL), default="Telnyx")
    p.add_argument("--voice", default="")
    p.add_argument("--engine", default="", help="Polly engine or ElevenLabs model")
    p.add_argument("--region", default="", help="AWS region (Polly)")
    p.add_argument("--language", default="")
    p.add_argument("--rate", type=int, choices=core.SAMPLE_RATES, default=8000)
    p.add_argument("--speed", type=float, default=1.0, help="0.5 to 2")
    p.add_argument("--normalize", action="store_true", help="Even out volume")
    p.add_argument("--force", action="store_true", help="Replace WAV files that already exist")
    return p


def main(argv=None):
    args = parser().parse_args(argv)
    try:
        if args.set_key:
            keystore.save(args.set_key, getpass.getpass(f"{args.set_key} API key: "))
            print("Key saved.")
            return 0
        module = providers.ALL[args.provider]
        engine = args.engine or (module.ENGINES[0] if module.ENGINES else "")
        if args.voices:
            for v in module.voices(engine if args.provider == "Polly" else "", args.region):
                print(f"{v['id']}\t{v['name']}\t{v['language']}\t{v['gender']}")
            return 0
        if not args.output or not Path(args.output).is_dir():
            raise core.PromptError("Give --output a folder that exists.")
        items = core.import_batch(args.batch, {
            "provider": args.provider, "voice": args.voice, "engine": engine,
            "region": args.region, "language": args.language, "sample_rate": args.rate,
            "speed": args.speed, "normalize": args.normalize})
        results = core.run_batch(items, args.output, overwrite=args.force)
        for r in results:
            print(f"{r['status']}\t{r['name']}\t{r['message']}")
        core.write_results(results, args.output)
        return 0 if all(r["status"] == "Saved" for r in results) else 1
    except Exception as error:
        core.log(str(error))
        print(f"Error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
