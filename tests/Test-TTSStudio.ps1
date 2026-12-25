<#
.SYNOPSIS
    Test-TTSStudio.ps1

.DESCRIPTION
    Offline tests for TTS-Studio.ps1. Stands in for Telnyx and the AWS CLI, so no
    keys or network are used. Requires ffmpeg. Exits 1 on any failure.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\TTS-Studio.ps1') -NoGui

$out = Join-Path ([IO.Path]::GetTempPath()) ('tts-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $out | Out-Null
$savedKey = $env:TELNYX_API_KEY
$savedAppData = $env:APPDATA
$env:APPDATA = $out
$script:failed = 0
$script:awsFails = $false

function Invoke-WebRequest {
    param($Uri, $Method, [switch]$UseBasicParsing, $TimeoutSec, $Headers, $ContentType, $Body, $OutFile)
    & ffmpeg -nostdin -loglevel error -y -f lavfi -i 'sine=duration=1' -f mp3 $OutFile
}
function aws {
    if ($script:awsFails) { $global:LASTEXITCODE = 255; return 'denied' }
    [IO.File]::WriteAllBytes($args[-1], (New-Object byte[] 32000))
    $global:LASTEXITCODE = 0
}
function Assert-That([string]$Name, [bool]$Condition) {
    if ($Condition) { Write-Host "PASS  $Name" }
    else { Write-Host "FAIL  $Name"; $script:failed++ }
}
function Get-Rate([string]$Path) { [BitConverter]::ToInt32([IO.File]::ReadAllBytes($Path), 24) }
function Get-Failure([scriptblock]$Block) { try { $null = & $Block; '' } catch { "$_" } }

try {
    $env:TELNYX_API_KEY = 'fake'
    $t = New-Prompt -Provider Telnyx -Name t -Text 'hi "there"' -Voice v -OutputFolder $out
    Assert-That 'Telnyx WAV is 8000 Hz' ((Get-Rate $t) -eq 8000)
    $p = New-Prompt -Provider Polly -Name p -Text '<speak>hi</speak>' -Voice Matthew -Engine neural -OutputFolder $out -SampleRate 16000
    Assert-That 'Polly WAV is 16000 Hz' ((Get-Rate $p) -eq 16000)
    Assert-That 'Prompt file written' (Test-Path (Join-Path $out 'p.prompt.json'))

    $script:awsFails = $true
    $before = (Get-Item $p).Length
    $err = Get-Failure { New-Prompt -Provider Polly -Name p -Text hi -Voice M -Engine neural -OutputFolder $out }
    Assert-That 'Provider error is reported' ($err -match 'exit 255')
    Assert-That 'Old WAV kept after failure' ((Get-Item $p).Length -eq $before)

    $env:TELNYX_API_KEY = ''
    $err = Get-Failure { New-Prompt -Provider Telnyx -Name x -Text hi -Voice v -OutputFolder $out }
    Assert-That 'Missing key fails closed' ($err -match 'No Telnyx key')

    Save-TelnyxKey -Key (ConvertTo-SecureString 'stored-test-value' -AsPlainText -Force)
    Assert-That 'Saved key reads back' ((Get-TelnyxKey) -eq 'stored-test-value')
    Assert-That 'Key file is not plaintext' ((Get-Content (Get-KeyFile) -Raw) -notmatch 'stored-test-value')

    $err = Get-Failure { New-Prompt -Provider Polly -Name 'a/b' -Text hi -Voice M -Engine neural -OutputFolder $out }
    Assert-That 'Bad file name rejected' ($err -match 'valid file name')
}
finally {
    $env:TELNYX_API_KEY = $savedKey
    $env:APPDATA = $savedAppData
    Remove-Item -LiteralPath $out -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Host "$($script:failed) test(s) failed"; exit 1 }
Write-Host 'All tests passed'
