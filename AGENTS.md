# Agent Brief

## Scope
Audit this folder only. Do not add keys, and do not call live provider APIs.

## Run the Tests
`python -m unittest discover -s tests` (needs `ffmpeg` and Tkinter; on Linux, run under `xvfb-run -a`).

`python -m ruff check .` with `ruff==0.15.20`.

## Verification Status (2026-12-25)
- [TESTED] On Linux with Python 3.12, the tests pass under a virtual display, and the window and voice picker were reviewed in screenshots.
- [TESTED] In GitHub Actions (v2.0.0): the tests pass on Windows, Linux, and macOS, and the Windows installer, `.deb`, `.rpm`, snaps, and Homebrew formula each install and run.
- [ASSUMED] Dialogs the window test replaces: folder and file pickers, key entry, and message boxes. Audio playback is not tested.
- [ASSUMED] The snap can save keys and read `~/.aws` once its interfaces are connected.
- [SOURCE] Telnyx: developers.telnyx.com/docs/voice/tts/rest-api and /api-reference/text-to-speech-commands/list-available-voices
- [SOURCE] ElevenLabs: elevenlabs.io/docs/api-reference/text-to-speech/convert and /voices/search
- [SOURCE] The AWS CLI reads `file://` text in the locale encoding unless `AWS_CLI_FILE_ENCODING` is set (aws-cli v2, `awscli/paramfile.py`).
- [ASSUMED] The Telnyx voice list `id` is usable as `voice`, and MP3 is returned for every voice used.
- [ASSUMED] ElevenLabs model IDs in `providers/elevenlabs.py` are available to the account.

## Please Check
- Live calls to each provider, including the voice lists
- Whether the output settings suit FreePBX 17

## Rules
US English, no em or en dashes, dates as YYYY-MM-DD, 24-hour time in files.
