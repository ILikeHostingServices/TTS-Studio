<#
.SYNOPSIS
    TTS-Studio.ps1

.DESCRIPTION
    Turns text into PBX-ready WAV prompts using Telnyx, Amazon Polly, or
    ElevenLabs. Opens a window, or generates a whole CSV without one.

.PARAMETER NoGui
    Load the functions only (used for testing).

.PARAMETER BatchFile
    CSV with Name and Text columns. Generates every row, then exits. Exit code 0
    means every row was saved; 1 means something was not.

.PARAMETER Force
    With BatchFile, replace WAV files that already exist.

.EXAMPLE
    .\TTS-Studio.ps1 -BatchFile .\menu.csv -OutputFolder C:\Prompts -Provider Polly -Voice Joanna

.NOTES
    Version: v1.2.0
    Last Edit Date: 2026-12-25
    Requires: ffmpeg. Telnyx and ElevenLabs need a key (Set API Key button, or
    TELNYX_API_KEY / ELEVENLABS_API_KEY). Polly needs the AWS CLI.
#>
[CmdletBinding()]
param(
    [switch]$NoGui,
    [string]$BatchFile,
    [string]$OutputFolder,
    [string]$Provider = 'Telnyx',
    [string]$Voice,
    [string]$Engine,
    [string]$Region,
    [string]$Language,
    [ValidateSet(8000, 16000)][int]$SampleRate = 8000,
    [ValidateRange(0.5, 2.0)][double]$Speed = 1,
    [switch]$Normalize,
    [switch]$Force
)

. (Join-Path $PSScriptRoot 'src\Core.ps1')
if ($NoGui) { return }

if ($BatchFile) {
    if (-not $OutputFolder -or -not (Test-Path -LiteralPath $OutputFolder -PathType Container)) {
        Write-Error 'Give -OutputFolder a folder that exists.'
    }
    $items = @(Import-PromptBatch -Path $BatchFile -Defaults @{ Provider = $Provider; Voice = $Voice; Engine = $Engine
            Region = $Region; Language = $Language; SampleRate = $SampleRate; Speed = $Speed; Normalize = [bool]$Normalize })
    $results = @(Invoke-PromptBatch -Items $items -OutputFolder $OutputFolder -Overwrite ([bool]$Force))
    $results
    if (@($results | Where-Object { $_.Status -ne 'Saved' }).Count) { exit 1 }
    exit 0
}

. (Join-Path $PSScriptRoot 'src\Gui.ps1')
Show-TtsStudio
