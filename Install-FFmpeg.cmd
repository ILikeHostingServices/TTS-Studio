@echo off
rem Install-FFmpeg.cmd  v1.0.0  2026-12-25  Installs ffmpeg (required for every provider).
winget install --exact --id Gyan.FFmpeg --source winget
echo.
echo Sign out of Windows and back in so TTS Studio can find ffmpeg.
pause
