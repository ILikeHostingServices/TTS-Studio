README.md v1.1.2 (Last Rev: 2026-12-25)

# TTS Studio

## Overview
A Windows window app that turns text into PBX-ready mono WAV prompts with Telnyx or Amazon Polly. For a step-by-step guide, see `TTS-Studio-User-Guide.pdf`.

## Files
| File | Purpose |
|---|---|
| `TTS-Studio.cmd` | Double-click to open the app |
| `TTS-Studio.ps1` | The app. `-NoGui` loads the functions only |
| `Install-AWSCLI.cmd` | Installs the AWS CLI with `winget` (Polly only) |
| `tests\Test-TTSStudio.ps1` | Offline tests, no keys or network |
| `docs\ARCHITECTURE.md` | How it works and why |
| `.github\workflows\tests.yml` | Runs the tests on Windows for every push |
| `LICENSE`, `NOTICE` | Apache License 2.0 and copyright notice |
| `SECURITY.md` | Key handling and data flow |
| `AGENTS.md`, `CLAUDE.md` | Brief for code agents |

## Quick Start
1. Make sure `ffmpeg` is on `PATH`.
2. For Polly, double-click `Install-AWSCLI.cmd`.
3. Double-click `TTS-Studio.cmd`.

## After Install Configuration
- Telnyx: click **Set Telnyx Key**, then paste the voice ID (**Copy voice ID** in the TTS Playground) into **Voice**. A `TELNYX_API_KEY` environment variable overrides the saved key.
- Polly: run `aws configure` with an identity allowed only `polly:SynthesizeSpeech`.
- Text starting with `<speak` is sent to Polly as SSML.

## Troubleshooting
- Errors appear on screen and in `%APPDATA%\TTS-Studio\tts-studio.log`.
- The launcher window stays open if the app exits with an error.
- "running scripts is disabled" or "not digitally signed": review the script, then check `Get-ExecutionPolicy -List`. Downloaded or network-share copies may be blocked; `Unblock-File` or a local folder fixes that.
- `ffmpeg` not found after installing: sign out and back in.
- The AWS CLI may install per user (`%LOCALAPPDATA%\Programs\Amazon\AWSCLIV2`) or per machine (`%ProgramFiles%\Amazon\AWSCLIV2`). The app checks `PATH`, then both.
- "Telnyx request failed": the rest of the message is Telnyx's own reason.
- `aws` not recognized in a terminal: open a new terminal window.
- Tests: `powershell.exe -ExecutionPolicy RemoteSigned -File .\tests\Test-TTSStudio.ps1`

## Test Status
See `AGENTS.md`. Live Telnyx and Polly calls are untested (no keys yet).

## License
Copyright 2026 ILHS Software, LLC. Licensed under the Apache License 2.0. See `LICENSE` and `NOTICE`.
