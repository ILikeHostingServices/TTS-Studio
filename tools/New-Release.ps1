<#
.SYNOPSIS
    New-Release.ps1

.DESCRIPTION
    Builds the download ZIP and its SHA-256 file. Fails if the version asked for
    does not match the app.

.EXAMPLE
    .\tools\New-Release.ps1 -Version v1.2.0 -OutputFolder .\dist

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
param(
    [Parameter(Mandatory)][string]$Version,
    [string]$OutputFolder = (Join-Path (Split-Path -Parent $PSScriptRoot) 'dist')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'TTS-Studio.ps1') -NoGui
if ($Version -ne $script:AppVersion) { throw "Asked for $Version but the app is $($script:AppVersion)." }

$stage = Join-Path ([IO.Path]::GetTempPath()) ('tts-release-' + [guid]::NewGuid())
$folder = Join-Path $stage 'TTS-Studio'
New-Item -ItemType Directory -Path $folder, $OutputFolder -Force | Out-Null
try {
    foreach ($item in 'TTS-Studio.ps1', 'TTS-Studio.cmd', 'Install-AWSCLI.cmd', 'Install-FFmpeg.cmd', 'src', 'examples',
        'README.md', 'SECURITY.md', 'LICENSE', 'NOTICE', 'TTS-Studio-User-Guide.pdf') {
        Copy-Item -LiteralPath (Join-Path $root $item) -Destination $folder -Recurse
    }
    $zip = Join-Path $OutputFolder "TTS-Studio-$Version.zip"
    Compress-Archive -Path $folder -DestinationPath $zip -Force
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$zip.sha256" -Value "$hash  $(Split-Path -Leaf $zip)" -Encoding ASCII
    $zip
}
finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
