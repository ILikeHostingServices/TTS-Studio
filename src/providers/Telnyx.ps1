<#
.SYNOPSIS
    Telnyx.ps1

.DESCRIPTION
    Telnyx text-to-speech provider: audio and voice list.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
$script:TelnyxBase = 'https://api.telnyx.com/v2/text-to-speech'

function Get-TelnyxAudio {
    param([hashtable]$Request, [string]$WorkFolder)
    $key = Get-ApiKey telnyx
    $body = @{ text = $Request.Text; voice = $Request.Voice }
    if ($Request.Language) { $body.language = $Request.Language }
    if ($Request.Text.TrimStart().StartsWith('<speak')) {
        # Telnyx accepts SSML only for its AWS Polly and Azure voices.
        if ($Request.Voice -notmatch '^(AWS|Azure)\.') {
            throw 'Telnyx accepts SSML only with AWS. or Azure. voices. Change the voice, or remove the SSML tags.'
        }
        $body.text_type = 'ssml'
    }
    $source = Join-Path $WorkFolder 'source.mp3'
    Invoke-TtsWeb -Service Telnyx -Uri "$($script:TelnyxBase)/speech" -Headers @{ Authorization = "Bearer $key" } `
        -Body $body -OutFile $source
    '-i', $source
}

function Get-TelnyxVoiceList {
    param([hashtable]$Request)
    $key = Get-ApiKey telnyx
    $result = Invoke-TtsWeb -Service Telnyx -Uri "$($script:TelnyxBase)/voices" -Headers @{ Authorization = "Bearer $key" }
    foreach ($v in $result.voices) {
        [pscustomobject]@{ Name = $v.name; Language = $v.language; Gender = $v.gender; Id = $v.id }
    }
}
