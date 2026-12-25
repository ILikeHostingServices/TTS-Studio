<#
.SYNOPSIS
    Core.ps1

.DESCRIPTION
    Shared TTS Studio logic with no window code: keys, providers, audio
    conversion, single prompts, CSV batches, and background jobs.

.NOTES
    Version: v1.2.0
    Last Edit Date: 2026-12-25
#>
$ErrorActionPreference = 'Stop'
$script:AppVersion = 'v1.2.0'
$script:BuildDate = '2026-12-25'
$script:CorePath = $PSCommandPath
# Integrated loudness target (LUFS) and true peak ceiling (dBTP) for Even Volume.
$script:LoudnessTarget = -16
$script:PeakCeiling = -1.5
$script:Invariant = [Globalization.CultureInfo]::InvariantCulture

function Assert-Command {
    param([string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "'$Name' was not found on PATH. Install it, then restart TTS Studio."
    }
}

function Invoke-Native {
    # Returns standard output. With -IncludeError, returns standard error too.
    param([string]$Exe, [string[]]$Arguments, [switch]$IncludeError)
    # Windows PowerShell 5.1 turns native stderr into errors under 'Stop'.
    $ErrorActionPreference = 'Continue'
    $output = & $Exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "$Exe failed (exit $LASTEXITCODE): $(($output | Out-String).Trim())"
    }
    if ($IncludeError) { return $output | ForEach-Object { "$_" } }
    return $output | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] }
}

function Get-DataFolder {
    $base = $env:APPDATA
    if (-not $base) { $base = [IO.Path]::GetTempPath() }
    Join-Path $base 'TTS-Studio'
}

function Get-KeyFile {
    param([ValidateSet('telnyx', 'elevenlabs')][string]$Service = 'telnyx')
    Join-Path (Get-DataFolder) "$Service.key"
}

function Save-ApiKey {
    param([ValidateSet('telnyx', 'elevenlabs')][string]$Service, [Security.SecureString]$Key)
    # On Windows this is DPAPI: readable only by the same user on the same PC.
    $file = Get-KeyFile $Service
    New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force | Out-Null
    ConvertFrom-SecureString -SecureString $Key | Set-Content -LiteralPath $file
}

function Get-ApiKey {
    param([ValidateSet('telnyx', 'elevenlabs')][string]$Service)
    $variable = "$($Service.ToUpperInvariant())_API_KEY"
    $fromEnvironment = [Environment]::GetEnvironmentVariable($variable)
    if ($fromEnvironment) { return $fromEnvironment.Trim() }
    $file = Get-KeyFile $Service
    if (-not (Test-Path -LiteralPath $file)) { throw "No $Service key. Click Set API Key, or set $variable." }
    $secure = ConvertTo-SecureString -String (Get-Content -LiteralPath $file -Raw).Trim()
    (New-Object Net.NetworkCredential('', $secure)).Password.Trim()
}

function Invoke-TtsWeb {
    # One place for HTTPS calls. With -OutFile saves audio, otherwise returns parsed JSON.
    param([string]$Service, [string]$Uri, [hashtable]$Headers, $Body, [string]$OutFile)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # The progress bar slows downloads badly in Windows PowerShell 5.1.
    $ProgressPreference = 'SilentlyContinue'
    $request = @{ Uri = $Uri; Headers = $Headers; UseBasicParsing = $true; TimeoutSec = 60; Method = 'Get' }
    if ($Body) {
        $request.Method = 'Post'
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Body))
    }
    if ($OutFile) { $request.OutFile = $OutFile }
    try {
        $response = Invoke-WebRequest @request
    }
    catch {
        # The response body says what was wrong (bad voice, no balance, and so on).
        throw "$Service request failed: $($_.Exception.Message) $($_.ErrorDetails.Message)".Trim()
    }
    if (-not $OutFile) {
        # 5.1 guesses the wrong encoding for JSON without a charset, so decode the bytes.
        [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray()) | ConvertFrom-Json
    }
}

foreach ($providerFile in 'Telnyx', 'Polly', 'ElevenLabs') {
    . (Join-Path $PSScriptRoot "providers\$providerFile.ps1")
}

# To add a provider: write src\providers\<Name>.ps1, dot-source it above, and add a row here.
# Audio(request, workFolder) returns the ffmpeg input arguments. Voices(request) returns voice rows.
$script:Providers = [ordered]@{
    Telnyx     = @{ Audio = 'Get-TelnyxAudio'; Voices = 'Get-TelnyxVoiceList'; KeyService = 'telnyx'
        Engines = @(); UsesRegion = $false; DefaultVoice = '' }
    Polly      = @{ Audio = 'Get-PollyAudio'; Voices = 'Get-PollyVoiceList'; KeyService = $null
        Engines = @('neural', 'generative', 'long-form', 'standard'); UsesRegion = $true; DefaultVoice = 'Matthew' }
    ElevenLabs = @{ Audio = 'Get-ElevenLabsAudio'; Voices = 'Get-ElevenLabsVoiceList'; KeyService = 'elevenlabs'
        Engines = @('eleven_multilingual_v2', 'eleven_flash_v2_5', 'eleven_v4'); UsesRegion = $false; DefaultVoice = '' }
}

function Get-VoiceList {
    param([string]$Provider, [string]$Engine, [string]$Region)
    & $script:Providers[$Provider].Voices @{ Engine = $Engine; Region = $Region }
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

function Get-AudioFilter {
    # Builds the ffmpeg -af value for speed and Even Volume. Returns '' for neither.
    param([string[]]$InputArgs, [double]$Speed, [bool]$Normalize)
    $filters = @()
    if ($Speed -ne 1) { $filters += 'atempo=' + $Speed.ToString($script:Invariant) }
    if ($Normalize) {
        $target = "loudnorm=I=$($script:LoudnessTarget):TP=$($script:PeakCeiling.ToString($script:Invariant)):LRA=11"
        $measure = (@($filters) + "${target}:print_format=json") -join ','
        $report = (Invoke-Native 'ffmpeg' (@('-nostdin', '-hide_banner', '-nostats') + $InputArgs +
                @('-af', $measure, '-f', 'null', '-')) -IncludeError) -join "`n"
        $start = $report.LastIndexOf('{')
        $end = $report.LastIndexOf('}')
        if ($start -lt 0 -or $end -lt $start) { throw 'ffmpeg did not report a loudness measurement.' }
        $m = $report.Substring($start, $end - $start + 1) | ConvertFrom-Json
        # Silence or a clip under about half a second cannot be measured, so leave it as it is.
        if ("$($m.input_i)" -notmatch 'inf|nan') {
            $filters += "${target}:measured_I=$($m.input_i):measured_TP=$($m.input_tp):measured_LRA=$($m.input_lra)" +
                ":measured_thresh=$($m.input_thresh):offset=$($m.target_offset):linear=true"
        }
    }
    return $filters -join ','
}

function New-Prompt {
    param(
        [string]$Provider, [string]$Name, [string]$Text, [string]$Voice, [string]$Engine, [string]$Region,
        [string]$OutputFolder, [int]$SampleRate = 8000, [double]$Speed = 1, [string]$Language, [bool]$Normalize
    )
    if (-not $script:Providers.Contains($Provider)) { throw "Unknown provider '$Provider'." }
    $Name = Get-PromptName $Name
    if (-not $Text.Trim()) { throw 'Enter some text.' }
    if (-not $Voice) { throw 'Enter a voice.' }
    if ($Speed -lt 0.5 -or $Speed -gt 2) { throw 'Speed must be from 0.5 to 2.' }
    if (-not $OutputFolder -or -not (Test-Path -LiteralPath $OutputFolder -PathType Container)) {
        throw 'Choose an output folder that exists.'
    }
    Assert-Command 'ffmpeg'

    $work = Join-Path ([IO.Path]::GetTempPath()) ('tts-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $request = @{ Text = $Text; Voice = $Voice; Engine = $Engine; Region = $Region; Language = $Language }
        $inputArgs = @(& $script:Providers[$Provider].Audio $request $work)
        $filter = Get-AudioFilter -InputArgs $inputArgs -Speed $Speed -Normalize $Normalize
        $filterArgs = @()
        if ($filter) { $filterArgs = @('-af', $filter) }
        $wavTemp = Join-Path $work 'out.wav'
        $null = Invoke-Native 'ffmpeg' (@('-nostdin', '-loglevel', 'error', '-y') + $inputArgs + $filterArgs +
            @('-ar', "$SampleRate", '-ac', '1', '-c:a', 'pcm_s16le', $wavTemp))

        # Only replace an existing file after generation has fully succeeded.
        $wav = Join-Path $OutputFolder "$Name.wav"
        Move-Item -LiteralPath $wavTemp -Destination $wav -Force
        [ordered]@{ Name = $Name; Provider = $Provider; Voice = $Voice; Engine = $Engine; Region = $Region
            SampleRate = $SampleRate; Speed = $Speed; Language = $Language; Normalize = $Normalize; Text = $Text } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutputFolder "$Name.prompt.json") -Encoding UTF8
        return $wav
    }
    finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

function Import-PromptBatch {
    # Reads a CSV into New-Prompt requests. Checks every row before anything is billed.
    param([string]$Path, [hashtable]$Defaults)
    try {
        $strict = New-Object Text.UTF8Encoding($false, $true)
        $null = $strict.GetString([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).ProviderPath))
    }
    catch [Text.DecoderFallbackException] { throw 'The CSV is not UTF-8. In Excel, save it as "CSV UTF-8".' }
    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8)
    if (-not $rows.Count) { throw 'The CSV has no rows.' }
    $columns = $rows[0].PSObject.Properties.Name
    foreach ($required in 'Name', 'Text') {
        if ($columns -notcontains $required) { throw "The CSV needs a '$required' column." }
    }

    $errors = @()
    $seen = @{}
    $line = 1
    $items = foreach ($row in $rows) {
        $line++
        try {
            $provider = $Defaults.Provider
            if ($row.Provider) { $provider = $row.Provider.Trim() }
            $match = @($script:Providers.Keys | Where-Object { $_ -eq $provider })
            if (-not $match.Count) { throw "unknown provider '$provider'" }
            $provider = $match[0]
            # Voice, engine, and language defaults only make sense for the same provider.
            $item = @{ Provider = $provider; Voice = $script:Providers[$provider].DefaultVoice
                Engine = [string]($script:Providers[$provider].Engines | Select-Object -First 1)
                Region = $Defaults.Region; Language = ''; SampleRate = 8000; Speed = 1.0; Normalize = [bool]$Defaults.Normalize }
            if ($Defaults.SampleRate) { $item.SampleRate = [int]$Defaults.SampleRate }
            if ($Defaults.Speed) { $item.Speed = [double]$Defaults.Speed }
            if ($provider -eq $Defaults.Provider) {
                foreach ($key in 'Voice', 'Engine', 'Language') { if ($Defaults[$key]) { $item[$key] = $Defaults[$key] } }
            }
            foreach ($key in 'Voice', 'Engine', 'Region', 'Language') { if ($row.$key) { $item[$key] = $row.$key.Trim() } }
            if ($row.SampleRate) { $item.SampleRate = [int]$row.SampleRate }
            if ($row.Speed) { $item.Speed = [double]::Parse($row.Speed, $script:Invariant) }
            if ($row.Normalize) {
                if ($row.Normalize -notmatch '^(yes|no|true|false|1|0)$') { throw 'Normalize must be yes or no' }
                $item.Normalize = $row.Normalize -match '^(yes|true|1)$'
            }
            $item.Name = Get-PromptName "$($row.Name)"
            $item.Text = "$($row.Text)"
            if ($seen.ContainsKey($item.Name)) { throw "name '$($item.Name)' is used twice" }
            $seen[$item.Name] = $true
            if (-not $item.Text.Trim()) { throw 'no text' }
            if (-not $item.Voice) { throw 'no voice' }
            if (8000, 16000 -notcontains $item.SampleRate) { throw 'SampleRate must be 8000 or 16000' }
            if ($item.Speed -lt 0.5 -or $item.Speed -gt 2) { throw 'Speed must be from 0.5 to 2' }
            $item
        }
        catch { $errors += "Line ${line}: $($_.Exception.Message)" }
    }
    if ($errors.Count) { throw "Nothing was generated. Fix the CSV:`n$($errors -join "`n")" }
    return $items
}

function Get-BatchConflict {
    param([object[]]$Items, [string]$OutputFolder)
    $Items | Where-Object { Test-Path -LiteralPath (Join-Path $OutputFolder "$($_.Name).wav") } | ForEach-Object { $_.Name }
}

function Invoke-PromptBatch {
    # State (optional, synchronized): Cancel stops before the next item, Progress reports position.
    param([object[]]$Items, [string]$OutputFolder, [bool]$Overwrite, [hashtable]$State)
    $index = 0
    foreach ($item in $Items) {
        $index++
        $result = [pscustomobject]@{ Name = $item.Name; Status = 'Saved'; Message = '' }
        if ($State -and $State.Cancel) { $result.Status = 'Cancelled' }
        else {
            if ($State) { $State.Progress = "Generating $index of $($Items.Count): $($item.Name)" }
            try {
                $target = Join-Path $OutputFolder "$($item.Name).wav"
                if (-not $Overwrite -and (Test-Path -LiteralPath $target)) {
                    $result.Status = 'Skipped'
                    $result.Message = 'File already exists'
                }
                else { $result.Message = New-Prompt @item -OutputFolder $OutputFolder }
            }
            catch {
                $result.Status = 'Failed'
                $result.Message = $_.Exception.Message
            }
        }
        $result
    }
}

function Start-TtsJob {
    # Runs a core function in its own runspace so the window stays responsive.
    param([string]$Command, [hashtable]$Parameters, [string]$InitScript)
    $shell = [PowerShell]::Create()
    $null = $shell.AddScript({
            param($CorePath, $InitScript, $Command, $Parameters)
            . $CorePath
            if ($InitScript) { . ([scriptblock]::Create($InitScript)) }
            & $Command @Parameters
        }).AddArgument($script:CorePath).AddArgument($InitScript).AddArgument($Command).AddArgument($Parameters)
    @{ Shell = $shell; Handle = $shell.BeginInvoke() }
}

function Receive-TtsJob {
    param([hashtable]$Job)
    try {
        $output = $Job.Shell.EndInvoke($Job.Handle)
        if ($Job.Shell.Streams.Error.Count) { throw $Job.Shell.Streams.Error[0].Exception.Message }
        return $output
    }
    catch {
        # EndInvoke wraps the real error; show the original message.
        $exception = $_.Exception
        while ($exception.InnerException) { $exception = $exception.InnerException }
        throw $exception.Message
    }
    finally { $Job.Shell.Dispose() }
}
