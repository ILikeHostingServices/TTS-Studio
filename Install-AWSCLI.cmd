@echo off
rem Install-AWSCLI.cmd  v1.0.1  2026-12-25  Installs the AWS CLI (needed only for Polly).
winget install --exact --id Amazon.AWSCLI --source winget
echo.
set "AWSEXE=%LOCALAPPDATA%\Programs\Amazon\AWSCLIV2\aws.exe"
if not exist "%AWSEXE%" set "AWSEXE=%ProgramFiles%\Amazon\AWSCLIV2\aws.exe"
if exist "%AWSEXE%" ("%AWSEXE%" --version) else (echo AWS CLI was not found. Review the winget output above.)
pause
