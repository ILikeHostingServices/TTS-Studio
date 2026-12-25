<#
.SYNOPSIS
    Polly.ps1

.DESCRIPTION
    Amazon Polly provider, through the AWS CLI: audio and voice list.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
function Get-AwsCli {
    if (Get-Command 'aws' -ErrorAction SilentlyContinue) { return 'aws' }
    # PATH can be stale right after an install; check the per-user and per-machine folders.
    foreach ($base in @($env:LOCALAPPDATA, $env:ProgramFiles)) {
        if (-not $base) { continue }
        $sub = 'Amazon\AWSCLIV2\aws.exe'
        if ($base -eq $env:LOCALAPPDATA) { $sub = "Programs\$sub" }
        $candidate = Join-Path $base $sub
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    throw "The AWS CLI was not found. Run Install-AWSCLI.cmd, then restart TTS Studio."
}

function Get-PollyAudio {
    param([hashtable]$Request, [string]$WorkFolder)
    $aws = Get-AwsCli
    $source = Join-Path $WorkFolder 'source.pcm'
    $textFile = Join-Path $WorkFolder 'text.txt'
    [IO.File]::WriteAllText($textFile, $Request.Text, (New-Object Text.UTF8Encoding($false)))
    # The AWS CLI reads file:// text in the Windows code page unless told otherwise.
    $savedEncoding = $env:AWS_CLI_FILE_ENCODING
    try {
        $env:AWS_CLI_FILE_ENCODING = 'UTF-8'
        $type = 'text'
        if ($Request.Text.TrimStart().StartsWith('<speak')) { $type = 'ssml' }
        $arguments = @('polly', 'synthesize-speech', '--engine', $Request.Engine, '--voice-id', $Request.Voice,
            '--output-format', 'pcm', '--sample-rate', '16000', '--text-type', $type,
            '--text', "file://$textFile")
        if ($Request.Language) { $arguments += @('--language-code', $Request.Language) }
        if ($Request.Region) { $arguments += @('--region', $Request.Region) }
        $arguments += $source
        $null = Invoke-Native $aws $arguments
    }
    finally { $env:AWS_CLI_FILE_ENCODING = $savedEncoding }
    '-f', 's16le', '-ar', '16000', '-ac', '1', '-i', $source
}

function Get-PollyVoiceList {
    param([hashtable]$Request)
    $arguments = @('polly', 'describe-voices', '--output', 'json')
    if ($Request.Engine) { $arguments += @('--engine', $Request.Engine) }
    if ($Request.Region) { $arguments += @('--region', $Request.Region) }
    $result = (Invoke-Native (Get-AwsCli) $arguments) -join "`n" | ConvertFrom-Json
    foreach ($v in $result.Voices) {
        [pscustomobject]@{ Name = $v.Name; Language = $v.LanguageCode; Gender = $v.Gender; Id = $v.Id }
    }
}
