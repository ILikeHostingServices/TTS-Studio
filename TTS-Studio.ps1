<#
.SYNOPSIS
    TTS-Studio.ps1

.DESCRIPTION
    Small window app that turns text into PBX-ready WAV prompts using Telnyx or
    Amazon Polly. Each WAV gets a .prompt.json file so it can be reloaded and
    regenerated later.

.NOTES
    Version: v1.1.2
    Last Edit Date: 2026-12-25
    Requires: ffmpeg. Telnyx needs a key (Set Telnyx Key button or
    TELNYX_API_KEY). Polly needs the AWS CLI.
#>
[CmdletBinding()]
param(
    # Load the functions without opening the window (used for testing).
    [switch]$NoGui
)

$ErrorActionPreference = 'Stop'
$script:AppVersion = 'v1.1.2'
$script:BuildDate = '2026-12-25'
$script:TelnyxUri = 'https://api.telnyx.com/v2/text-to-speech/speech'

function Assert-Command {
    param([string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "'$Name' was not found on PATH. Install it, then restart TTS Studio."
    }
}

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

function Invoke-Native {
    param([string]$Exe, [string[]]$Arguments)
    # Windows PowerShell 5.1 turns native stderr into errors under 'Stop'.
    $ErrorActionPreference = 'Continue'
    $output = & $Exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "$Exe failed (exit $LASTEXITCODE): $(($output | Out-String).Trim())"
    }
}

function Get-PromptName {
    param([string]$Name)
    $clean = ($Name.Trim() -replace '\.wav$', '').Trim()
    # Windows also refuses trailing dots and reserved device names such as CON or COM1.
    if (-not $clean -or $clean.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
        $clean.EndsWith('.') -or $clean -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$') {
        throw 'Enter a valid file name.'
    }
    return $clean
}

function Get-KeyFile {
    $base = $env:APPDATA
    if (-not $base) { $base = [IO.Path]::GetTempPath() }
    Join-Path (Join-Path $base 'TTS-Studio') 'telnyx.key'
}

function Save-TelnyxKey {
    param([Security.SecureString]$Key)
    # On Windows this is DPAPI: readable only by the same user on the same PC.
    $file = Get-KeyFile
    New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force | Out-Null
    ConvertFrom-SecureString -SecureString $Key | Set-Content -LiteralPath $file
}

function Get-TelnyxKey {
    if ($env:TELNYX_API_KEY) { return $env:TELNYX_API_KEY.Trim() }
    $file = Get-KeyFile
    if (-not (Test-Path -LiteralPath $file)) { throw 'No Telnyx key. Click Set Telnyx Key, or set TELNYX_API_KEY.' }
    $secure = ConvertTo-SecureString -String (Get-Content -LiteralPath $file -Raw).Trim()
    (New-Object Net.NetworkCredential('', $secure)).Password.Trim()
}

function Get-TelnyxAudio {
    param([string]$Text, [string]$Voice, [string]$OutFile)
    $key = Get-TelnyxKey
    if ($Text.TrimStart().StartsWith('<speak')) {
        throw 'This text is Polly SSML. Switch to Polly, or remove the SSML tags.'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $json = @{ text = $Text; voice = $Voice } | ConvertTo-Json
    # The progress bar slows downloads badly in Windows PowerShell 5.1.
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $script:TelnyxUri -Method Post -UseBasicParsing -TimeoutSec 60 `
            -Headers @{ Authorization = "Bearer $key" } -ContentType 'application/json; charset=utf-8' `
            -Body ([Text.Encoding]::UTF8.GetBytes($json)) -OutFile $OutFile
    }
    catch {
        # The response body says what was wrong (bad voice, no balance, and so on).
        throw "Telnyx request failed: $($_.Exception.Message) $($_.ErrorDetails.Message)".Trim()
    }
}

function Get-PollyAudio {
    param([string]$Text, [string]$Voice, [string]$Engine, [string]$Region, [string]$OutFile)
    $aws = Get-AwsCli
    $textFile = "$OutFile.txt"
    [IO.File]::WriteAllText($textFile, $Text, (New-Object Text.UTF8Encoding($false)))
    # The AWS CLI reads file:// text in the Windows code page unless told otherwise.
    $savedEncoding = $env:AWS_CLI_FILE_ENCODING
    try {
        $env:AWS_CLI_FILE_ENCODING = 'UTF-8'
        $type = 'text'
        if ($Text.TrimStart().StartsWith('<speak')) { $type = 'ssml' }
        $arguments = @('polly', 'synthesize-speech', '--engine', $Engine, '--voice-id', $Voice,
            '--output-format', 'pcm', '--sample-rate', '16000', '--text-type', $type,
            '--text', "file://$textFile")
        if ($Region) { $arguments += @('--region', $Region) }
        $arguments += $OutFile
        Invoke-Native $aws $arguments
    }
    finally {
        $env:AWS_CLI_FILE_ENCODING = $savedEncoding
        Remove-Item -LiteralPath $textFile -ErrorAction SilentlyContinue
    }
}

function New-Prompt {
    param(
        [ValidateSet('Telnyx', 'Polly')][string]$Provider,
        [string]$Name, [string]$Text, [string]$Voice, [string]$Engine, [string]$Region,
        [string]$OutputFolder, [int]$SampleRate = 8000
    )
    $Name = Get-PromptName $Name
    if (-not $Text.Trim()) { throw 'Enter some text.' }
    if (-not $Voice) { throw 'Enter a voice.' }
    if (-not (Test-Path -LiteralPath $OutputFolder -PathType Container)) { throw 'Choose an output folder that exists.' }
    Assert-Command 'ffmpeg'

    $work = Join-Path ([IO.Path]::GetTempPath()) ('tts-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $wavTemp = Join-Path $work 'out.wav'
        if ($Provider -eq 'Telnyx') {
            $source = Join-Path $work 'source.mp3'
            Get-TelnyxAudio -Text $Text -Voice $Voice -OutFile $source
            $inputArgs = @('-i', $source)
        }
        else {
            $source = Join-Path $work 'source.pcm'
            Get-PollyAudio -Text $Text -Voice $Voice -Engine $Engine -Region $Region -OutFile $source
            $inputArgs = @('-f', 's16le', '-ar', '16000', '-ac', '1', '-i', $source)
        }
        Invoke-Native 'ffmpeg' (@('-nostdin', '-loglevel', 'error', '-y') + $inputArgs +
            @('-ar', "$SampleRate", '-ac', '1', '-c:a', 'pcm_s16le', $wavTemp))

        # Only replace an existing file after generation has fully succeeded.
        $wav = Join-Path $OutputFolder "$Name.wav"
        Move-Item -LiteralPath $wavTemp -Destination $wav -Force
        [ordered]@{ Name = $Name; Provider = $Provider; Voice = $Voice; Engine = $Engine
            Region = $Region; SampleRate = $SampleRate; Text = $Text } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutputFolder "$Name.prompt.json") -Encoding UTF8
        return $wav
    }
    finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($NoGui) { return }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$settingsDir = Join-Path $env:APPDATA 'TTS-Studio'
$settingsFile = Join-Path $settingsDir 'settings.json'
$logFile = Join-Path $settingsDir 'tts-studio.log'
New-Item -ItemType Directory -Path $settingsDir -Force | Out-Null
$settings = $null
if (Test-Path -LiteralPath $settingsFile) {
    try { $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json }
    catch { Add-Content $logFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm') Settings file unreadable: $($_.Exception.Message)" }
}

$form = New-Object Windows.Forms.Form
$form.Text = 'TTS Studio'
$form.ClientSize = New-Object Drawing.Size(640, 500)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.AutoScaleMode = 'Dpi'

function Add-Control {
    param([string]$Type, [int]$X, [int]$Y, [int]$W, [int]$H = 24, [string]$Text = '')
    $c = New-Object "Windows.Forms.$Type"
    $c.SetBounds($X, $Y, $W, $H)
    $c.Text = $Text
    $form.Controls.Add($c)
    return $c
}

$null = Add-Control Label 12 15 110 -Text 'Provider'
$cmbProvider = Add-Control ComboBox 130 12 180
$cmbProvider.DropDownStyle = 'DropDownList'
$cmbProvider.Items.AddRange(@('Telnyx', 'Polly'))
$null = Add-Control Label 12 47 110 -Text 'Voice'
$txtVoice = Add-Control TextBox 130 44 498
$null = Add-Control Label 12 79 110 -Text 'Polly Engine'
$cmbEngine = Add-Control ComboBox 130 76 180
$cmbEngine.DropDownStyle = 'DropDownList'
$cmbEngine.Items.AddRange(@('neural', 'generative', 'long-form', 'standard'))
$null = Add-Control Label 330 79 90 -Text 'AWS Region'
$txtRegion = Add-Control TextBox 428 76 200
$null = Add-Control Label 12 111 110 -Text 'File Name'
$txtName = Add-Control TextBox 130 108 320
$null = Add-Control Label 462 111 75 -Text 'Rate (Hz)'
$cmbRate = Add-Control ComboBox 540 108 88
$cmbRate.DropDownStyle = 'DropDownList'
$cmbRate.Items.AddRange(@('8000', '16000'))
$null = Add-Control Label 12 143 110 -Text 'Output Folder'
$txtFolder = Add-Control TextBox 130 140 400
$btnBrowse = Add-Control Button 540 139 88 26 'Browse'
$null = Add-Control Label 12 175 110 -Text 'Text or SSML'
$txtText = Add-Control TextBox 12 200 616 200
$txtText.Multiline = $true
$txtText.ScrollBars = 'Vertical'
$txtText.AcceptsReturn = $true
$btnGenerate = Add-Control Button 12 412 130 30 'Generate'
$btnPlay = Add-Control Button 150 412 100 30 'Play'
$btnLoad = Add-Control Button 258 412 130 30 'Load Prompt'
$btnKey = Add-Control Button 498 412 130 30 'Set Telnyx Key'
$btnPlay.Enabled = $false
$lblStatus = Add-Control Label 12 450 616 20 'Ready'
$null = Add-Control Label 12 476 616 18 "TTS Studio - $($script:AppVersion) - Built $($script:BuildDate)"

$voices = @{ Telnyx = ''; Polly = 'Matthew' }
if ($settings.TelnyxVoice) { $voices.Telnyx = $settings.TelnyxVoice }
if ($settings.PollyVoice) { $voices.Polly = $settings.PollyVoice }
$script:lastProvider = $null
$script:lastWav = $null

$cmbProvider.Add_SelectedIndexChanged({
    if ($script:lastProvider) { $voices[$script:lastProvider] = $txtVoice.Text }
    $script:lastProvider = [string]$cmbProvider.SelectedItem
    $txtVoice.Text = $voices[$script:lastProvider]
    $cmbEngine.Enabled = $txtRegion.Enabled = ($script:lastProvider -eq 'Polly')
})

$cmbProvider.SelectedItem = 'Telnyx'
$cmbEngine.SelectedItem = 'neural'
$cmbRate.SelectedItem = '8000'
if ($settings.Provider) { $cmbProvider.SelectedItem = $settings.Provider }
if ($settings.Engine) { $cmbEngine.SelectedItem = $settings.Engine }
if ($settings.SampleRate) { $cmbRate.SelectedItem = [string]$settings.SampleRate }
$txtRegion.Text = $settings.Region
$txtFolder.Text = $settings.OutputFolder

$btnBrowse.Add_Click({
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    if ($dialog.ShowDialog() -eq 'OK') { $txtFolder.Text = $dialog.SelectedPath }
})

$btnGenerate.Add_Click({
    try {
        $txtName.Text = Get-PromptName $txtName.Text
        $target = $null
        if ($txtFolder.Text) { $target = Join-Path $txtFolder.Text "$($txtName.Text).wav" }
        if ($target -and (Test-Path -LiteralPath $target)) {
            $answer = [Windows.Forms.MessageBox]::Show("Replace $target and its prompt file?", 'TTS Studio', 'YesNo', 'Warning')
            if ($answer -ne 'Yes') { return }
        }
        $btnGenerate.Enabled = $false
        $lblStatus.Text = 'Generating...'
        $form.Refresh()
        $script:lastWav = New-Prompt -Provider $cmbProvider.SelectedItem -Name $txtName.Text -Text $txtText.Text `
            -Voice $txtVoice.Text.Trim() -Engine $cmbEngine.SelectedItem -Region $txtRegion.Text.Trim() `
            -OutputFolder $txtFolder.Text -SampleRate ([int]$cmbRate.SelectedItem)
        $btnPlay.Enabled = $true
        $lblStatus.Text = "Saved $($script:lastWav)"
    }
    catch {
        $message = $_.Exception.Message
        $lblStatus.Text = 'Failed'
        Add-Content $logFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm') $message"
        [void][Windows.Forms.MessageBox]::Show($message, 'TTS Studio', 'OK', 'Error')
    }
    finally { $btnGenerate.Enabled = $true }
})

$btnPlay.Add_Click({
    try { (New-Object Media.SoundPlayer $script:lastWav).Play() }
    catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'TTS Studio') }
})

$btnKey.Add_Click({
    try {
        $cred = Get-Credential -UserName 'telnyx' -Message 'Paste the Telnyx API key into the Password box.'
        if ($cred -and $cred.Password.Length) {
            Save-TelnyxKey -Key $cred.Password
            $lblStatus.Text = 'Telnyx key saved (encrypted for this Windows user)'
        }
    }
    catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'TTS Studio') }
})

$btnLoad.Add_Click({
    $dialog = New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter = 'Prompt Files (*.prompt.json)|*.prompt.json'
    if ($dialog.ShowDialog() -ne 'OK') { return }
    try {
        $p = Get-Content -LiteralPath $dialog.FileName -Raw -Encoding UTF8 | ConvertFrom-Json
        $cmbProvider.SelectedItem = $p.Provider
        $txtVoice.Text = $p.Voice
        if ($p.Engine) { $cmbEngine.SelectedItem = $p.Engine }
        $txtRegion.Text = $p.Region
        $cmbRate.SelectedItem = [string]$p.SampleRate
        $txtName.Text = $p.Name
        $txtText.Text = $p.Text
        $txtFolder.Text = Split-Path -Parent $dialog.FileName
    }
    catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'TTS Studio') }
})

$form.Add_FormClosing({
    try {
        $voices[$script:lastProvider] = $txtVoice.Text
        [ordered]@{ Provider = $cmbProvider.SelectedItem; TelnyxVoice = $voices.Telnyx; PollyVoice = $voices.Polly
            Engine = $cmbEngine.SelectedItem; Region = $txtRegion.Text; SampleRate = $cmbRate.SelectedItem
            OutputFolder = $txtFolder.Text } | ConvertTo-Json | Set-Content -LiteralPath $settingsFile -Encoding UTF8
    }
    catch {
        Add-Content $logFile "$(Get-Date -Format 'yyyy-MM-dd HH:mm') Settings not saved: $($_.Exception.Message)"
        [void][Windows.Forms.MessageBox]::Show("Settings were not saved: $($_.Exception.Message)", 'TTS Studio')
    }
})

[void]$form.ShowDialog()
