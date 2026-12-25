CODE_SIGNING_POLICY.md v1.0.0 (Last Rev: 2026-12-25)

# Code Signing Policy

The downloads on this project's [GitHub releases](https://github.com/ILikeHostingServices/TTS-Studio/releases) are **not code signed**. Windows SmartScreen may show **Windows protected your PC** the first time the installer runs.

## How to Check a Download
Each release has a `SHA256SUMS.txt` file listing the checksum of every file. In PowerShell, in the folder you downloaded to:

```powershell
(Get-FileHash .\TTS-Studio-vX.Y.Z-windows-x64-setup.exe).Hash
```

If it matches the line in `SHA256SUMS.txt` (ignoring case), choose **More info > Run anyway**. If not, delete the file and download it again from the Releases page only.

## How the Downloads Are Built
They are built and tested only by this repository's GitHub Actions workflows, from the source at a release tag. Nothing is built on a personal PC. FFmpeg and the AWS CLI are separate programs from their own publishers and are not included (the snap includes Ubuntu's FFmpeg).

## Privacy
The program goes online only to send your text to the provider you choose and to list its voices. Installing may download FFmpeg if you leave that box checked.
