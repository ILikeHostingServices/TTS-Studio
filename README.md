README.md v1.2.0 (Last Rev: 2026-12-25)

# TTS Studio

## Overview
A Windows app that turns text into PBX-ready mono WAV prompts with Telnyx, Amazon Polly, or ElevenLabs, one at a time or a whole phone menu from a CSV file. For a step-by-step guide, see `TTS-Studio-User-Guide.pdf`.

## Files
| File | Purpose |
|---|---|
| `TTS-Studio.cmd` | Double-click to open the app |
| `TTS-Studio.ps1` | Entry point. `-BatchFile` runs without a window, `-NoGui` loads functions only |
| `src\Core.ps1` | Keys, audio conversion, batches, background jobs |
| `src\Gui.ps1` | The window |
| `src\providers\` | One file each for Telnyx, Polly, and ElevenLabs |
| `examples\phone-menu.csv` | Sample batch file |
| `Install-FFmpeg.cmd` | Installs `ffmpeg` with `winget` (required) |
| `Install-AWSCLI.cmd` | Installs the AWS CLI with `winget` (Polly only) |
| `tools\New-Release.ps1` | Builds the download ZIP and its SHA-256 file |
| `tools\Sign-Scripts.ps1` | Signs the scripts with your code-signing certificate |
| `tests\` | Offline tests (`Test-TTSStudio.ps1`) and window test (`Test-Gui.ps1`, Windows only) |
| `.github\workflows\` | Tests on every push; a release on every `v*.*.*` tag |
| `docs\ARCHITECTURE.md` | How it works and why |
| `LICENSE`, `NOTICE` | Apache License 2.0 and copyright notice |
| `SECURITY.md` | Key handling and data flow |
| `AGENTS.md`, `CLAUDE.md` | Brief for code agents |

## Quick Start
1. If you downloaded a ZIP: right-click it, choose **Properties**, check **Unblock**, then extract it.
2. Double-click `Install-FFmpeg.cmd`, then sign out of Windows and back in.
3. For Polly, double-click `Install-AWSCLI.cmd`.
4. Double-click `TTS-Studio.cmd`.

## After Install Configuration

### Providers
| Provider | Credential | Voice |
|---|---|---|
| Telnyx | **Set API Key**, or `TELNYX_API_KEY` | For example `Telnyx.Ultra.Clara` |
| Polly | `aws configure`, identity allowed `polly:SynthesizeSpeech` and `polly:DescribeVoices` | For example `Matthew` |
| ElevenLabs | **Set API Key**, or `ELEVENLABS_API_KEY` | Voice ID; choose the model in **Engine or Model** |

An environment variable overrides a saved key. **Voices...** lists what the provider offers.

### Voice Controls
- **Speed:** 0.5 to 2.0, applied by `ffmpeg`, so it works the same for every provider.
- **Language:** optional code such as `en-US` (ElevenLabs uses two letters, such as `en`). Not every voice or model accepts it.
- **Even Out Volume:** brings prompts to the same loudness (-16 LUFS). Very short or silent clips are left as they are.
- **SSML:** text starting with `<speak` works with Polly, and with Telnyx `AWS.` or `Azure.` voices.

### Batch CSV
Columns `Name` and `Text` are required. Optional: `Provider`, `Voice`, `Engine`, `Region`, `Language`, `SampleRate`, `Speed`, `Normalize` (`yes` or `no`). Blank values use what is selected in the window. Save from Excel as **CSV UTF-8**. Every row is checked before anything is sent, and the results are written to `batch-results.csv` in the output folder.

Without a window (exit code 1 if any row was not saved):

```powershell
powershell.exe -ExecutionPolicy RemoteSigned -File .\TTS-Studio.ps1 -BatchFile .\examples\phone-menu.csv -OutputFolder C:\Prompts -Provider Polly -Voice Joanna -Engine neural -Normalize
```

Add `-Force` to replace existing files.

### Releases and Signing
- Push a tag that matches the app version, such as `v1.2.0`. GitHub Actions tests it, then publishes the ZIP and SHA-256 file.
- Signing needs a code-signing certificate, which this project does not include. Run `tools\Sign-Scripts.ps1 -Thumbprint <THUMBPRINT> -TimestampServer <URL>`, then `tools\New-Release.ps1 -Version v1.2.0` and upload the ZIP yourself. The tag workflow publishes the files exactly as committed.

## Troubleshooting
- Errors appear on screen and in `%APPDATA%\TTS-Studio\tts-studio.log`.
- The launcher window stays open if the app exits with an error.
- "running scripts is disabled" or "not digitally signed": review the script, then check `Get-ExecutionPolicy -List`. Downloaded or network-share copies may be blocked; `Unblock-File` or a local folder fixes that.
- `ffmpeg` not found after installing: sign out and back in.
- "... request failed": the rest of the message is the provider's own reason.
- The AWS CLI may install per user (`%LOCALAPPDATA%\Programs\Amazon\AWSCLIV2`) or per machine (`%ProgramFiles%\Amazon\AWSCLIV2`). The app checks `PATH`, then both.
- `aws` not recognized in a terminal: open a new terminal window.
- Tests: `powershell.exe -ExecutionPolicy RemoteSigned -File .\tests\Test-TTSStudio.ps1`

## Test Status
See `AGENTS.md`. Live provider calls are untested.

## License
Copyright 2026 ILHS Software, LLC. Licensed under the Apache License 2.0. See `LICENSE` and `NOTICE`.
