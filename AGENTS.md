# Agent Brief

## Scope
Audit this folder only. Do not add keys, and do not call live provider APIs.

## Run the Tests
`powershell.exe -ExecutionPolicy RemoteSigned -File .\tests\Test-TTSStudio.ps1`

## Verification Status (2026-12-25)
- [TESTED] The offline tests pass on Linux with PowerShell 7.4.6 and stand-in providers (v1.1.2).
- [TESTED] `Install-AWSCLI.cmd` (v1.0.0) installed AWS CLI 2.44.8 on the target PC, per user.
- [TESTED] Double-clicking `TTS-Studio.cmd` (v1.1.1) on the target PC opens the window. Buttons and audio output were not exercised there.
- [SOURCE] The AWS CLI reads `file://` text in the locale encoding unless `AWS_CLI_FILE_ENCODING` is set (aws-cli v2, `awscli/paramfile.py`). The app sets it to UTF-8.
- [ASSUMED] `Get-AwsCli` fallback paths and the v1.0.1 installer version check are not yet run on Windows.
- [SOURCE] Telnyx endpoint: developers.telnyx.com/docs/voice/tts/rest-api
- [ASSUMED] The Telnyx body `{text, voice}` returns MP3 bytes for every voice used.
- [TESTED] The offline tests, DPAPI key storage included, pass on Windows PowerShell 5.1 and PowerShell 7 in GitHub Actions (v1.1.2).
- [ASSUMED] WinForms event handling on Windows PowerShell 5.1. The tests do not open the window.

## Please Check
- Windows PowerShell 5.1 compatibility and WinForms event handling
- Secret handling, error paths, and `file://` text passing to the AWS CLI
- Whether the output settings suit FreePBX 17

## Rules
US English, no em or en dashes, dates as YYYY-MM-DD, 24-hour time in files.
