<#
.SYNOPSIS
    Sign-Scripts.ps1

.DESCRIPTION
    Authenticode-signs every PowerShell script with a code-signing certificate
    from your own certificate store. Run before New-Release.ps1. Windows only.

.PARAMETER Thumbprint
    Certificate thumbprint. Default: the TTS_SIGN_THUMBPRINT variable.

.PARAMETER TimestampServer
    Your certificate issuer's timestamp URL. Default: TTS_TIMESTAMP_SERVER.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
param(
    [string]$Thumbprint = $env:TTS_SIGN_THUMBPRINT,
    [string]$TimestampServer = $env:TTS_TIMESTAMP_SERVER
)
$ErrorActionPreference = 'Stop'
if (-not $Thumbprint -or -not $TimestampServer) { throw 'Give -Thumbprint and -TimestampServer. Nothing was signed.' }
$certificate = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Thumbprint -eq $Thumbprint }
if (-not $certificate) { throw "No code-signing certificate $Thumbprint in your Personal store." }

$root = Split-Path -Parent $PSScriptRoot
$scripts = @(Get-Item (Join-Path $root 'TTS-Studio.ps1')) + @(Get-ChildItem (Join-Path $root 'src') -Recurse -Filter *.ps1)
foreach ($script in $scripts) {
    $result = Set-AuthenticodeSignature -FilePath $script.FullName -Certificate $certificate `
        -TimestampServer $TimestampServer -HashAlgorithm SHA256
    if ($result.Status -ne 'Valid') { throw "$($script.Name): $($result.Status) $($result.StatusMessage)" }
    "Signed $($script.Name)"
}
