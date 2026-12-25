<#
.SYNOPSIS
    Gui.ps1

.DESCRIPTION
    The TTS Studio window. Needs Core.ps1 loaded first. Slow work runs in a
    background job that a timer watches, so the window never freezes.

.NOTES
    Version: v1.0.0
    Last Edit Date: 2026-12-25
#>
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Show-Message {
    param([string]$Text, [string]$Buttons = 'OK', [string]$Icon = 'Information')
    [Windows.Forms.MessageBox]::Show($Text, 'TTS Studio', $Buttons, $Icon)
}

function Write-TtsLog {
    param([string]$Message)
    Add-Content -LiteralPath (Join-Path (Get-DataFolder) 'tts-studio.log') "$(Get-Date -Format 'yyyy-MM-dd HH:mm') $Message"
}

function Show-Failure {
    param([string]$Message)
    $script:ui.Status.Text = 'Failed'
    Write-TtsLog $Message
    $null = Show-Message $Message 'OK' 'Error'
}

function Add-Control {
    param($Parent, [string]$Type, [int]$X, [int]$Y, [int]$W, [int]$H = 24, [string]$Text = '')
    $c = New-Object "Windows.Forms.$Type"
    $c.SetBounds($X, $Y, $W, $H)
    $c.Text = $Text
    $Parent.Controls.Add($c)
    return $c
}

function Set-Busy {
    param([bool]$Busy)
    foreach ($name in 'Generate', 'Batch', 'Voices', 'Load', 'Key') { $script:ui[$name].Enabled = -not $Busy }
    $script:ui.Cancel.Enabled = $Busy -and $null -ne $script:jobState
    if (-not $Busy) { $script:ui.Key.Enabled = [bool]$script:Providers[[string]$script:ui.Provider.SelectedItem].KeyService }
}

function Start-GuiJob {
    # OnDone receives the job output on the window thread.
    param([string]$Command, [hashtable]$Parameters, [string]$Status, [scriptblock]$OnDone)
    Set-Busy $true
    $script:ui.Status.Text = $Status
    $script:onDone = $OnDone
    $script:job = Start-TtsJob -Command $Command -Parameters $Parameters -InitScript $script:initScript
    $script:timer.Start()
}

function Start-GuiBatch {
    param([object[]]$Items, [bool]$Overwrite)
    $script:jobState = [hashtable]::Synchronized(@{ Cancel = $false; Progress = '' })
    $script:jobFolder = $script:ui.Folder.Text
    Start-GuiJob -Command Invoke-PromptBatch -Status 'Generating...' -Parameters @{
        Items = $Items; OutputFolder = $script:jobFolder; Overwrite = $Overwrite; State = $script:jobState
    } -OnDone {
        param($output)
        $results = @($output)
        $saved = @($results | Where-Object { $_.Status -eq 'Saved' })
        $problems = @($results | Where-Object { $_.Status -ne 'Saved' })
        foreach ($p in $problems) { Write-TtsLog "$($p.Name): $($p.Status) $($p.Message)" }
        if ($saved.Count) {
            $script:lastWav = $saved[-1].Message
            $script:ui.Play.Enabled = $true
        }
        if ($results.Count -eq 1) {
            if ($saved.Count) { $script:ui.Status.Text = "Saved $($script:lastWav)" }
            elseif ($problems[0].Status -eq 'Failed') { Show-Failure $problems[0].Message }
            else { $script:ui.Status.Text = $problems[0].Status }
            return
        }
        $summary = "Saved $($saved.Count) of $($results.Count)"
        $script:ui.Status.Text = $summary
        $report = Join-Path $script:jobFolder 'batch-results.csv'
        $results | Export-Csv -LiteralPath $report -NoTypeInformation -Encoding UTF8
        if ($problems.Count) {
            $first = ($problems | Select-Object -First 8 | ForEach-Object { "$($_.Name): $($_.Status) $($_.Message)" }) -join "`n"
            $null = Show-Message "$summary. Full list: $report`n`n$first" 'OK' 'Warning'
        }
    }
}

function Get-FormRequest {
    $provider = [string]$script:ui.Provider.SelectedItem
    $engine = ''
    if ($script:Providers[$provider].Engines.Count) { $engine = [string]$script:ui.Engine.SelectedItem }
    $region = ''
    if ($script:Providers[$provider].UsesRegion) { $region = $script:ui.Region.Text.Trim() }
    @{ Provider = $provider; Voice = $script:ui.Voice.Text.Trim(); Engine = $engine; Region = $region
        Language = $script:ui.Language.Text.Trim(); SampleRate = [int]$script:ui.Rate.SelectedItem
        Speed = [double]$script:ui.Speed.Value; Normalize = $script:ui.Normalize.Checked }
}

function Update-ProviderFields {
    $provider = [string]$script:ui.Provider.SelectedItem
    if ($script:lastProvider) {
        $script:voices[$script:lastProvider] = $script:ui.Voice.Text
        $script:engines[$script:lastProvider] = [string]$script:ui.Engine.SelectedItem
    }
    $script:lastProvider = $provider
    $info = $script:Providers[$provider]
    $script:ui.Voice.Text = $script:voices[$provider]
    $script:ui.Engine.Items.Clear()
    foreach ($e in $info.Engines) { $null = $script:ui.Engine.Items.Add($e) }
    $script:ui.Engine.Enabled = [bool]$info.Engines.Count
    if ($info.Engines.Count) {
        $script:ui.Engine.SelectedItem = $script:engines[$provider]
        if ($script:ui.Engine.SelectedIndex -lt 0) { $script:ui.Engine.SelectedIndex = 0 }
    }
    $script:ui.Region.Enabled = $info.UsesRegion
    $script:ui.Key.Enabled = [bool]$info.KeyService
}

function Update-VoiceFilter {
    $needle = $script:pickerFilter.Text.ToLowerInvariant()
    $script:pickerList.BeginUpdate()
    $script:pickerList.Items.Clear()
    foreach ($v in $script:pickerVoices) {
        if ($needle -and -not "$($v.Name) $($v.Language) $($v.Gender) $($v.Id)".ToLowerInvariant().Contains($needle)) { continue }
        $item = New-Object Windows.Forms.ListViewItem([string]$v.Name)
        foreach ($value in $v.Language, $v.Gender, $v.Id) { $null = $item.SubItems.Add([string]$value) }
        $null = $script:pickerList.Items.Add($item)
    }
    $script:pickerList.EndUpdate()
}

function New-VoicePicker {
    param([object[]]$Voices)
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Choose a Voice'
    $dialog.ClientSize = New-Object Drawing.Size(620, 420)
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $null = Add-Control $dialog Label 12 15 60 -Text 'Filter'
    $script:pickerFilter = Add-Control $dialog TextBox 75 12 533
    $script:pickerList = Add-Control $dialog ListView 12 44 596 330
    $script:pickerList.View = 'Details'
    $script:pickerList.FullRowSelect = $true
    $script:pickerList.MultiSelect = $false
    foreach ($column in @(@('Name', 150), @('Language', 80), @('Gender', 70), @('Voice ID', 270))) {
        $null = $script:pickerList.Columns.Add($column[0], $column[1])
    }
    $ok = Add-Control $dialog Button 410 382 95 28 'Use Voice'
    $ok.DialogResult = 'OK'
    $cancel = Add-Control $dialog Button 513 382 95 28 'Cancel'
    $cancel.DialogResult = 'Cancel'
    $dialog.AcceptButton = $ok
    $dialog.CancelButton = $cancel
    $script:pickerVoices = @($Voices | Sort-Object Language, Name)
    $script:pickerFilter.Add_TextChanged({ Update-VoiceFilter })
    $script:pickerList.Add_DoubleClick({ $script:pickerList.FindForm().DialogResult = 'OK' })
    Update-VoiceFilter
    return $dialog
}

function Show-TtsStudio {
    # InitScript and Driver exist so the window can be tested with stand-in providers.
    param([string]$InitScript, [scriptblock]$Driver)
    [Windows.Forms.Application]::EnableVisualStyles()
    $script:initScript = $InitScript
    New-Item -ItemType Directory -Path (Get-DataFolder) -Force | Out-Null
    $script:settingsFile = Join-Path (Get-DataFolder) 'settings.json'
    $settings = $null
    if (Test-Path -LiteralPath $script:settingsFile) {
        try { $settings = Get-Content -LiteralPath $script:settingsFile -Raw | ConvertFrom-Json }
        catch { Write-TtsLog "Settings file unreadable: $($_.Exception.Message)" }
    }

    $form = New-Object Windows.Forms.Form
    $form.Text = 'TTS Studio'
    $form.ClientSize = New-Object Drawing.Size(640, 530)
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.StartPosition = 'CenterScreen'
    $form.AutoScaleMode = 'Dpi'
    $script:ui = @{ Form = $form }

    $null = Add-Control $form Label 12 15 110 -Text 'Provider'
    $script:ui.Provider = Add-Control $form ComboBox 130 12 180
    $script:ui.Provider.DropDownStyle = 'DropDownList'
    foreach ($name in $script:Providers.Keys) { $null = $script:ui.Provider.Items.Add($name) }
    $null = Add-Control $form Label 12 47 110 -Text 'Voice'
    $script:ui.Voice = Add-Control $form TextBox 130 44 400
    $script:ui.Voices = Add-Control $form Button 540 43 88 26 'Voices...'
    $null = Add-Control $form Label 12 79 110 -Text 'Engine or Model'
    $script:ui.Engine = Add-Control $form ComboBox 130 76 180
    $script:ui.Engine.DropDownStyle = 'DropDownList'
    $null = Add-Control $form Label 330 79 90 -Text 'AWS Region'
    $script:ui.Region = Add-Control $form TextBox 428 76 200
    $null = Add-Control $form Label 12 111 110 -Text 'File Name'
    $script:ui.Name = Add-Control $form TextBox 130 108 320
    $null = Add-Control $form Label 462 111 75 -Text 'Rate (Hz)'
    $script:ui.Rate = Add-Control $form ComboBox 540 108 88
    $script:ui.Rate.DropDownStyle = 'DropDownList'
    $script:ui.Rate.Items.AddRange(@('8000', '16000'))
    $null = Add-Control $form Label 12 143 110 -Text 'Output Folder'
    $script:ui.Folder = Add-Control $form TextBox 130 140 400
    $browse = Add-Control $form Button 540 139 88 26 'Browse'
    $null = Add-Control $form Label 12 175 110 -Text 'Speed'
    $script:ui.Speed = Add-Control $form NumericUpDown 130 172 70
    $script:ui.Speed.DecimalPlaces = 2
    $script:ui.Speed.Increment = [decimal]0.05
    $script:ui.Speed.Minimum = [decimal]0.5
    $script:ui.Speed.Maximum = [decimal]2
    $script:ui.Speed.Value = [decimal]1
    $null = Add-Control $form Label 220 175 90 -Text 'Language'
    $script:ui.Language = Add-Control $form TextBox 312 172 100
    $script:ui.Normalize = Add-Control $form CheckBox 428 172 200 -Text 'Even Out Volume'
    $null = Add-Control $form Label 12 207 110 -Text 'Text or SSML'
    $script:ui.Text = Add-Control $form TextBox 12 232 616 200
    $script:ui.Text.Multiline = $true
    $script:ui.Text.ScrollBars = 'Vertical'
    $script:ui.Text.AcceptsReturn = $true
    $script:ui.Generate = Add-Control $form Button 12 444 110 30 'Generate'
    $script:ui.Play = Add-Control $form Button 130 444 80 30 'Play'
    $script:ui.Load = Add-Control $form Button 218 444 110 30 'Load Prompt'
    $script:ui.Batch = Add-Control $form Button 336 444 100 30 'Batch CSV'
    $script:ui.Cancel = Add-Control $form Button 444 444 80 30 'Cancel'
    $script:ui.Key = Add-Control $form Button 532 444 96 30 'Set API Key'
    $script:ui.Play.Enabled = $false
    $script:ui.Cancel.Enabled = $false
    $script:ui.Status = Add-Control $form Label 12 482 616 20 'Ready'
    $null = Add-Control $form Label 12 506 616 18 "TTS Studio - $($script:AppVersion) - Built $($script:BuildDate)"

    $script:voices = @{}
    $script:engines = @{}
    foreach ($name in $script:Providers.Keys) {
        $script:voices[$name] = $script:Providers[$name].DefaultVoice
        if ($settings."${name}Voice") { $script:voices[$name] = $settings."${name}Voice" }
        $script:engines[$name] = $settings."${name}Engine"
    }
    # Settings saved by v1.1 stored the Polly engine as Engine.
    if (-not $script:engines.Polly) { $script:engines.Polly = $settings.Engine }
    $script:lastProvider = $null
    $script:lastWav = $null
    $script:job = $null
    $script:jobState = $null

    $script:ui.Provider.Add_SelectedIndexChanged({ Update-ProviderFields })
    $script:ui.Provider.SelectedItem = 'Telnyx'
    if ($settings.Provider) { $script:ui.Provider.SelectedItem = $settings.Provider }
    $script:ui.Rate.SelectedItem = '8000'
    if ($settings.SampleRate) { $script:ui.Rate.SelectedItem = [string]$settings.SampleRate }
    if ($settings.Speed) { $script:ui.Speed.Value = [decimal]$settings.Speed }
    $script:ui.Normalize.Checked = $true
    if ($null -ne $settings.Normalize) { $script:ui.Normalize.Checked = [bool]$settings.Normalize }
    $script:ui.Region.Text = $settings.Region
    $script:ui.Language.Text = $settings.Language
    $script:ui.Folder.Text = $settings.OutputFolder

    $script:timer = New-Object Windows.Forms.Timer
    $script:timer.Interval = 200
    $script:timer.Add_Tick({
            if ($script:jobState -and $script:jobState.Progress) { $script:ui.Status.Text = $script:jobState.Progress }
            if (-not $script:job -or -not $script:job.Handle.IsCompleted) { return }
            $script:timer.Stop()
            $job = $script:job
            $script:job = $null
            $script:jobState = $null
            Set-Busy $false
            try { & $script:onDone (Receive-TtsJob $job) }
            catch { Show-Failure $_.Exception.Message }
        })

    $browse.Add_Click({
            $dialog = New-Object Windows.Forms.FolderBrowserDialog
            if ($dialog.ShowDialog() -eq 'OK') { $script:ui.Folder.Text = $dialog.SelectedPath }
        })

    $script:ui.Generate.Add_Click({
            try {
                $script:ui.Name.Text = Get-PromptName $script:ui.Name.Text
                $item = Get-FormRequest
                $item.Name = $script:ui.Name.Text
                $item.Text = $script:ui.Text.Text
                if ($script:ui.Folder.Text) {
                    $target = Join-Path $script:ui.Folder.Text "$($item.Name).wav"
                    if ((Test-Path -LiteralPath $target) -and
                        (Show-Message "Replace $target and its prompt file?" 'YesNo' 'Warning') -ne 'Yes') { return }
                }
                Start-GuiBatch -Items @($item) -Overwrite $true
            }
            catch { Show-Failure $_.Exception.Message }
        })

    $script:ui.Batch.Add_Click({
            try {
                $dialog = New-Object Windows.Forms.OpenFileDialog
                $dialog.Filter = 'CSV Files (*.csv)|*.csv'
                if ($dialog.ShowDialog() -ne 'OK') { return }
                $folder = $script:ui.Folder.Text
                if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) {
                    throw 'Choose an output folder that exists.'
                }
                $items = @(Import-PromptBatch -Path $dialog.FileName -Defaults (Get-FormRequest))
                if ((Show-Message "Generate $($items.Count) prompts? Each one is billed by its provider." 'YesNo' 'Question') -ne 'Yes') { return }
                $overwrite = $false
                $existing = @(Get-BatchConflict -Items $items -OutputFolder $folder)
                if ($existing.Count) {
                    $answer = Show-Message "$($existing.Count) file(s) already exist. Replace them? No keeps them and skips those rows." 'YesNoCancel' 'Warning'
                    if ($answer -eq 'Cancel') { return }
                    $overwrite = $answer -eq 'Yes'
                }
                Start-GuiBatch -Items $items -Overwrite $overwrite
            }
            catch { Show-Failure $_.Exception.Message }
        })

    $script:ui.Cancel.Add_Click({
            if ($script:jobState) {
                $script:jobState.Cancel = $true
                $script:jobState.Progress = 'Cancelling after the current prompt...'
            }
        })

    $script:ui.Voices.Add_Click({
            try {
                $request = Get-FormRequest
                Start-GuiJob -Command Get-VoiceList -Status 'Loading voices...' -Parameters @{
                    Provider = $request.Provider; Engine = $request.Engine; Region = $request.Region
                } -OnDone {
                    param($output)
                    $script:ui.Status.Text = 'Ready'
                    $picker = New-VoicePicker -Voices @($output)
                    if ($picker.ShowDialog($script:ui.Form) -eq 'OK' -and $script:pickerList.SelectedItems.Count) {
                        $script:ui.Voice.Text = $script:pickerList.SelectedItems[0].SubItems[3].Text
                    }
                    $picker.Dispose()
                }
            }
            catch { Show-Failure $_.Exception.Message }
        })

    $script:ui.Play.Add_Click({
            try { (New-Object Media.SoundPlayer $script:lastWav).Play() }
            catch { Show-Failure $_.Exception.Message }
        })

    $script:ui.Key.Add_Click({
            try {
                $service = $script:Providers[[string]$script:ui.Provider.SelectedItem].KeyService
                $cred = Get-Credential -UserName $service -Message "Paste the $service API key into the Password box."
                if ($cred -and $cred.Password.Length) {
                    Save-ApiKey -Service $service -Key $cred.Password
                    $script:ui.Status.Text = "$service key saved (encrypted for this Windows user)"
                }
            }
            catch { Show-Failure $_.Exception.Message }
        })

    $script:ui.Load.Add_Click({
            $dialog = New-Object Windows.Forms.OpenFileDialog
            $dialog.Filter = 'Prompt Files (*.prompt.json)|*.prompt.json'
            if ($dialog.ShowDialog() -ne 'OK') { return }
            try {
                $p = Get-Content -LiteralPath $dialog.FileName -Raw -Encoding UTF8 | ConvertFrom-Json
                if (-not $script:Providers.Contains([string]$p.Provider)) { throw "Unknown provider '$($p.Provider)'." }
                $script:ui.Provider.SelectedItem = $p.Provider
                $script:ui.Voice.Text = $p.Voice
                if ($p.Engine) { $script:ui.Engine.SelectedItem = $p.Engine }
                $script:ui.Region.Text = $p.Region
                $script:ui.Rate.SelectedItem = [string]$p.SampleRate
                # Prompt files from v1.1 have no speed, language, or volume setting.
                $script:ui.Speed.Value = [decimal]1
                if ($p.Speed) { $script:ui.Speed.Value = [decimal]$p.Speed }
                $script:ui.Language.Text = $p.Language
                $script:ui.Normalize.Checked = [bool]$p.Normalize
                $script:ui.Name.Text = $p.Name
                $script:ui.Text.Text = $p.Text
                $script:ui.Folder.Text = Split-Path -Parent $dialog.FileName
            }
            catch { Show-Failure $_.Exception.Message }
        })

    $form.Add_FormClosing({
            param($source, $e)
            if ($script:job) {
                $e.Cancel = $true
                $script:ui.Status.Text = 'Still working. Click Cancel, or wait, then close.'
                return
            }
            try {
                $request = Get-FormRequest
                $script:voices[$script:lastProvider] = $script:ui.Voice.Text
                $script:engines[$script:lastProvider] = [string]$script:ui.Engine.SelectedItem
                $save = [ordered]@{ Provider = $request.Provider; Region = $script:ui.Region.Text
                    SampleRate = $request.SampleRate; Speed = $request.Speed; Language = $request.Language
                    Normalize = $request.Normalize; OutputFolder = $script:ui.Folder.Text }
                foreach ($name in $script:Providers.Keys) {
                    $save["${name}Voice"] = $script:voices[$name]
                    $save["${name}Engine"] = $script:engines[$name]
                }
                $save | ConvertTo-Json | Set-Content -LiteralPath $script:settingsFile -Encoding UTF8
            }
            catch {
                Write-TtsLog "Settings not saved: $($_.Exception.Message)"
                $null = Show-Message "Settings were not saved: $($_.Exception.Message)" 'OK' 'Warning'
            }
        })

    if ($Driver) {
        $script:driver = $Driver
        $script:driverTimer = New-Object Windows.Forms.Timer
        $script:driverTimer.Interval = 500
        $script:driverTimer.Add_Tick({ & $script:driver })
        $script:driverTimer.Start()
    }
    [void]$form.ShowDialog()
    if ($Driver) { $script:driverTimer.Stop() }
}
