<#
.SYNOPSIS
    Test-TTSStudio.ps1

.DESCRIPTION
    Offline tests for TTS Studio. Stands in for the providers, so no keys or
    network are used. Requires ffmpeg. Exits 1 on any failure.

.NOTES
    Version: v1.2.0
    Last Edit Date: 2026-12-25
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'TTS-Studio.ps1') -NoGui
. (Join-Path $PSScriptRoot 'Stubs.ps1')

$out = Join-Path ([IO.Path]::GetTempPath()) ('tts-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $out | Out-Null
$saved = @{}
foreach ($name in 'TELNYX_API_KEY', 'ELEVENLABS_API_KEY', 'APPDATA') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
$env:APPDATA = $out
$script:failed = 0

function Assert-That([string]$Name, [bool]$Condition) {
    if ($Condition) { Write-Host "PASS  $Name" }
    else { Write-Host "FAIL  $Name"; $script:failed++ }
}
function Get-Rate([string]$Path) { [BitConverter]::ToInt32([IO.File]::ReadAllBytes($Path), 24) }
function Get-Seconds([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    ($bytes.Length - 44) / (2 * [BitConverter]::ToInt32($bytes, 24))
}
function Get-Peak([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $peak = 0
    for ($i = 100; $i -lt $bytes.Length - 1; $i += 2) {
        $value = [Math]::Abs([int][BitConverter]::ToInt16($bytes, $i))
        if ($value -gt $peak) { $peak = $value }
    }
    $peak
}
function Get-Failure([scriptblock]$Block) { try { $null = & $Block; '' } catch { "$_" } }
function Save-Csv([string]$Name, [string[]]$Lines) {
    $path = Join-Path $out $Name
    [IO.File]::WriteAllLines($path, $Lines, (New-Object Text.UTF8Encoding($true)))
    $path
}

try {
    $env:TELNYX_API_KEY = 'fake'
    $env:ELEVENLABS_API_KEY = 'fake-eleven'
    $t = New-Prompt -Provider Telnyx -Name t -Text 'hi "there"' -Voice v -OutputFolder $out
    Assert-That 'Telnyx WAV is 8000 Hz' ((Get-Rate $t) -eq 8000)
    $p = New-Prompt -Provider Polly -Name p -Text '<speak>hi</speak>' -Voice Matthew -Engine neural -OutputFolder $out -SampleRate 16000
    Assert-That 'Polly WAV is 16000 Hz' ((Get-Rate $p) -eq 16000)
    Assert-That 'Prompt file written' (Test-Path (Join-Path $out 'p.prompt.json'))
    $e = New-Prompt -Provider ElevenLabs -Name e -Text hi -Voice 'a/1' -Engine eleven_flash_v2_5 -Language es -OutputFolder $out
    $call = $script:webCalls[-1]
    Assert-That 'ElevenLabs WAV is written' ((Get-Rate $e) -eq 8000)
    Assert-That 'ElevenLabs voice is escaped in the URL' ($call.Uri -match '/v1/text-to-speech/a%2F1\?output_format=mp3_44100_128$')
    Assert-That 'ElevenLabs sends model, language, and key' ($call.Body.model_id -eq 'eleven_flash_v2_5' -and
        $call.Body.language_code -eq 'es' -and $call.Headers['xi-api-key'] -eq 'fake-eleven')

    $null = New-Prompt -Provider Telnyx -Name s -Text '<speak>hi</speak>' -Voice 'AWS.Polly.Joanna' -Language en-US -OutputFolder $out
    $call = $script:webCalls[-1]
    Assert-That 'Telnyx SSML and language are sent' ($call.Body.text_type -eq 'ssml' -and $call.Body.language -eq 'en-US')
    $err = Get-Failure { New-Prompt -Provider Telnyx -Name s2 -Text '<speak>hi</speak>' -Voice 'Telnyx.Ultra.Clara' -OutputFolder $out }
    Assert-That 'Telnyx SSML needs an AWS or Azure voice' ($err -match 'only with AWS')

    $accented = 'Caf' + [char]0x00E9 + ' ' + [char]0x2019
    $savedEncoding = $env:AWS_CLI_FILE_ENCODING
    $null = New-Prompt -Provider Polly -Name u -Text $accented -Voice Matthew -Engine neural -Language en-US -OutputFolder $out
    Assert-That 'Polly text file is UTF-8' ($script:awsText -ceq $accented)
    Assert-That 'AWS CLI told to read UTF-8' ($script:awsEncoding -eq 'UTF-8')
    Assert-That 'Encoding variable restored' ($env:AWS_CLI_FILE_ENCODING -eq $savedEncoding)
    Assert-That 'Polly language code is sent' ($script:awsArgs -contains '--language-code')

    $slow = New-Prompt -Provider Polly -Name slow -Text hi -Voice M -Engine neural -Speed 0.5 -OutputFolder $out
    Assert-That 'Speed 0.5 doubles the length' ([Math]::Abs((Get-Seconds $slow) - 2) -lt 0.2)
    $plain = New-Prompt -Provider Polly -Name plain -Text hi -Voice M -Engine neural -OutputFolder $out
    $loud = New-Prompt -Provider Polly -Name loud -Text hi -Voice M -Engine neural -Normalize $true -OutputFolder $out
    Assert-That 'Even Volume raises a quiet clip' ((Get-Peak $loud) -gt 2 * (Get-Peak $plain))
    Assert-That 'Even Volume keeps the sample rate' ((Get-Rate $loud) -eq 8000)
    $err = Get-Failure { New-Prompt -Provider Polly -Name fast -Text hi -Voice M -Engine neural -Speed 3 -OutputFolder $out }
    Assert-That 'Speed out of range rejected' ($err -match 'Speed must be')

    $w = New-Prompt -Provider Telnyx -Name 'greet.wav' -Text hi -Voice v -OutputFolder $out
    Assert-That 'Typed .wav is not doubled' ((Split-Path -Leaf $w) -eq 'greet.wav')
    foreach ($bad in 'CON', 'com1.backup', 'trailing.') {
        $err = Get-Failure { Get-PromptName $bad }
        Assert-That "Windows-unsafe name '$bad' rejected" ($err -match 'valid file name')
    }
    $err = Get-Failure { New-Prompt -Provider Polly -Name 'a/b' -Text hi -Voice M -Engine neural -OutputFolder $out }
    Assert-That 'Bad file name rejected' ($err -match 'valid file name')

    $voices = @(Get-VoiceList -Provider Telnyx)
    Assert-That 'Telnyx voice list' ($voices.Count -eq 1 -and $voices[0].Id -eq 'Telnyx.Ultra.Clara')
    $voices = @(Get-VoiceList -Provider Polly -Engine neural)
    Assert-That 'Polly voice list' ($voices[0].Id -eq 'Joanna' -and $voices[0].Language -eq 'en-US')
    $voices = @(Get-VoiceList -Provider ElevenLabs)
    Assert-That 'ElevenLabs voice list follows pages' ($voices.Count -eq 2 -and $voices[1].Id -eq 'b2')

    $batch = Join-Path $out 'batch'
    New-Item -ItemType Directory -Path $batch | Out-Null
    $csv = Save-Csv 'good.csv' @('Name,Text,Provider,Voice,Speed', "main,`"$accented, press 1", "or 2`",,,", 'hours,Open daily,polly,Joanna,1.25')
    $defaults = @{ Provider = 'Telnyx'; Voice = 'Telnyx.Ultra.Clara'; SampleRate = 8000 }
    $items = @(Import-PromptBatch -Path $csv -Defaults $defaults)
    Assert-That 'CSV rows use defaults and overrides' ($items.Count -eq 2 -and $items[0].Voice -eq 'Telnyx.Ultra.Clara' -and
        $items[1].Provider -ceq 'Polly' -and $items[1].Engine -eq 'neural' -and $items[1].Speed -eq 1.25)
    Assert-That 'CSV keeps accents and line breaks' ($items[0].Text.StartsWith($accented) -and $items[0].Text -match "`n")
    $results = @(Invoke-PromptBatch -Items $items -OutputFolder $batch)
    Assert-That 'Batch saves every row' (@($results | Where-Object { $_.Status -eq 'Saved' }).Count -eq 2)
    $results = @(Invoke-PromptBatch -Items $items -OutputFolder $batch)
    Assert-That 'Batch keeps existing files unless told' (@($results | Where-Object { $_.Status -eq 'Skipped' }).Count -eq 2)
    $results = @(Invoke-PromptBatch -Items $items -OutputFolder $batch -Overwrite $true -State @{ Cancel = $true })
    Assert-That 'Batch cancel stops work' (@($results | Where-Object { $_.Status -eq 'Cancelled' }).Count -eq 2)
    $script:awsFails = $true
    $results = @(Invoke-PromptBatch -Items $items -OutputFolder $batch -Overwrite $true)
    Assert-That 'Batch continues and reports a failed row' ($results[0].Status -eq 'Saved' -and $results[1].Status -eq 'Failed')
    $script:awsFails = $false

    $csv = Save-Csv 'bad.csv' @('Name,Text,Speed', 'a,hi,', 'A,hi,', 'b,,', 'c,hi,9')
    $err = Get-Failure { Import-PromptBatch -Path $csv -Defaults $defaults }
    Assert-That 'Bad CSV lists every problem' ($err -match 'Line 3' -and $err -match 'Line 4' -and $err -match 'Line 5')
    $ansi = Join-Path $out 'ansi.csv'
    [IO.File]::WriteAllBytes($ansi, [byte[]](78, 97, 109, 101, 44, 84, 101, 120, 116, 10, 97, 44, 0xE9, 10))
    $err = Get-Failure { Import-PromptBatch -Path $ansi -Defaults $defaults }
    Assert-That 'Non-UTF-8 CSV refused' ($err -match 'not UTF-8')

    $stubs = ". '$(Join-Path $PSScriptRoot 'Stubs.ps1')'"
    $job = Start-TtsJob -Command Invoke-PromptBatch -InitScript $stubs -Parameters @{ Items = $items; OutputFolder = $batch; Overwrite = $true }
    $results = @(Receive-TtsJob $job)
    Assert-That 'Background job generates' (@($results | Where-Object { $_.Status -eq 'Saved' }).Count -eq 2)
    $job = Start-TtsJob -Command Get-VoiceList -InitScript "$stubs; `$script:webFails = `$true" -Parameters @{ Provider = 'Telnyx' }
    $err = Get-Failure { Receive-TtsJob $job }
    Assert-That 'Background job reports errors' ($err -match 'Telnyx request failed: Unauthorized')

    $script:webFails = $true
    $err = Get-Failure { New-Prompt -Provider Telnyx -Name y -Text hi -Voice v -OutputFolder $out }
    Assert-That 'Telnyx error is reported' ($err -match 'Telnyx request failed: Unauthorized')
    $script:webFails = $false

    $script:awsFails = $true
    $before = (Get-Item $p).Length
    $err = Get-Failure { New-Prompt -Provider Polly -Name p -Text hi -Voice M -Engine neural -OutputFolder $out }
    Assert-That 'Provider error is reported' ($err -match 'exit 255')
    Assert-That 'Old WAV kept after failure' ((Get-Item $p).Length -eq $before)
    $script:awsFails = $false

    $env:TELNYX_API_KEY = ''
    $err = Get-Failure { New-Prompt -Provider Telnyx -Name x -Text hi -Voice v -OutputFolder $out }
    Assert-That 'Missing key fails closed' ($err -match 'No telnyx key')
    foreach ($service in 'telnyx', 'elevenlabs') {
        $env:ELEVENLABS_API_KEY = ''
        Save-ApiKey -Service $service -Key (ConvertTo-SecureString "stored-$service" -AsPlainText -Force)
        Assert-That "Saved $service key reads back" ((Get-ApiKey $service) -eq "stored-$service")
        Assert-That "$service key file is not plaintext" ((Get-Content (Get-KeyFile $service) -Raw) -notmatch "stored-$service")
    }
    $env:TELNYX_API_KEY = " padded `n"
    Assert-That 'Key whitespace is trimmed' ((Get-ApiKey telnyx) -ceq 'padded')

    # The command line batch mode must exit nonzero when a row cannot be done.
    $exe = (Get-Process -Id $PID).Path
    $app = Join-Path $root 'TTS-Studio.ps1'
    $csv = Save-Csv 'cli.csv' @('Name,Text', 'main,hi')
    & $exe -NoProfile -ExecutionPolicy Bypass -File $app -BatchFile $csv -OutputFolder $batch -Voice v | Out-Null
    Assert-That 'Command line batch exits 1 when a row is skipped' ($LASTEXITCODE -eq 1)
}
finally {
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    Remove-Item -LiteralPath $out -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Host "$($script:failed) test(s) failed"; exit 1 }
Write-Host 'All tests passed'
# Simulated failures leave a nonzero LASTEXITCODE behind.
exit 0
