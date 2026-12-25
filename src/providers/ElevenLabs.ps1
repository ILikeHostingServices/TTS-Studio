<#
.SYNOPSIS
    ElevenLabs.ps1

.DESCRIPTION
    ElevenLabs provider: audio and voice list. The Engine value is the model ID.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
$script:ElevenLabsBase = 'https://api.elevenlabs.io'

function Get-ElevenLabsAudio {
    param([hashtable]$Request, [string]$WorkFolder)
    $key = Get-ApiKey elevenlabs
    if ($Request.Text.TrimStart().StartsWith('<speak')) {
        throw 'ElevenLabs does not take <speak> SSML. Switch to Polly, or remove the SSML tags.'
    }
    $body = @{ text = $Request.Text }
    if ($Request.Engine) { $body.model_id = $Request.Engine }
    if ($Request.Language) { $body.language_code = $Request.Language }
    $voice = [Uri]::EscapeDataString($Request.Voice)
    $source = Join-Path $WorkFolder 'source.mp3'
    Invoke-TtsWeb -Service ElevenLabs -Uri "$($script:ElevenLabsBase)/v1/text-to-speech/${voice}?output_format=mp3_44100_128" `
        -Headers @{ 'xi-api-key' = $key } -Body $body -OutFile $source
    '-i', $source
}

function Get-ElevenLabsVoiceList {
    param([hashtable]$Request)
    $key = Get-ApiKey elevenlabs
    $token = $null
    do {
        $uri = "$($script:ElevenLabsBase)/v2/voices?page_size=100"
        if ($token) { $uri += "&next_page_token=$([Uri]::EscapeDataString($token))" }
        $page = Invoke-TtsWeb -Service ElevenLabs -Uri $uri -Headers @{ 'xi-api-key' = $key }
        foreach ($v in $page.voices) {
            [pscustomobject]@{ Name = $v.name; Language = $v.labels.language; Gender = $v.labels.gender; Id = $v.voice_id }
        }
        $token = $null
        if ($page.has_more) { $token = $page.next_page_token }
    } while ($token)
}
