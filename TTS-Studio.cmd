@echo off
rem TTS-Studio.cmd  v1.0.0  2026-12-25  Double-click launcher for TTS Studio.
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0TTS-Studio.ps1"
if errorlevel 1 pause
