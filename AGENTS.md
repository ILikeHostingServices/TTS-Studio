# Agent Brief

## Scope
Audit this folder only. Do not add keys, and do not call live provider APIs.

## Run the Tests
`powershell.exe -ExecutionPolicy RemoteSigned -File .\tests\Test-TTSStudio.ps1`

On Windows, also `.\tests\Test-Gui.ps1`, which opens the window.

## Verification Status (2026-12-25)
- [TESTED] The offline tests and the window test pass on Windows PowerShell 5.1 and PowerShell 7 in GitHub Actions (v1.2.0), with stand-in providers.
- [TESTED] `Install-AWSCLI.cmd` (v1.0.0) installed AWS CLI 2.44.8 on the target PC, per user.
- [ASSUMED] Window layout. Screenshots are saved by the workflow but were not reviewed.
- [ASSUMED] Dialogs the window test skips: folder and file pickers, key entry, and audio playback.
- [ASSUMED] `Install-FFmpeg.cmd`, `Sign-Scripts.ps1`, the release workflow, and `Get-AwsCli` fallback paths are not yet run.
- [SOURCE] Telnyx: developers.telnyx.com/docs/voice/tts/rest-api and /api-reference/text-to-speech-commands/list-available-voices
- [SOURCE] ElevenLabs: elevenlabs.io/docs/api-reference/text-to-speech/convert and /voices/search
- [SOURCE] The AWS CLI reads `file://` text in the locale encoding unless `AWS_CLI_FILE_ENCODING` is set (aws-cli v2, `awscli/paramfile.py`).
- [ASSUMED] The Telnyx voice list `id` is usable as `voice`, and MP3 is returned for every voice used.
- [ASSUMED] ElevenLabs model IDs listed in `Core.ps1` are available to the account.

## Please Check
- Live calls to each provider, including the voice lists
- Whether the output settings suit FreePBX 17

## Rules
US English, no em or en dashes, dates as YYYY-MM-DD, 24-hour time in files.
