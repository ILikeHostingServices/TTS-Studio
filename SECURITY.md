# Security

## Keys
- **Telnyx:** read from `TELNYX_API_KEY`, else from `%APPDATA%\TTS-Studio\telnyx.key`, which Windows DPAPI encrypts for the current user. Other programs running as that user can still decrypt it. On non-Windows PowerShell this file is not encrypted.
- **AWS:** handled by the AWS CLI. `aws configure` stores access keys unencrypted in `%USERPROFILE%\.aws\credentials`. Use a dedicated identity allowed only `polly:SynthesizeSpeech`, or temporary credentials.
- No keys belong in this folder, in prompt files, or in Git.

## Data Flow
Prompt text goes to the chosen provider over HTTPS. Do not enter secrets. Output WAV and `.prompt.json` files hold the text in the clear.
