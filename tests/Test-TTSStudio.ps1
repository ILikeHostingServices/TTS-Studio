<#
.SYNOPSIS
    Test-TTSStudio.ps1

.DESCRIPTION
    Offline tests for TTS-Studio.ps1. Stands in for Telnyx and the AWS CLI, so no
    keys or network are used. Requires ffmpeg. Exits 1 on any failure.

.NOTES
    Version: v1.1.0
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
$script:telnyxFails = $false

function Invoke-WebRequest {
    param($Uri, $Method, [switch]$UseBasicParsing, $TimeoutSec, $Headers, $ContentType, $Body, $OutFile)
    if ($script:telnyxFails) { throw 'Unauthorized' }
    & ffmpeg -nostdin -loglevel error -y -f lavfi -i 'sine=duration=1' -f mp3 $OutFile
}
function aws {
    if ($script:awsFails) { $global:LASTEXITCODE = 255; return 'denied' }
    $textArg = $args | Where-Object { "$_" -like 'file://*' }
    $script:awsText = [IO.File]::ReadAllText(($textArg -replace '^file://', ''), [Text.Encoding]::UTF8)
    $script:awsEncoding = $env:AWS_CLI_FILE_ENCODING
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

    $accented = 'Caf' + [char]0x00E9 + ' ' + [char]0x2019
    $savedEncoding = $env:AWS_CLI_FILE_ENCODING
    $null = New-Prompt -Provider Polly -Name u -Text $accented -Voice Matthew -Engine neural -OutputFolder $out
    Assert-That 'Polly text file is UTF-8' ($script:awsText -ceq $accented)
    Assert-That 'AWS CLI told to read UTF-8' ($script:awsEncoding -eq 'UTF-8')
    Assert-That 'Encoding variable restored' ($env:AWS_CLI_FILE_ENCODING -eq $savedEncoding)

    $w = New-Prompt -Provider Telnyx -Name 'greet.wav' -Text hi -Voice v -OutputFolder $out
    Assert-That 'Typed .wav is not doubled' ((Split-Path -Leaf $w) -eq 'greet.wav')
    foreach ($bad in 'CON', 'com1.backup', 'trailing.') {
        $err = Get-Failure { Get-PromptName $bad }
        Assert-That "Windows-unsafe name '$bad' rejected" ($err -match 'valid file name')
    }

    $script:telnyxFails = $true
    $err = Get-Failure { New-Prompt -Provider Telnyx -Name y -Text hi -Voice v -OutputFolder $out }
    Assert-That 'Telnyx error is reported' ($err -match 'Telnyx request failed: Unauthorized')
    $script:telnyxFails = $false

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
    $env:TELNYX_API_KEY = " padded `n"
    Assert-That 'Key whitespace is trimmed' ((Get-TelnyxKey) -ceq 'padded')
    $env:TELNYX_API_KEY = ''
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
# The simulated AWS failure leaves a nonzero LASTEXITCODE behind.
exit 0
