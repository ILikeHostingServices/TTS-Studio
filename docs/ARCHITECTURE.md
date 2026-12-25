# Architecture

## Flow
Text -> provider (Telnyx and ElevenLabs return MP3; the AWS CLI returns 16000 Hz PCM) -> `ffmpeg` (speed, loudness, resample) -> mono 16-bit WAV at 8000 or 16000 Hz, plus `<name>.prompt.json`.

## Layout
`TTS-Studio.ps1` loads `src\Core.ps1`, which loads `src\providers\*.ps1`. `src\Gui.ps1` loads only when a window is needed. A single prompt is a batch of one, so there is one generation path.

## Adding a Provider
Write `src\providers\<Name>.ps1` with an audio function (returns `ffmpeg` input arguments) and a voice list function (returns `Name`, `Language`, `Gender`, `Id`). Dot-source it in `Core.ps1` and add a row to `$script:Providers`. A provider with a new API key also needs its name added to the `ValidateSet` of the key functions.

## Decisions
| Decision | Reason |
|---|---|
| PowerShell and WinForms | Built into Windows, nothing to install |
| AWS CLI instead of an SDK | Canonical tool that already handles credentials |
| `ffmpeg` for conversion | One output format for the PBX from every provider |
| Speed through `ffmpeg` `atempo`, not provider settings | Provider fields differ by model; one control behaves the same everywhere |
| Two-pass `loudnorm` at -16 LUFS | Consistent volume between prompts and providers |
| Background job in a separate runspace, polled by a timer | The window stays responsive without cross-thread calls |
| Validate the whole CSV before sending | A typo does not cost money for half a menu |
| Build in a temp folder, then move | A failed run never damages an existing WAV |
| `RemoteSigned` in the launcher | Runs local scripts without bypassing download protection |

## Known Limits
- Cancel stops before the next prompt; the request in progress finishes first.
- Loading a voice list cannot be cancelled (60-second web timeout).
- No pitch or emotion controls.
