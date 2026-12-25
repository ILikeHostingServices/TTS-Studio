<#
.SYNOPSIS
    Stubs.ps1

.DESCRIPTION
    Stand-ins for the provider web APIs and the AWS CLI, so tests use no keys and
    no network. Set $script:webFails or $script:awsFails to simulate errors.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
$script:awsFails = $false
$script:webFails = $false
$script:webCalls = @()

function Invoke-WebRequest {
    param($Uri, $Method, [switch]$UseBasicParsing, $TimeoutSec, $Headers, $ContentType, $Body, $OutFile)
    $sent = $null
    if ($Body) { $sent = [Text.Encoding]::UTF8.GetString($Body) | ConvertFrom-Json }
    $script:webCalls += [pscustomobject]@{ Uri = "$Uri"; Headers = $Headers; Body = $sent }
    if ($script:webFails) { throw 'Unauthorized' }
    if ($OutFile) {
        $null = & ffmpeg -nostdin -loglevel error -y -f lavfi -i 'sine=duration=1' -af 'volume=0.05' -f mp3 $OutFile
        return
    }
    $json = '{"voices":[{"provider":"telnyx","name":"Clara","id":"Telnyx.Ultra.Clara","language":"en-US","gender":"female"}]}'
    if ($Uri -match '/v2/voices') {
        if ($Uri -match 'next_page_token') { $json = '{"voices":[{"voice_id":"b2","name":"Bo","labels":{}}],"has_more":false}' }
        else { $json = '{"voices":[{"voice_id":"a1","name":"Ada","labels":{"gender":"female"}}],"has_more":true,"next_page_token":"n"}' }
    }
    [pscustomobject]@{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($json)) }
}

function aws {
    $global:LASTEXITCODE = 0
    if ($script:awsFails) { $global:LASTEXITCODE = 255; return 'denied' }
    if ($args -contains 'describe-voices') {
        return '{"Voices":[{"Id":"Joanna","Name":"Joanna","LanguageCode":"en-US","Gender":"Female"}]}'
    }
    $textArg = $args | Where-Object { "$_" -like 'file://*' }
    $script:awsText = [IO.File]::ReadAllText(($textArg -replace '^file://', ''), [Text.Encoding]::UTF8)
    $script:awsEncoding = $env:AWS_CLI_FILE_ENCODING
    $script:awsArgs = @($args)
    # One second of a quiet 440 Hz tone as 16-bit 16000 Hz PCM.
    $pcm = New-Object byte[] 32000
    for ($i = 0; $i -lt 16000; $i++) {
        $sample = [int16](1600 * [Math]::Sin(2 * [Math]::PI * 440 * $i / 16000))
        [BitConverter]::GetBytes($sample).CopyTo($pcm, 2 * $i)
    }
    [IO.File]::WriteAllBytes($args[-1], $pcm)
}
