<#
.SYNOPSIS
    Test-Gui.ps1

.DESCRIPTION
    Opens the real window on Windows, drives it with stand-in providers, and saves
    screenshots. Exits 1 on any failure.

.PARAMETER ShotFolder
    Where to save the screenshots.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
param([string]$ShotFolder = (Join-Path ([IO.Path]::GetTempPath()) 'tts-shots'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'TTS-Studio.ps1') -NoGui
. (Join-Path $root 'src\Gui.ps1')

$work = Join-Path ([IO.Path]::GetTempPath()) ('tts-gui-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work, $ShotFolder -Force | Out-Null
$env:APPDATA = $work
$env:TELNYX_API_KEY = 'fake'
$script:messages = @()
$script:step = 0
$script:ticks = 0
$script:done = $false
# A real message box would block the test, so record the text instead.
function Show-Message { param([string]$Text, [string]$Buttons, [string]$Icon) $script:messages += $Text; 'Yes' }

function Save-Shot($window, [string]$name) {
    $bitmap = New-Object Drawing.Bitmap($window.Width, $window.Height)
    $window.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $window.Width, $window.Height)))
    $bitmap.Save((Join-Path $ShotFolder "$name-$($PSVersionTable.PSEdition).png"), [Drawing.Imaging.ImageFormat]::Png)
    $bitmap.Dispose()
}

$driver = {
    $script:ticks++
    if ($script:ticks -gt 120) { $script:messages += 'Timed out'; $script:job = $null; $script:ui.Form.Close(); return }
    if ($script:job) { return }
    switch ($script:step) {
        0 {
            $script:ui.Voice.Text = 'Telnyx.Ultra.Clara'
            $script:ui.Name.Text = 'welcome.wav'
            $script:ui.Folder.Text = $work
            $script:ui.Text.Text = 'Thank you for calling.'
            $script:ui.Generate.PerformClick()
        }
        1 {
            $script:generated = (Test-Path (Join-Path $work 'welcome.wav')) -and $script:ui.Play.Enabled
            $script:status = $script:ui.Status.Text
            Save-Shot $script:ui.Form 'main'
            foreach ($name in 'Polly', 'ElevenLabs', 'Telnyx') { $script:ui.Provider.SelectedItem = $name }
            $script:voiceKept = $script:ui.Voice.Text -eq 'Telnyx.Ultra.Clara'
        }
        2 {
            $picker = New-VoicePicker -Voices @(Get-VoiceRows)
            $picker.Show()
            $script:pickerFilter.Text = 'cla'
            $script:filtered = $script:pickerList.Items.Count -eq 1
            Save-Shot $picker 'voices'
            $picker.Close()
        }
        3 {
            $items = 'one', 'two' | ForEach-Object {
                @{ Provider = 'Telnyx'; Name = $_; Text = 'hi'; Voice = 'v'; SampleRate = 8000; Speed = 1.0; Normalize = $true }
            }
            Start-GuiBatch -Items $items -Overwrite $false
        }
        4 { $script:batchStatus = $script:ui.Status.Text; $script:done = $true; $script:ui.Form.Close() }
    }
    $script:step++
}
function Get-VoiceRows {
    [pscustomobject]@{ Name = 'Clara'; Language = 'en-US'; Gender = 'female'; Id = 'Telnyx.Ultra.Clara' }
    [pscustomobject]@{ Name = 'Joanna'; Language = 'en-US'; Gender = 'female'; Id = 'AWS.Polly.Joanna' }
}

try {
    Show-TtsStudio -InitScript ". '$(Join-Path $PSScriptRoot 'Stubs.ps1')'" -Driver $driver
    $checks = [ordered]@{
        'Window ran every step'           = $script:done
        'Generate button saves a prompt'  = $script:generated
        'Status shows the saved file'     = $script:status -match 'welcome\.wav'
        'Voice kept when switching'       = $script:voiceKept
        'Voice filter works'              = $script:filtered
        'Batch reports its result'        = $script:batchStatus -eq 'Saved 2 of 2'
        'Settings saved on close'         = Test-Path (Join-Path (Get-DataFolder) 'settings.json')
        'No error messages'               = $script:messages.Count -eq 0
    }
    $failed = 0
    foreach ($name in $checks.Keys) {
        if ($checks[$name]) { Write-Host "PASS  $name" } else { Write-Host "FAIL  $name"; $failed++ }
    }
    $script:messages | ForEach-Object { Write-Host "Message: $_" }
}
finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
if ($failed) { exit 1 }
exit 0
