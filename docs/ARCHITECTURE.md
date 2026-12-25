# Architecture

## Flow
Text -> provider (Telnyx REST returns MP3; AWS CLI returns 16000 Hz PCM) -> `ffmpeg` -> mono 16-bit WAV at 8000 or 16000 Hz, plus `<name>.prompt.json`.

## Decisions
| Decision | Reason |
|---|---|
| PowerShell and WinForms | Built into Windows, nothing to install |
| AWS CLI instead of an SDK | Canonical tool that already handles credentials |
| `ffmpeg` for conversion | One output format for the PBX from both providers |
| Build in a temp folder, then move | A failed run never damages an existing WAV |
| `RemoteSigned` in the launcher | Runs local scripts without bypassing download protection |

## Known Limits
- The window freezes while a request runs (60-second Telnyx timeout).
- No Telnyx voice list, speed, or emotion controls. Paste the voice ID.
