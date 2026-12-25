README.md v2.0.0 (Last Rev: 2026-12-25)

# TTS Studio

## Overview
An app for Windows, Linux, and macOS that turns text into PBX-ready mono WAV prompts with Telnyx, Amazon Polly, or ElevenLabs, one at a time or a whole phone menu from a CSV file. It has a window (`tts-studio-gui`) and a command line (`tts-studio`). For a step-by-step guide, see `TTS-Studio-User-Guide.pdf`.

Version 2.0.0 is a Python rewrite of the Windows-only PowerShell app. On Windows it reads the version 1.x settings, saved keys, and prompt files.

## Files
| File | Purpose |
|---|---|
| `gui.py`, `ttsstudio_gui.pyw` | The window and its launcher |
| `ttsstudio.py` | The command line |
| `core.py`, `audio.py` | Prompts, CSV batches, `ffmpeg` conversion, and playback |
| `keystore.py`, `apppaths.py` | API keys and per-OS folders |
| `providers/` | One file each for Telnyx, Polly, and ElevenLabs |
| `theme.py`, `assets/` | Light and dark themes, and the icon |
| `packaging/`, `snap/` | Windows installer, `.deb`, `.rpm`, snap, and Homebrew formula |
| `tests/` | Offline tests, including the real window |
| `.github/workflows/` | Tests and package builds on three OSes; releases on `v*.*.*` tags |
| `examples/phone-menu.csv` | Sample batch file |
| `docs/ARCHITECTURE.md` | How it works and why |
| `SECURITY.md`, `CODE_SIGNING_POLICY.md` | Key handling, data flow, and unsigned downloads |
| `LICENSE`, `NOTICE` | Apache License 2.0 and notices |
| `AGENTS.md`, `CLAUDE.md` | Brief for code agents |

## Quick Start
Download from the [latest release](https://github.com/ILikeHostingServices/TTS-Studio/releases/latest). All are built and tested by GitHub Actions:

| OS | Download |
|---|---|
| Windows | `TTS-Studio-vX.Y.Z-windows-x64-setup.exe` (boto3 included; offers to install FFmpeg) |
| Debian, Ubuntu | `sudo apt install ./tts-studio_X.Y.Z-1_all.deb` |
| Fedora | `sudo dnf install ./tts-studio-X.Y.Z-1.noarch.rpm` |
| Snap | `sudo snap install --dangerous ./tts-studio_X.Y.Z_amd64.snap` |

Homebrew installs from a formula in the ILHS tap, which is not published yet.

To run from source instead (Python 3.9 or later with Tkinter, plus `ffmpeg`):

| OS | Prerequisites |
|---|---|
| Windows | Python from python.org, then `winget install --exact --id Gyan.FFmpeg` |
| Debian, Ubuntu | `sudo apt install python3-tk ffmpeg libsecret-tools` |
| Fedora | `sudo dnf install python3-tkinter ffmpeg-free libsecret` |
| macOS | `brew install python@3.13 python-tk@3.13 ffmpeg` |

```bash
python ttsstudio_gui.pyw
```

Use `python3` where `python` is not found. For Polly, install the AWS CLI, or `pip install -r requirements.txt`.

## After Install Configuration

### Providers
| Provider | Credential | Voice |
|---|---|---|
| Telnyx | **Set API Key**, or `TELNYX_API_KEY` | For example `Telnyx.Ultra.Clara` |
| Polly | `aws configure`, identity allowed `polly:SynthesizeSpeech` and `polly:DescribeVoices` | For example `Matthew` |
| ElevenLabs | **Set API Key**, or `ELEVENLABS_API_KEY` | Voice ID; choose the model in **Engine or Model** |

An environment variable overrides a saved key. **Voices...** lists what the provider offers. On the command line, `tts-studio --set-key telnyx` asks for the key without showing it.

For the snap, allow saved keys and Polly once:

```bash
sudo snap connect tts-studio:password-manager-service
```

```bash
sudo snap connect tts-studio:aws-credentials
```

### Voice Controls
- **Speed:** 0.5 to 2.0, applied by `ffmpeg`, so it works the same for every provider.
- **Language:** optional code such as `en-US` (ElevenLabs uses two letters, such as `en`). Not every voice or model accepts it.
- **Even Out Volume:** brings prompts to the same loudness (-16 LUFS). Very short or silent clips are left as they are.
- **SSML:** text starting with `<speak` works with Polly, and with Telnyx `AWS.` or `Azure.` voices.
- **View menu:** System, Light, or Dark theme.

### Batch CSV
Columns `Name` and `Text` are required. Optional: `Provider`, `Voice`, `Engine`, `Region`, `Language`, `SampleRate`, `Speed`, `Normalize` (`yes` or `no`). Blank values use what is selected. Save from Excel as **CSV UTF-8**. Every row is checked before anything is sent, and the results are written to `batch-results.csv` in the output folder.

Without a window (exit code 1 if any row was not saved; the output folder must exist):

```bash
tts-studio --batch examples/phone-menu.csv --output prompts --provider Polly --voice Joanna --engine neural --normalize
```

Add `--force` to replace existing files. From source, use `python ttsstudio.py` in place of `tts-studio`.

### Where Files Go
| OS | Settings and Log | Saved Keys |
|---|---|---|
| Windows | `%APPDATA%\TTS-Studio` | Same folder, encrypted by DPAPI |
| Linux | `~/.config/tts-studio` | Secret Service (GNOME Keyring, KWallet) |
| macOS | `~/Library/Application Support/TTS-Studio` | Login Keychain |

Recordings default to `TTS Studio` in your Documents folder. `TTS_STUDIO_DATA_DIR` overrides the settings folder.

### Releases
Set `RELEASE` in `version.py`, add the matching tag (such as `v2.0.0`) to `.github/releases/manifest.txt`, and merge to `main`. The release workflow tests, builds every package, creates the tag, and publishes them with `SHA256SUMS.txt`. Pushing the tag yourself also works. Downloads are unsigned; see `CODE_SIGNING_POLICY.md`.

## Troubleshooting
- Errors appear on screen and in `tts-studio.log` (**File > Open Log Folder**).
- "ffmpeg was not found": install it, then restart the app. A copy in `tools/` beside the app also works.
- "secret-tool was not found": install `libsecret-tools`, or set the API key environment variable.
- "Polly needs the AWS CLI or the boto3 package": install either one.
- "... request failed": the rest of the message is the provider's own reason.
- No sound on **Play** (Linux): install `pulseaudio-utils` or `alsa-utils`.

## Test Status
See `AGENTS.md`. Live provider calls are untested.

## License
Copyright 2026 ILHS Software, LLC. Licensed under the Apache License 2.0. See `LICENSE` and `NOTICE`.
