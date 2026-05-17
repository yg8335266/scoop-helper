Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

try {
    Add-Type -TypeDefinition @"
using System.Runtime.InteropServices;

public static class DpiAwareness {
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();
}
"@
    [void][DpiAwareness]::SetProcessDPIAware()
}
catch {
}

[System.Windows.Forms.Application]::EnableVisualStyles()

$script:BaseDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$script:LogDir = Join-Path $script:BaseDir 'logs'
[void][System.IO.Directory]::CreateDirectory($script:LogDir)

$script:CurrentProcess = $null
$script:CurrentLogPath = $null
$script:CurrentLogPosition = 0
$script:OutputTimer = $null

$script:Commands = @(
    [pscustomobject]@{
        Name = '搜索软件'
        Command = 'scoop search {query}'
        Description = '按关键词搜索 Scoop 软件包。'
        Required = @('query')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '安装软件'
        Command = 'scoop install {app}'
        Description = '安装一个软件，例如 git、7zip、vscode。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '卸载软件'
        Command = 'scoop uninstall {app}'
        Description = '卸载指定软件。'
        Required = @('app')
        Confirm = $true
    },
    [pscustomobject]@{
        Name = '查看已安装'
        Command = 'scoop list'
        Description = '列出已经安装的软件。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '查看软件信息'
        Command = 'scoop info {app}'
        Description = '查看指定软件的版本、主页和安装信息。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '打开软件主页'
        Command = 'scoop home {app}'
        Description = '在浏览器中打开软件主页。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '检查可更新'
        Command = 'scoop status'
        Description = '检查哪些软件可以更新。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '更新 Scoop 自身'
        Command = 'scoop update'
        Description = '更新 Scoop 和 bucket 索引。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '更新指定软件'
        Command = 'scoop update {app}'
        Description = '更新一个指定软件。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '更新全部软件'
        Command = 'scoop update *'
        Description = '更新所有已经安装的软件。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '清理旧版本'
        Command = 'scoop cleanup *'
        Description = '删除所有软件的旧版本文件。'
        Required = @()
        Confirm = $true
    },
    [pscustomobject]@{
        Name = '清理下载缓存'
        Command = 'scoop cache rm *'
        Description = '删除 Scoop 下载缓存。'
        Required = @()
        Confirm = $true
    },
    [pscustomobject]@{
        Name = '自检'
        Command = 'scoop checkup'
        Description = '检查 Scoop 环境是否存在常见问题。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '列出 Bucket'
        Command = 'scoop bucket list'
        Description = '查看当前已经添加的 bucket。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '查看可用 Bucket'
        Command = 'scoop bucket known'
        Description = '查看 Scoop 官方知道的 bucket 名称。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '添加 Bucket'
        Command = 'scoop bucket add {bucket}'
        Description = '添加 bucket，例如 extras、versions、nerd-fonts。'
        Required = @('bucket')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '删除 Bucket'
        Command = 'scoop bucket rm {bucket}'
        Description = '删除指定 bucket。'
        Required = @('bucket')
        Confirm = $true
    },
    [pscustomobject]@{
        Name = '锁定软件版本'
        Command = 'scoop hold {app}'
        Description = '锁定指定软件，避免被自动更新。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '取消锁定版本'
        Command = 'scoop unhold {app}'
        Description = '取消指定软件的版本锁定。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Name = '切换软件版本'
        Command = 'scoop reset {app}'
        Description = '重置软件 shim，常用于切换版本后修复命令入口。'
        Required = @('app')
        Confirm = $false
    }
)

function Escape-Arg {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ''
    }

    if ($Value -match '^[A-Za-z0-9._:/@+\-=*]+$') {
        return $Value
    }

    return "'" + ($Value -replace "'", "''") + "'"
}

function New-CommandText {
    param(
        [pscustomobject]$CommandInfo,
        [hashtable]$Values
    )

    $text = $CommandInfo.Command
    foreach ($key in @('app', 'query', 'bucket')) {
        $replacement = ''
        if ($Values.ContainsKey($key)) {
            $replacement = Escape-Arg $Values[$key]
        }
        $text = $text.Replace("{$key}", $replacement)
    }

    return ($text -replace '\s+', ' ').Trim()
}

function Set-FieldState {
    param([pscustomobject]$CommandInfo)

    $required = @($CommandInfo.Required)
    $appText.Enabled = $required -contains 'app'
    $queryText.Enabled = $required -contains 'query'
    $bucketText.Enabled = $required -contains 'bucket'

    $descriptionText.Text = $CommandInfo.Description
}

function Update-Preview {
    if ($commandList.SelectedIndex -lt 0) {
        $previewText.Text = ''
        return
    }

    $values = @{
        app = $appText.Text.Trim()
        query = $queryText.Text.Trim()
        bucket = $bucketText.Text.Trim()
    }
    $previewText.Text = New-CommandText $script:Commands[$commandList.SelectedIndex] $values
}

function Append-Output {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) {
        return
    }

    $outputText.AppendText($Text + [Environment]::NewLine)
}

function Set-RunningState {
    param([bool]$IsRunning)

    $runButton.Enabled = -not $IsRunning
    $copyButton.Enabled = -not $IsRunning
    $statusLabel.Text = if ($IsRunning) { '正在执行...' } else { '就绪' }
}

function ConvertTo-PowerShellSingleQuotedString {
    param([string]$Value)

    return "'" + ($Value -replace "'", "''") + "'"
}

function New-RunLogPath {
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    return Join-Path $script:LogDir "scoop-helper-$timestamp.log"
}

function Read-NewLogText {
    if ([string]::IsNullOrWhiteSpace($script:CurrentLogPath) -or -not (Test-Path -LiteralPath $script:CurrentLogPath)) {
        return ''
    }

    $stream = $null
    try {
        $stream = [System.IO.File]::Open($script:CurrentLogPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        if ($script:CurrentLogPosition -gt $stream.Length) {
            $script:CurrentLogPosition = 0
        }

        [void]$stream.Seek($script:CurrentLogPosition, [System.IO.SeekOrigin]::Begin)
        $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true, 4096, $true)
        $text = $reader.ReadToEnd()
        $script:CurrentLogPosition = $stream.Position
        $reader.Dispose()
        return $text
    }
    catch {
        return ''
    }
    finally {
        if ($null -ne $stream) {
            $stream.Dispose()
        }
    }
}

function Flush-CommandOutput {
    $newText = Read-NewLogText
    if (-not [string]::IsNullOrEmpty($newText)) {
        $outputText.AppendText($newText)
        if (-not $newText.EndsWith([Environment]::NewLine)) {
            $outputText.AppendText([Environment]::NewLine)
        }
    }

    if ($null -ne $script:CurrentProcess -and $script:CurrentProcess.HasExited) {
        $exitCode = $script:CurrentProcess.ExitCode
        $script:CurrentProcess.Dispose()
        $script:CurrentProcess = $null
        $script:OutputTimer.Stop()
        Append-Output ''
        Append-Output "退出代码：$exitCode"
        Append-Output "日志文件：$script:CurrentLogPath"
        Set-RunningState $false
    }
}

function Start-ScoopCommand {
    param([string]$CommandText)

    if ($null -ne $script:CurrentProcess -and -not $script:CurrentProcess.HasExited) {
        Append-Output '已有命令正在执行。'
        return
    }

    $outputText.Clear()
    Append-Output "> $CommandText"
    $script:CurrentLogPath = New-RunLogPath
    $script:CurrentLogPosition = 0
    Set-Content -LiteralPath $script:CurrentLogPath -Value @(
        "时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        "命令：$CommandText"
        ''
    ) -Encoding UTF8
    Append-Output "日志文件：$script:CurrentLogPath"
    Append-Output ''
    Set-RunningState $true

    $logPathLiteral = ConvertTo-PowerShellSingleQuotedString $script:CurrentLogPath
$childScript = @"
`$ErrorActionPreference = 'Continue'
`$ProgressPreference = 'SilentlyContinue'
try {
    & {
        $CommandText
    } *>&1 | ForEach-Object {
        Add-Content -LiteralPath $logPathLiteral -Encoding UTF8 -Value (`$_ | Out-String).TrimEnd()
    }

    if (`$null -ne `$LASTEXITCODE) {
        exit `$LASTEXITCODE
    }

    exit 0
}
catch {
    Add-Content -LiteralPath $logPathLiteral -Encoding UTF8 -Value `$_.Exception.ToString()
    exit 1
}
"@
    $encodedCommand = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($childScript))

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encodedCommand"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $false
    $psi.RedirectStandardError = $false
    $psi.CreateNoWindow = $true

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $psi

    try {
        [void]$process.Start()
        $script:CurrentProcess = $process
        $script:OutputTimer.Start()
    }
    catch {
        Append-Output $_.Exception.Message
        Add-Content -LiteralPath $script:CurrentLogPath -Encoding UTF8 -Value $_.Exception.ToString()
        Set-RunningState $false
    }
}

$form = [System.Windows.Forms.Form]::new()
$form.Text = 'Scoop 命令助手'
$form.StartPosition = 'CenterScreen'
$form.AutoScaleMode = 'Dpi'
$form.Size = [System.Drawing.Size]::new(980, 680)
$form.MinimumSize = [System.Drawing.Size]::new(840, 560)
$form.Font = [System.Drawing.Font]::new('Microsoft YaHei UI', 10)

$mainLayout = [System.Windows.Forms.TableLayoutPanel]::new()
$mainLayout.Dock = 'Fill'
$mainLayout.ColumnCount = 2
$mainLayout.RowCount = 1
$mainLayout.Padding = [System.Windows.Forms.Padding]::new(12)
$mainLayout.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Absolute, 260))
$mainLayout.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, 100))
$form.Controls.Add($mainLayout)

$commandList = [System.Windows.Forms.ListBox]::new()
$commandList.Dock = 'Fill'
$commandList.IntegralHeight = $false
foreach ($command in $script:Commands) {
    [void]$commandList.Items.Add($command.Name)
}
$mainLayout.Controls.Add($commandList, 0, 0)

$rightLayout = [System.Windows.Forms.TableLayoutPanel]::new()
$rightLayout.Dock = 'Fill'
$rightLayout.ColumnCount = 2
$rightLayout.RowCount = 9
$rightLayout.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Absolute, 90))
$rightLayout.ColumnStyles.Add([System.Windows.Forms.ColumnStyle]::new([System.Windows.Forms.SizeType]::Percent, 100))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 52))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 52))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 52))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 70))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 58))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 48))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Percent, 100))
$rightLayout.RowStyles.Add([System.Windows.Forms.RowStyle]::new([System.Windows.Forms.SizeType]::Absolute, 34))
$mainLayout.Controls.Add($rightLayout, 1, 0)

function New-Label {
    param([string]$Text)
    $label = [System.Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.TextAlign = 'MiddleLeft'
    $label.Dock = 'Fill'
    return $label
}

$appText = [System.Windows.Forms.TextBox]::new()
$appText.Dock = 'Fill'
$appText.Margin = [System.Windows.Forms.Padding]::new(0, 10, 0, 0)

$queryText = [System.Windows.Forms.TextBox]::new()
$queryText.Dock = 'Fill'
$queryText.Margin = [System.Windows.Forms.Padding]::new(0, 10, 0, 0)

$bucketText = [System.Windows.Forms.TextBox]::new()
$bucketText.Dock = 'Fill'
$bucketText.Margin = [System.Windows.Forms.Padding]::new(0, 10, 0, 0)

$descriptionText = [System.Windows.Forms.TextBox]::new()
$descriptionText.Dock = 'Fill'
$descriptionText.Multiline = $true
$descriptionText.ReadOnly = $true
$descriptionText.BorderStyle = 'FixedSingle'

$previewText = [System.Windows.Forms.TextBox]::new()
$previewText.Dock = 'Fill'
$previewText.ReadOnly = $true
$previewText.BorderStyle = 'FixedSingle'

$buttonPanel = [System.Windows.Forms.FlowLayoutPanel]::new()
$buttonPanel.Dock = 'Fill'
$buttonPanel.FlowDirection = 'LeftToRight'

$runButton = [System.Windows.Forms.Button]::new()
$runButton.Text = '执行'
$runButton.Width = 110
$runButton.Height = 34

$copyButton = [System.Windows.Forms.Button]::new()
$copyButton.Text = '复制命令'
$copyButton.Width = 110
$copyButton.Height = 34

$clearButton = [System.Windows.Forms.Button]::new()
$clearButton.Text = '清空输出'
$clearButton.Width = 110
$clearButton.Height = 34

[void]$buttonPanel.Controls.Add($runButton)
[void]$buttonPanel.Controls.Add($copyButton)
[void]$buttonPanel.Controls.Add($clearButton)

$outputText = [System.Windows.Forms.TextBox]::new()
$outputText.Dock = 'Fill'
$outputText.Multiline = $true
$outputText.ScrollBars = 'Both'
$outputText.ReadOnly = $true
$outputText.Font = [System.Drawing.Font]::new('Consolas', 10)
$outputText.WordWrap = $false

$statusLabel = [System.Windows.Forms.Label]::new()
$statusLabel.Dock = 'Fill'
$statusLabel.TextAlign = 'MiddleLeft'
$statusLabel.Text = '就绪'

$script:OutputTimer = [System.Windows.Forms.Timer]::new()
$script:OutputTimer.Interval = 300
[void]$script:OutputTimer.add_Tick({
    Flush-CommandOutput
})

$rightLayout.Controls.Add((New-Label '软件名'), 0, 0)
$rightLayout.Controls.Add($appText, 1, 0)
$rightLayout.Controls.Add((New-Label '关键词'), 0, 1)
$rightLayout.Controls.Add($queryText, 1, 1)
$rightLayout.Controls.Add((New-Label 'Bucket'), 0, 2)
$rightLayout.Controls.Add($bucketText, 1, 2)
$rightLayout.Controls.Add((New-Label '说明'), 0, 3)
$rightLayout.Controls.Add($descriptionText, 1, 3)
$rightLayout.Controls.Add((New-Label '将执行'), 0, 4)
$rightLayout.Controls.Add($previewText, 1, 4)
$rightLayout.Controls.Add($buttonPanel, 1, 5)
$rightLayout.Controls.Add($outputText, 0, 6)
$rightLayout.SetColumnSpan($outputText, 2)
$rightLayout.Controls.Add($statusLabel, 0, 7)
$rightLayout.SetColumnSpan($statusLabel, 2)

$commandList.add_SelectedIndexChanged({
    if ($commandList.SelectedIndex -ge 0) {
        Set-FieldState $script:Commands[$commandList.SelectedIndex]
        Update-Preview
    }
})

$appText.add_TextChanged({ Update-Preview })
$queryText.add_TextChanged({ Update-Preview })
$bucketText.add_TextChanged({ Update-Preview })

$copyButton.add_Click({
    Update-Preview
    if (-not [string]::IsNullOrWhiteSpace($previewText.Text)) {
        [System.Windows.Forms.Clipboard]::SetText($previewText.Text)
        $statusLabel.Text = '命令已复制'
    }
})

$clearButton.add_Click({
    $outputText.Clear()
})

$runButton.add_Click({
    if ($commandList.SelectedIndex -lt 0) {
        [void][System.Windows.Forms.MessageBox]::Show('请先选择一个命令。', '提示', 'OK', 'Information')
        return
    }

    $commandInfo = $script:Commands[$commandList.SelectedIndex]
    foreach ($field in @($commandInfo.Required)) {
        $control = switch ($field) {
            'app' { $appText }
            'query' { $queryText }
            'bucket' { $bucketText }
        }
        if ([string]::IsNullOrWhiteSpace($control.Text)) {
            [void][System.Windows.Forms.MessageBox]::Show("请填写 $field。", '缺少参数', 'OK', 'Warning')
            return
        }
    }

    Update-Preview
    $commandText = $previewText.Text
    if ($commandInfo.Confirm) {
        $result = [System.Windows.Forms.MessageBox]::Show("确认执行？`n`n$commandText", '确认命令', 'YesNo', 'Warning')
        if ($result -ne 'Yes') {
            return
        }
    }

    Start-ScoopCommand $commandText
})

$form.add_Shown({
    $commandList.SelectedIndex = 0
    $appText.Focus()
})

$form.add_FormClosing({
    if ($null -ne $script:CurrentProcess -and -not $script:CurrentProcess.HasExited) {
        try {
            $script:CurrentProcess.Kill()
        }
        catch {
        }
    }

    if ($null -ne $script:OutputTimer) {
        $script:OutputTimer.Stop()
        $script:OutputTimer.Dispose()
    }
})

[void][System.Windows.Forms.Application]::Run($form)
