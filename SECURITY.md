# Security

## Keys
- **Telnyx and ElevenLabs:** read from `TELNYX_API_KEY` or `ELEVENLABS_API_KEY`, else from `%APPDATA%\TTS-Studio\telnyx.key` or `elevenlabs.key`, which Windows DPAPI encrypts for the current user. Other programs running as that user can still decrypt them. On non-Windows PowerShell these files are not encrypted.
- **ElevenLabs scope:** create a key limited to text-to-speech and reading voices.
- **AWS:** handled by the AWS CLI. `aws configure` stores access keys unencrypted in `%USERPROFILE%\.aws\credentials`. Use a dedicated identity allowed only `polly:SynthesizeSpeech` and `polly:DescribeVoices`, or temporary credentials.
- No keys belong in this folder, in prompt files, in CSV files, or in Git.

## Data Flow
Prompt text goes to the chosen provider over HTTPS. Do not enter secrets. Output WAV, `.prompt.json`, CSV, and `batch-results.csv` files hold text or paths in the clear.
