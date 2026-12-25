# Architecture

## Flow
Text -> provider (Telnyx and ElevenLabs return MP3; Polly returns 16000 Hz PCM) -> `ffmpeg` (speed, loudness, resample) -> mono 16-bit WAV at 8000 or 16000 Hz, plus `<name>.prompt.json`.

## Layout
`core.py` holds all prompt and batch logic with no window code. `gui.py` and `ttsstudio.py` both call it. `apppaths.py` and `keystore.py` hold what differs by operating system. `theme.py` comes from ScreenCap Docs.

## Adding a Provider
Write `providers/<name>.py` with `NAME`, `KEY_SERVICE`, `ENGINES`, `USES_REGION`, `DEFAULT_VOICE`, `synthesize(request, work_dir)` (returns `ffmpeg` input arguments), and `voices(engine, region)`. Add it to `ALL` in `providers/__init__.py`. A new API key also goes in `keystore.SERVICES`.

## Decisions
| Date | Decision | Reason |
|---|---|---|
| 2026-12-25 | Python and Tkinter, replacing PowerShell and WinForms | ILHS tools run on Windows, Linux, and macOS unless there is a strong reason not to; same design as ScreenCap Docs |
| 2026-12-25 | Standard library only; boto3 optional | Little to install or audit |
| 2026-12-25 | Operating system key stores, no plain text fallback | Fail closed |
| 2026-12-25 | Keep the 1.x settings, key, prompt, and CSV formats | Windows users lose nothing on upgrade |
| 2026-12-25 | boto3 if present, else the AWS CLI | The Windows app needs no second install; existing CLI setups keep working |
| 2026-12-25 | Unsigned downloads with SHA-256 checksums | No code-signing certificate yet |
| 2026-12-25 | `ffmpeg` for conversion, speed, and loudness | One behavior for every provider |

Still in force from 1.x: the whole CSV is validated before anything is billed, audio is built in a temp folder before replacing a WAV, and loudness is two-pass `loudnorm` at -16 LUFS.

## Known Limits
- Cancel stops before the next prompt; the request in progress finishes first.
- Loading a voice list cannot be cancelled (60-second timeout).
- No pitch or emotion controls.
- On Linux and macOS, file names may differ only by case on some disks but not others.
