# Security

## Keys
- **Telnyx and ElevenLabs:** read from `TELNYX_API_KEY` or `ELEVENLABS_API_KEY`, else from the operating system's store:
  - Windows: `%APPDATA%\TTS-Studio\telnyx.key` or `elevenlabs.key`, encrypted by DPAPI for the current user.
  - macOS: the login Keychain, service `TTS-Studio`.
  - Linux: the Secret Service, through `secret-tool`.
- There is no plain text fallback: with no store available, saving a key fails.
- Other programs running as the same user may be able to read a saved key.
- **ElevenLabs scope:** create a key limited to text-to-speech and reading voices.
- **AWS:** handled by boto3 or the AWS CLI. `aws configure` stores access keys unencrypted in `~/.aws/credentials`. Use a dedicated identity allowed only `polly:SynthesizeSpeech` and `polly:DescribeVoices`, or temporary credentials.
- The snap reads `~/.aws` only after you connect `aws-credentials`.
- No keys belong in this folder, in prompt files, in CSV files, or in Git.

## Data Flow
Prompt text goes to the chosen provider over HTTPS. Do not enter secrets. Redirects are refused so a key is never sent to a second address. Output WAV, `.prompt.json`, CSV, and `batch-results.csv` files hold text or paths in the clear. There is no telemetry.

## Reporting Problems
Open a private security advisory on this GitHub repository. Do not post keys or prompt text in a public issue.
