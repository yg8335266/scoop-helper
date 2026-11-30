Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class Win11Dwm {
    [DllImport("dwmapi.dll", PreserveSig = true)]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessage(IntPtr hWnd, int Msg, IntPtr wParam, IntPtr lParam);
}
'@
    [void][Win11Dwm]::SetCurrentProcessExplicitAppUserModelID('ScoopHelper.DesktopApp')
}
catch {
}

$script:BaseDir = if (-not [string]::IsNullOrWhiteSpace($env:SCOOP_HELPER_BASE_DIR)) {
    $env:SCOOP_HELPER_BASE_DIR
} elseif ($PSScriptRoot) {
    $PSScriptRoot
} else {
    Split-Path -Parent $MyInvocation.MyCommand.Path
}
$script:LogDir = Join-Path $script:BaseDir 'logs'
[void][System.IO.Directory]::CreateDirectory($script:LogDir)

$script:CurrentProcess = $null
$script:CurrentLogPath = $null
$script:CurrentLogPosition = 0
$script:OutputTimer = $null
$script:SelectedCommand = $null
$script:PendingShortcutApps = @()
$script:NavButtons = New-Object System.Collections.Generic.List[System.Windows.Controls.Button]

$script:Commands = @(
    [pscustomobject]@{
        Category = '软件管理'
        Name = '搜索软件'
        Command = 'scoop search {query}'
        Description = '按关键词搜索可用 Scoop 软件包。'
        Required = @('query')
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '软件管理'
        Name = '安装软件'
        Command = 'scoop install {app}'
        Description = '安装一个或多个软件，例如 git 7zip vscode（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '软件管理'
        Name = '卸载软件'
        Command = 'scoop uninstall {app}'
        Description = '卸载指定软件（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        Confirm = $true
    },
    [pscustomobject]@{
        Category = '软件管理'
        Name = '查看已安装'
        Command = 'scoop list'
        Description = '列出当前已安装的所有软件及版本。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '软件管理'
        Name = '查看软件信息'
        Command = 'scoop info {app}'
        Description = '查看指定软件的版本、主页、安装路径与依赖信息。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '软件管理'
        Name = '打开软件主页'
        Command = 'scoop home {app}'
        Description = '在默认浏览器中打开软件官方主页。'
        Required = @('app')
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '软件管理'
        Name = '创建桌面快捷方式'
        Command = '创建桌面快捷方式: {app}'
        Description = '为已安装的软件自动查找主程序并在桌面创建快捷方式（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        LocalAction = 'CreateShortcut'
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '检查可更新'
        Command = 'scoop status'
        Description = '检查已安装软件中哪些有新版本可用。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '更新 Scoop 自身'
        Command = 'scoop update'
        Description = '更新 Scoop 核心及所有已添加的 bucket 索引。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '更新指定软件'
        Command = 'scoop update {app}'
        Description = '更新一个或多个指定软件（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '更新全部软件'
        Command = 'scoop update *'
        Description = '一键更新所有已经安装的软件到最新版本。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '清理旧版本'
        Command = 'scoop cleanup *'
        Description = '删除所有软件保留的旧版本目录，释放磁盘空间。'
        Required = @()
        Confirm = $true
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '清理下载缓存'
        Command = 'scoop cache rm *'
        Description = '删除 Scoop 缓存的安装包文件。'
        Required = @()
        Confirm = $true
    },
    [pscustomobject]@{
        Category = '更新与维护'
        Name = '环境自检'
        Command = 'scoop checkup'
        Description = '检查当前 Scoop 运行环境是否存在常见问题。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = 'Bucket 管理'
        Name = '列出 Bucket'
        Command = 'scoop bucket list'
        Description = '查看当前已经添加的所有软件源（bucket）。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = 'Bucket 管理'
        Name = '查看可用 Bucket'
        Command = 'scoop bucket known'
        Description = '查看 Scoop 官方收录的常用 bucket 列表。'
        Required = @()
        Confirm = $false
    },
    [pscustomobject]@{
        Category = 'Bucket 管理'
        Name = '添加 Bucket'
        Command = 'scoop bucket add {bucket} {repo}'
        Description = '添加官方 bucket（如 extras）或第三方源（填写仓库地址，或直接粘贴 "scoop bucket add 名称 仓库地址"）。'
        Required = @('bucket')
        Optional = @('repo')
        Confirm = $false
    },
    [pscustomobject]@{
        Category = 'Bucket 管理'
        Name = '删除 Bucket'
        Command = 'scoop bucket rm {bucket}'
        Description = '移除指定的 bucket 软件源。'
        Required = @('bucket')
        Confirm = $true
    },
    [pscustomobject]@{
        Category = '版本控制'
        Name = '锁定软件版本'
        Command = 'scoop hold {app}'
        Description = '锁定指定软件，防止在更新全部时被自动升级（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '版本控制'
        Name = '取消锁定版本'
        Command = 'scoop unhold {app}'
        Description = '解除指定软件的版本锁定（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '版本控制'
        Name = '切换/重置版本'
        Command = 'scoop reset {app}'
        Description = '重置软件 shim 入口，常用于切换版本后修复命令指向（多个用空格分隔）。'
        Required = @('app')
        MultiApp = $true
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '备份与迁移'
        Name = '导出软件清单'
        Command = 'scoop export -c'
        Description = '将当前已安装的软件、Bucket（以及可选 Scoop 配置）导出为 scoopfile.json，方便在新电脑一键恢复。'
        Required = @()
        LocalAction = 'ExportScoopfile'
        Confirm = $false
    },
    [pscustomobject]@{
        Category = '备份与迁移'
        Name = '导入软件清单'
        Command = 'scoop import {file}'
        Description = '从导出的 scoopfile.json 本地文件或远程 URL 一键还原所有 Bucket 与软件。'
        Required = @('file')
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

function Strip-MatchingCommandPrefix {
    param(
        [string]$Value,
        [string]$CommandTemplate
    )

    $trimmed = $Value.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        return ''
    }

    $trimmed = $trimmed -replace '^[>$]\s*', ''

    $prefix = ($CommandTemplate -replace '\s*\{[^}]+\}.*$', '').Trim()
    if (-not [string]::IsNullOrWhiteSpace($prefix)) {
        $escapedPrefix = [regex]::Escape($prefix) -replace '\\ ', '\s+'
        if ($trimmed -match "^(?i)$escapedPrefix(?:\s+(.*))?$") {
            if ($null -ne $Matches[1]) {
                return $Matches[1].Trim()
            }
            return ''
        }
    }

    return $trimmed
}

function Split-TokenList {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return @()
    }

    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($Value, '"([^"]*)"|''([^'']*)''|(\S+)')) {
        if ($m.Groups[1].Success) {
            $tokens.Add($m.Groups[1].Value)
        }
        elseif ($m.Groups[2].Success) {
            $tokens.Add($m.Groups[2].Value)
        }
        elseif ($m.Groups[3].Success) {
            $tokens.Add($m.Groups[3].Value)
        }
    }
    return $tokens.ToArray()
}

function Get-NormalizedValues {
    param(
        [pscustomobject]$CommandInfo,
        [hashtable]$RawValues
    )

    $app = if ($RawValues.ContainsKey('app')) { [string]$RawValues['app'] } else { '' }
    $query = if ($RawValues.ContainsKey('query')) { [string]$RawValues['query'] } else { '' }
    $bucket = if ($RawValues.ContainsKey('bucket')) { [string]$RawValues['bucket'] } else { '' }
    $repo = if ($RawValues.ContainsKey('repo')) { [string]$RawValues['repo'] } else { '' }
    $file = if ($RawValues.ContainsKey('file')) { [string]$RawValues['file'] } else { '' }

    if ($CommandInfo.Required -contains 'app') {
        $app = Strip-MatchingCommandPrefix $app $CommandInfo.Command
    }
    if ($CommandInfo.Required -contains 'query') {
        $query = Strip-MatchingCommandPrefix $query $CommandInfo.Command
    }
    if ($CommandInfo.Required -contains 'file') {
        $file = Strip-MatchingCommandPrefix $file $CommandInfo.Command
        if ($file -match '^"(.*)"$' -or $file -match "^'(.*)'$") {
            $file = $Matches[1].Trim()
        }
    }
    if ($CommandInfo.Required -contains 'bucket') {
        $bucket = Strip-MatchingCommandPrefix $bucket $CommandInfo.Command
        $repo = $repo.Trim()

        if (($CommandInfo.Command -like '* {repo}*') -and [string]::IsNullOrWhiteSpace($repo)) {
            $bucketTokens = @(Split-TokenList $bucket)
            if ($bucketTokens.Count -ge 2) {
                $bucket = $bucketTokens[0]
                $repo = $bucketTokens[1]
            }
        }
    }

    return @{
        app = $app
        query = $query
        bucket = $bucket
        repo = $repo
        file = $file
    }
}

function New-CommandText {
    param(
        [pscustomobject]$CommandInfo,
        [hashtable]$Values
    )

    $normalized = Get-NormalizedValues $CommandInfo $Values
    $text = $CommandInfo.Command

    foreach ($key in @('app', 'query', 'bucket', 'repo', 'file')) {
        $replacement = ''
        $val = $normalized[$key]
        if (-not [string]::IsNullOrWhiteSpace($val)) {
            if ($key -eq 'app' -and $CommandInfo.PSObject.Properties['MultiApp'] -and $CommandInfo.MultiApp) {
                $tokens = @(Split-TokenList $val)
                $escapedTokens = foreach ($t in $tokens) { Escape-Arg $t }
                $replacement = ($escapedTokens -join ' ')
            }
            else {
                $replacement = Escape-Arg $val
            }
        }
        $text = $text.Replace("{$key}", $replacement)
    }

    return ($text -replace '\s+', ' ').Trim()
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

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Scoop 助手"
        Width="1080" Height="740"
        MinWidth="900" MinHeight="620"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        BorderThickness="0"
        Background="#F4F6F9"
        FontFamily="Microsoft YaHei UI"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">
    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="38"
                      ResizeBorderThickness="6"
                      GlassFrameThickness="0"
                      CornerRadius="0"
                      UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>
    <Window.Resources>
        <Style x:Key="DarkScrollBarThumbStyle" TargetType="Thumb">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="IsTabStop" Value="False"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Thumb">
                        <Border x:Name="ThumbBd" Background="#3B475E" CornerRadius="3" Margin="1"/>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="ThumbBd" Property="Background" Value="#526280"/>
                            </Trigger>
                            <Trigger Property="IsDragging" Value="True">
                                <Setter TargetName="ThumbBd" Property="Background" Value="#64748B"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DarkScrollBarStyle" TargetType="ScrollBar">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Width" Value="8"/>
            <Setter Property="MinWidth" Value="8"/>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="MinWidth" Value="0"/>
                    <Setter Property="Height" Value="8"/>
                    <Setter Property="MinHeight" Value="8"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="Transparent">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.DecreaseRepeatButton>
                                            <RepeatButton Command="ScrollBar.PageLeftCommand" Opacity="0" Focusable="False"/>
                                        </Track.DecreaseRepeatButton>
                                        <Track.Thumb>
                                            <Thumb Style="{StaticResource DarkScrollBarThumbStyle}"/>
                                        </Track.Thumb>
                                        <Track.IncreaseRepeatButton>
                                            <RepeatButton Command="ScrollBar.PageRightCommand" Opacity="0" Focusable="False"/>
                                        </Track.IncreaseRepeatButton>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
                <Trigger Property="Orientation" Value="Vertical">
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="Transparent">
                                    <Track x:Name="PART_Track" IsDirectionReversed="True">
                                        <Track.DecreaseRepeatButton>
                                            <RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/>
                                        </Track.DecreaseRepeatButton>
                                        <Track.Thumb>
                                            <Thumb Style="{StaticResource DarkScrollBarThumbStyle}"/>
                                        </Track.Thumb>
                                        <Track.IncreaseRepeatButton>
                                            <RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/>
                                        </Track.IncreaseRepeatButton>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="TitleBarButtonStyle" TargetType="Button">
            <Setter Property="Width" Value="42"/>
            <Setter Property="Height" Value="38"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#475569"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#E2E8F0"/>
                                <Setter Property="Foreground" Value="#0F172A"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="CloseButtonStyle" TargetType="Button" BasedOn="{StaticResource TitleBarButtonStyle}">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#EF4444"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SidebarNavButtonStyle" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#CBD5E1"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="12,6.5"/>
            <Setter Property="Margin" Value="8,1,8,1"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="4"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="AccentBar" Width="3" Height="14" CornerRadius="1.5" Background="Transparent" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                <ContentPresenter Grid.Column="1" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#293244"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="Selected">
                                <Setter TargetName="Bd" Property="Background" Value="#2563EB"/>
                                <Setter TargetName="AccentBar" Property="Background" Value="#93C5FD"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                                <Setter Property="FontWeight" Value="SemiBold"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PrimaryButtonStyle" TargetType="Button">
            <Setter Property="Background" Value="#2563EB"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="18,8"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1D4ED8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="#93C5FD"/>
                                <Setter Property="Cursor" Value="Arrow"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DangerButtonStyle" TargetType="Button">
            <Setter Property="Background" Value="#DC2626"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="14,8"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#B91C1C"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="#E2E8F0"/>
                                <Setter Property="Foreground" Value="#94A3B8"/>
                                <Setter Property="Cursor" Value="Arrow"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SecondaryButtonStyle" TargetType="Button">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#334155"/>
            <Setter Property="BorderBrush" Value="#CBD5E1"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,7"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#F1F5F9"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#94A3B8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="#F8FAFC"/>
                                <Setter Property="Foreground" Value="#94A3B8"/>
                                <Setter Property="Cursor" Value="Arrow"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ModernInputStyle" TargetType="TextBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#0F172A"/>
            <Setter Property="BorderBrush" Value="#CBD5E1"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6">
                            <ScrollViewer x:Name="PART_ContentHost" Margin="2,0" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#2563EB"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid x:Name="RootGrid">
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="250"/>
            <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>

        <!-- Left Sidebar -->
        <Border Grid.Column="0" Background="#1E2430">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <!-- Brand Header -->
                <StackPanel Grid.Row="0" Margin="18,16,18,12">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Width="28" Height="28" CornerRadius="7" Background="#2563EB" Margin="0,0,10,0">
                            <TextBlock Text="S" Foreground="#FFFFFF" FontWeight="Bold" FontSize="15" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="Scoop 助手" Foreground="#F8FAFC" FontSize="16" FontWeight="Bold"/>
                            <TextBlock Text="Windows 软件包管理面板" Foreground="#94A3B8" FontSize="11"/>
                        </StackPanel>
                    </StackPanel>
                </StackPanel>

                <!-- Sidebar Filter -->
                <Border Grid.Row="1" Margin="12,0,12,10" Background="#293244" CornerRadius="6" BorderBrush="#334155" BorderThickness="1">
                    <Grid>
                        <TextBox x:Name="SidebarFilterBox" Background="Transparent" Foreground="#F1F5F9" CaretBrush="#F1F5F9" BorderThickness="0" Padding="10,6" FontSize="12"/>
                        <TextBlock x:Name="SidebarFilterHint" Text="筛选命令..." Foreground="#64748B" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                    </Grid>
                </Border>

                <!-- Navigation List -->
                <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,2,0">
                    <ScrollViewer.Resources>
                        <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                    </ScrollViewer.Resources>
                    <StackPanel x:Name="NavContainer" Margin="0,0,0,12"/>
                </ScrollViewer>

                <!-- Sidebar Footer -->
                <Border Grid.Row="3" BorderBrush="#2D3748" BorderThickness="0,1,0,0" Padding="14,10">
                    <TextBlock x:Name="SidebarFooterText" Text="共 20 项常用操作" Foreground="#64748B" FontSize="11"/>
                </Border>
            </Grid>
        </Border>

        <!-- Right Column: Custom TitleBar + Main Content -->
        <Grid Grid.Column="1">
            <Grid.RowDefinitions>
                <RowDefinition Height="38"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- Integrated Caption Bar -->
            <Grid Grid.Row="0" Background="Transparent">
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
                    <Button x:Name="MinButton" Width="46" Style="{StaticResource TitleBarButtonStyle}" ToolTip="最小化">
                        <Path Data="M 0,5 L 10,5" Width="10" Height="10" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.1" SnapsToDevicePixels="True"/>
                    </Button>
                    <Button x:Name="MaxButton" Width="46" Style="{StaticResource TitleBarButtonStyle}" ToolTip="最大化 / 还原">
                        <Path x:Name="MaxButtonIcon" Data="M 0.5,0.5 L 9.5,0.5 L 9.5,9.5 L 0.5,9.5 Z" Width="10" Height="10" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.1" SnapsToDevicePixels="True"/>
                    </Button>
                    <Button x:Name="CloseButton" Width="46" Style="{StaticResource CloseButtonStyle}" ToolTip="关闭">
                        <Path Data="M 0.5,0.5 L 9.5,9.5 M 9.5,0.5 L 0.5,9.5" Width="10" Height="10" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.1" SnapsToDevicePixels="True"/>
                    </Button>
                </StackPanel>
            </Grid>

            <!-- Right Main Content -->
            <Grid Grid.Row="1" Margin="18,4,18,12">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Command Config Card -->
            <Border Grid.Row="0" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="10" Padding="20,16" Margin="0,0,0,14">
                <StackPanel>
                    <!-- Header -->
                    <Grid Margin="0,0,0,6">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock x:Name="CommandTitleText" Text="搜索软件" FontSize="19" FontWeight="Bold" Foreground="#0F172A" VerticalAlignment="Center"/>
                            <Border x:Name="CategoryBadge" Background="#EFF6FF" CornerRadius="4" Padding="8,3" Margin="10,0,0,0" VerticalAlignment="Center">
                                <TextBlock x:Name="CategoryBadgeText" Text="软件管理" Foreground="#1D4ED8" FontSize="11" FontWeight="SemiBold"/>
                            </Border>
                            <Border x:Name="DangerBadge" Background="#FEF3C7" CornerRadius="4" Padding="8,3" Margin="8,0,0,0" VerticalAlignment="Center" Visibility="Collapsed">
                                <TextBlock Text="需确认操作" Foreground="#B45309" FontSize="11" FontWeight="SemiBold"/>
                            </Border>
                        </StackPanel>
                    </Grid>

                    <TextBlock x:Name="DescriptionText" Text="按关键词搜索可用 Scoop 软件包。" Foreground="#475569" FontSize="12.5" TextWrapping="Wrap" Margin="0,0,0,14"/>

                    <!-- Dynamic Parameter Fields -->
                    <StackPanel x:Name="ParamsPanel" Margin="0,0,0,12">
                        <!-- App Field -->
                        <Grid x:Name="AppRow" Margin="0,0,0,8" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="软件名称" Foreground="#334155" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Grid Grid.Column="1">
                                <TextBox x:Name="AppTextBox" Style="{StaticResource ModernInputStyle}"/>
                                <TextBlock x:Name="AppHint" Text="例如：git 7zip vscode（多个可用空格分隔，或直接粘贴 scoop 命令）" Foreground="#94A3B8" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                        </Grid>

                        <!-- Query Field -->
                        <Grid x:Name="QueryRow" Margin="0,0,0,8" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="搜索关键词" Foreground="#334155" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Grid Grid.Column="1">
                                <TextBox x:Name="QueryTextBox" Style="{StaticResource ModernInputStyle}"/>
                                <TextBlock x:Name="QueryHint" Text="输入软件名或关键词，例如：python、ffmpeg" Foreground="#94A3B8" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                        </Grid>

                        <!-- Bucket Field -->
                        <Grid x:Name="BucketRow" Margin="0,0,0,8" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="Bucket 名称" Foreground="#334155" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Grid Grid.Column="1">
                                <TextBox x:Name="BucketTextBox" Style="{StaticResource ModernInputStyle}"/>
                                <TextBlock x:Name="BucketHint" Text="例如：extras，或直接粘贴 scoop bucket add 名称 仓库地址" Foreground="#94A3B8" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                        </Grid>

                        <!-- Repo Field -->
                        <Grid x:Name="RepoRow" Margin="0,0,0,8" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="仓库地址" Foreground="#334155" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Grid Grid.Column="1">
                                <TextBox x:Name="RepoTextBox" Style="{StaticResource ModernInputStyle}"/>
                                <TextBlock x:Name="RepoHint" Text="可选：第三方 bucket 的 Git 仓库 URL（官方 bucket 留空即可）" Foreground="#94A3B8" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                        </Grid>

                        <!-- File / URL Field (for Import) -->
                        <Grid x:Name="FileRow" Margin="0,0,0,8" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="清单路径" Foreground="#334155" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Grid Grid.Column="1">
                                <TextBox x:Name="FileTextBox" Style="{StaticResource ModernInputStyle}"/>
                                <TextBlock x:Name="FileHint" Text="选择本地 scoopfile.json 或粘贴远程 URL" Foreground="#94A3B8" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                            <Button x:Name="BrowseFileButton" Grid.Column="2" Content="浏览..." Style="{StaticResource SecondaryButtonStyle}" Padding="12,7" Margin="8,0,0,0"/>
                        </Grid>

                        <!-- Export Config Option -->
                        <Grid x:Name="ExportConfigRow" Margin="0,2,0,4" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <CheckBox x:Name="ExportConfigCheckBox" Grid.Column="1" Content="同时导出 Scoop 配置 (-c)" IsChecked="True" Foreground="#334155" FontSize="12.5" VerticalAlignment="Center" Cursor="Hand"/>
                        </Grid>

                        <!-- Desktop Shortcut Option (for Install) -->
                        <Grid x:Name="DesktopShortcutRow" Margin="0,2,0,4" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <CheckBox x:Name="DesktopShortcutCheckBox" Grid.Column="1" Content="安装成功后自动创建桌面快捷方式" IsChecked="True" Foreground="#334155" FontSize="12.5" VerticalAlignment="Center" Cursor="Hand"/>
                        </Grid>
                    </StackPanel>

                    <!-- Preview Pill -->
                    <Border Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="6" Padding="10,6" Margin="0,0,0,14">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <Border Background="#E2E8F0" CornerRadius="4" Padding="6,2" Margin="0,0,10,0" VerticalAlignment="Center">
                                <TextBlock Text="将执行" Foreground="#475569" FontSize="11" FontWeight="SemiBold"/>
                            </Border>
                            <TextBox x:Name="PreviewTextBox" Grid.Column="1" IsReadOnly="True" Background="Transparent" BorderThickness="0" Foreground="#0F172A" FontFamily="Consolas" FontSize="12.5" VerticalAlignment="Center"/>
                            <Button x:Name="CopyButton" Grid.Column="2" Content="复制命令" Style="{StaticResource SecondaryButtonStyle}" Padding="10,4" FontSize="12" Margin="8,0,0,0"/>
                        </Grid>
                    </Border>

                    <!-- Action Buttons -->
                    <StackPanel Orientation="Horizontal">
                        <Button x:Name="RunButton" Content="执行命令" Style="{StaticResource PrimaryButtonStyle}" Margin="0,0,10,0"/>
                        <Button x:Name="StopButton" Content="停止" Style="{StaticResource DangerButtonStyle}" IsEnabled="False" Margin="0,0,10,0"/>
                        <Button x:Name="ClearButton" Content="清空输出" Style="{StaticResource SecondaryButtonStyle}" Margin="0,0,10,0"/>
                        <Button x:Name="OpenLogButton" Content="打开日志" Style="{StaticResource SecondaryButtonStyle}"/>
                    </StackPanel>
                </StackPanel>
            </Border>

            <!-- Terminal Output Card -->
            <Border Grid.Row="1" Background="#0F172A" CornerRadius="10" BorderBrush="#1E293B" BorderThickness="1">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>

                    <!-- Terminal Title Bar -->
                    <Border Grid.Row="0" Background="#1E293B" CornerRadius="10,10,0,0" Padding="14,8">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="运行输出" Foreground="#E2E8F0" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                                <Ellipse x:Name="StatusDot" Width="8" Height="8" Fill="#22C55E" Margin="0,0,6,0" VerticalAlignment="Center"/>
                                <TextBlock x:Name="StatusText" Text="就绪" Foreground="#94A3B8" FontSize="12" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Grid>
                    </Border>

                    <!-- Terminal Text -->
                    <RichTextBox x:Name="OutputTextBox"
                                 Grid.Row="1"
                                 Margin="0,0,4,4"
                                 Background="Transparent"
                                 Foreground="#E2E8F0"
                                 BorderThickness="0"
                                 Padding="14,10,10,6"
                                 FontFamily="Consolas"
                                 FontSize="12.5"
                                 IsReadOnly="True"
                                 IsDocumentEnabled="False"
                                 VerticalScrollBarVisibility="Auto"
                                 HorizontalScrollBarVisibility="Auto">
                        <RichTextBox.Resources>
                            <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                            <Style TargetType="ScrollViewer">
                                <Setter Property="Template">
                                    <Setter.Value>
                                        <ControlTemplate TargetType="ScrollViewer">
                                            <Grid Background="{TemplateBinding Background}">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="Auto"/>
                                                </Grid.ColumnDefinitions>
                                                <Grid.RowDefinitions>
                                                    <RowDefinition Height="*"/>
                                                    <RowDefinition Height="Auto"/>
                                                </Grid.RowDefinitions>
                                                <ScrollContentPresenter x:Name="PART_ScrollContentPresenter"
                                                                        Grid.Column="0" Grid.Row="0"
                                                                        CanContentScroll="{TemplateBinding CanContentScroll}"
                                                                        ContentTemplate="{TemplateBinding ContentTemplate}"
                                                                        Content="{TemplateBinding Content}"
                                                                        Margin="{TemplateBinding Padding}"/>
                                                <ScrollBar x:Name="PART_VerticalScrollBar"
                                                           Grid.Column="1" Grid.Row="0"
                                                           AutomationProperties.AutomationId="VerticalScrollBar"
                                                           Cursor="Arrow"
                                                           Maximum="{TemplateBinding ScrollableHeight}"
                                                           Minimum="0"
                                                           Value="{Binding VerticalOffset, Mode=OneWay, RelativeSource={RelativeSource TemplatedParent}}"
                                                           ViewportSize="{TemplateBinding ViewportHeight}"
                                                           Visibility="{TemplateBinding ComputedVerticalScrollBarVisibility}"/>
                                                <ScrollBar x:Name="PART_HorizontalScrollBar"
                                                           Grid.Column="0" Grid.Row="1"
                                                           AutomationProperties.AutomationId="HorizontalScrollBar"
                                                           Cursor="Arrow"
                                                           Orientation="Horizontal"
                                                           Maximum="{TemplateBinding ScrollableWidth}"
                                                           Minimum="0"
                                                           Value="{Binding HorizontalOffset, Mode=OneWay, RelativeSource={RelativeSource TemplatedParent}}"
                                                           ViewportSize="{TemplateBinding ViewportWidth}"
                                                           Visibility="{TemplateBinding ComputedHorizontalScrollBarVisibility}"/>
                                            </Grid>
                                        </ControlTemplate>
                                    </Setter.Value>
                                </Setter>
                            </Style>
                            <Style TargetType="Paragraph">
                                <Setter Property="Margin" Value="0,1,0,1"/>
                                <Setter Property="LineHeight" Value="18"/>
                            </Style>
                        </RichTextBox.Resources>
                        <FlowDocument PageWidth="2400"/>
                    </RichTextBox>
                </Grid>
            </Border>

            <!-- Footer Status Bar -->
            <Grid Grid.Row="2" Margin="2,8,2,0">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="FooterLogText" Text="日志目录：logs" Foreground="#64748B" FontSize="11.5" TextTrimming="CharacterEllipsis"/>
                <TextBlock Text="按 Enter 可快速执行当前命令" Foreground="#94A3B8" FontSize="11.5" Grid.Column="1"/>
            </Grid>
            </Grid>
        </Grid>
    </Grid>
</Window>
'@

$reader = [System.Xml.XmlNodeReader]::new($xaml)
$window = [System.Windows.Markup.XamlReader]::Load($reader)

function New-AppIconBitmap {
    param([int]$Size = 256)

    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object System.Drawing.Bitmap($Size, $Size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.Clear([System.Drawing.Color]::Transparent)

    $pad = [Math]::Max(1, [int]($Size * 0.047))
    $rect = New-Object System.Drawing.Rectangle($pad, $pad, ($Size - 2 * $pad), ($Size - 2 * $pad))
    $radius = [Math]::Max(4, [int]($Size * 0.19))
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc($rect.X, $rect.Y, $radius, $radius, 180, 90)
    $path.AddArc($rect.Right - $radius, $rect.Y, $radius, $radius, 270, 90)
    $path.AddArc($rect.Right - $radius, $rect.Bottom - $radius, $radius, $radius, 0, 90)
    $path.AddArc($rect.X, $rect.Bottom - $radius, $radius, $radius, 90, 90)
    $path.CloseFigure()

    $brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(37, 99, 235))
    $g.FillPath($brush, $path)

    $fontSize = [Math]::Max(8, [int]($Size * 0.47))
    $font = New-Object System.Drawing.Font('Microsoft YaHei UI', $fontSize, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
    $g.DrawString('S', $font, [System.Drawing.Brushes]::White, [System.Drawing.RectangleF]::new(0, [float]($Size * 0.015), $Size, $Size), $sf)

    $sf.Dispose()
    $font.Dispose()
    $brush.Dispose()
    $path.Dispose()
    $g.Dispose()
    return $bmp
}

function New-AppIconSource {
    $bmp = New-AppIconBitmap 256
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $ms.Position = 0
    $frame = [System.Windows.Media.Imaging.BitmapFrame]::Create(
        $ms,
        [System.Windows.Media.Imaging.BitmapCreateOptions]::None,
        [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    )
    $ms.Dispose()
    $bmp.Dispose()
    return $frame
}

try {
    $window.Icon = New-AppIconSource
}
catch {
}

$window.Add_SourceInitialized({
    try {
        $hwnd = [System.Windows.Interop.WindowInteropHelper]::new($window).Handle
        if ($hwnd -ne [IntPtr]::Zero) {
            # DWMWA_WINDOW_CORNER_PREFERENCE (33) = DWMWCP_ROUND (2)
            $cornerPref = 2
            [void][Win11Dwm]::DwmSetWindowAttribute($hwnd, 33, [ref]$cornerPref, 4)

            $bmpBig = New-AppIconBitmap 64
            $hIconBig = $bmpBig.GetHicon()
            [void][Win11Dwm]::SendMessage($hwnd, 0x0080, [IntPtr]1, $hIconBig)
            $bmpBig.Dispose()

            $bmpSmall = New-AppIconBitmap 16
            $hIconSmall = $bmpSmall.GetHicon()
            [void][Win11Dwm]::SendMessage($hwnd, 0x0080, [IntPtr]0, $hIconSmall)
            $bmpSmall.Dispose()
        }
    }
    catch {
    }
})

$rootGrid = $window.FindName('RootGrid')
$minButton = $window.FindName('MinButton')
$maxButton = $window.FindName('MaxButton')
$maxButtonIcon = $window.FindName('MaxButtonIcon')
$closeButton = $window.FindName('CloseButton')

$minButton.Add_Click({
    $window.WindowState = [System.Windows.WindowState]::Minimized
})

$maxButton.Add_Click({
    if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) {
        $window.WindowState = [System.Windows.WindowState]::Normal
    }
    else {
        $window.WindowState = [System.Windows.WindowState]::Maximized
    }
})

$closeButton.Add_Click({
    $window.Close()
})

$window.Add_StateChanged({
    if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) {
        $rootGrid.Margin = [System.Windows.Thickness]::new(7)
        $maxButtonIcon.Data = [System.Windows.Media.Geometry]::Parse('M 2.5,2.5 L 2.5,0.5 L 9.5,0.5 L 9.5,7.5 L 7.5,7.5 M 0.5,2.5 L 7.5,2.5 L 7.5,9.5 L 0.5,9.5 Z')
    }
    else {
        $rootGrid.Margin = [System.Windows.Thickness]::new(0)
        $maxButtonIcon.Data = [System.Windows.Media.Geometry]::Parse('M 0.5,0.5 L 9.5,0.5 L 9.5,9.5 L 0.5,9.5 Z')
    }
})

$sidebarFilterBox = $window.FindName('SidebarFilterBox')
$sidebarFilterHint = $window.FindName('SidebarFilterHint')
$navContainer = $window.FindName('NavContainer')
$sidebarFooterText = $window.FindName('SidebarFooterText')

$commandTitleText = $window.FindName('CommandTitleText')
$categoryBadgeText = $window.FindName('CategoryBadgeText')
$dangerBadge = $window.FindName('DangerBadge')
$descriptionText = $window.FindName('DescriptionText')

$paramsPanel = $window.FindName('ParamsPanel')
$appRow = $window.FindName('AppRow')
$queryRow = $window.FindName('QueryRow')
$bucketRow = $window.FindName('BucketRow')
$repoRow = $window.FindName('RepoRow')
$fileRow = $window.FindName('FileRow')
$exportConfigRow = $window.FindName('ExportConfigRow')
$exportConfigCheckBox = $window.FindName('ExportConfigCheckBox')
$desktopShortcutRow = $window.FindName('DesktopShortcutRow')
$desktopShortcutCheckBox = $window.FindName('DesktopShortcutCheckBox')

$appTextBox = $window.FindName('AppTextBox')
$appHint = $window.FindName('AppHint')
$queryTextBox = $window.FindName('QueryTextBox')
$queryHint = $window.FindName('QueryHint')
$bucketTextBox = $window.FindName('BucketTextBox')
$bucketHint = $window.FindName('BucketHint')
$repoTextBox = $window.FindName('RepoTextBox')
$repoHint = $window.FindName('RepoHint')
$fileTextBox = $window.FindName('FileTextBox')
$fileHint = $window.FindName('FileHint')
$browseFileButton = $window.FindName('BrowseFileButton')

$previewTextBox = $window.FindName('PreviewTextBox')
$copyButton = $window.FindName('CopyButton')
$runButton = $window.FindName('RunButton')
$stopButton = $window.FindName('StopButton')
$clearButton = $window.FindName('ClearButton')
$openLogButton = $window.FindName('OpenLogButton')

$statusDot = $window.FindName('StatusDot')
$statusText = $window.FindName('StatusText')
$outputTextBox = $window.FindName('OutputTextBox')
$footerLogText = $window.FindName('FooterLogText')

$footerLogText.Text = "日志目录：$script:LogDir"

function Update-InputHints {
    $appHint.Visibility = if ([string]::IsNullOrEmpty($appTextBox.Text)) { 'Visible' } else { 'Collapsed' }
    $queryHint.Visibility = if ([string]::IsNullOrEmpty($queryTextBox.Text)) { 'Visible' } else { 'Collapsed' }
    $bucketHint.Visibility = if ([string]::IsNullOrEmpty($bucketTextBox.Text)) { 'Visible' } else { 'Collapsed' }
    $repoHint.Visibility = if ([string]::IsNullOrEmpty($repoTextBox.Text)) { 'Visible' } else { 'Collapsed' }
    $fileHint.Visibility = if ([string]::IsNullOrEmpty($fileTextBox.Text)) { 'Visible' } else { 'Collapsed' }
    $sidebarFilterHint.Visibility = if ([string]::IsNullOrEmpty($sidebarFilterBox.Text)) { 'Visible' } else { 'Collapsed' }
}

function Update-Preview {
    if ($null -eq $script:SelectedCommand) {
        $previewTextBox.Text = ''
        return
    }

    if ($script:SelectedCommand.PSObject.Properties['LocalAction'] -and $script:SelectedCommand.LocalAction -eq 'ExportScoopfile') {
        $previewTextBox.Text = if ($exportConfigCheckBox.IsChecked) { 'scoop export -c > scoopfile.json' } else { 'scoop export > scoopfile.json' }
        return
    }

    $values = @{
        app = $appTextBox.Text.Trim()
        query = $queryTextBox.Text.Trim()
        bucket = $bucketTextBox.Text.Trim()
        repo = $repoTextBox.Text.Trim()
        file = $fileTextBox.Text.Trim()
    }
    $previewTextBox.Text = New-CommandText $script:SelectedCommand $values
}

function Select-Command {
    param([pscustomobject]$CommandInfo)

    $script:SelectedCommand = $CommandInfo
    $commandTitleText.Text = $CommandInfo.Name
    $categoryBadgeText.Text = $CommandInfo.Category
    $dangerBadge.Visibility = if ($CommandInfo.Confirm) { 'Visible' } else { 'Collapsed' }
    $descriptionText.Text = $CommandInfo.Description

    $required = @($CommandInfo.Required)
    $optional = if ($CommandInfo.PSObject.Properties['Optional']) { @($CommandInfo.Optional) } else { @() }
    $allFields = $required + $optional

    $isInstall = ($CommandInfo.Name -eq '安装软件')
    $isExport = ($CommandInfo.PSObject.Properties['LocalAction'] -and $CommandInfo.LocalAction -eq 'ExportScoopfile')

    $appRow.Visibility = if ($allFields -contains 'app') { 'Visible' } else { 'Collapsed' }
    $queryRow.Visibility = if ($allFields -contains 'query') { 'Visible' } else { 'Collapsed' }
    $bucketRow.Visibility = if ($allFields -contains 'bucket') { 'Visible' } else { 'Collapsed' }
    $repoRow.Visibility = if ($allFields -contains 'repo') { 'Visible' } else { 'Collapsed' }
    $fileRow.Visibility = if ($allFields -contains 'file') { 'Visible' } else { 'Collapsed' }
    $exportConfigRow.Visibility = if ($isExport) { 'Visible' } else { 'Collapsed' }
    $desktopShortcutRow.Visibility = if ($isInstall) { 'Visible' } else { 'Collapsed' }
    $paramsPanel.Visibility = if ($allFields.Count -gt 0 -or $isInstall -or $isExport) { 'Visible' } else { 'Collapsed' }

    foreach ($btn in $script:NavButtons) {
        $btn.Tag = if ($btn.DataContext -eq $CommandInfo) { 'Selected' } else { $null }
    }

    Update-Preview

    if ($appRow.Visibility -eq 'Visible') { [void]$appTextBox.Focus() }
    elseif ($queryRow.Visibility -eq 'Visible') { [void]$queryTextBox.Focus() }
    elseif ($bucketRow.Visibility -eq 'Visible') { [void]$bucketTextBox.Focus() }
    elseif ($fileRow.Visibility -eq 'Visible') { [void]$fileTextBox.Focus() }
}

function Build-SidebarNav {
    param([string]$Filter = '')

    $navContainer.Children.Clear()
    $script:NavButtons.Clear()

    $keyword = $Filter.Trim()
    $matchedCount = 0
    $categories = $script:Commands | Select-Object -ExpandProperty Category -Unique

    foreach ($cat in $categories) {
        $items = @($script:Commands | Where-Object {
            $_.Category -eq $cat -and (
                [string]::IsNullOrWhiteSpace($keyword) -or
                $_.Name -like "*$keyword*" -or
                $_.Command -like "*$keyword*" -or
                $_.Description -like "*$keyword*"
            )
        })

        if ($items.Count -eq 0) {
            continue
        }

        $header = [System.Windows.Controls.TextBlock]::new()
        $header.Text = $cat
        $header.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#64748B')
        $header.FontSize = 11
        $header.FontWeight = [System.Windows.FontWeights]::Bold
        $header.Margin = [System.Windows.Thickness]::new(16, 12, 12, 4)
        [void]$navContainer.Children.Add($header)

        foreach ($cmd in $items) {
            $matchedCount++
            $btn = [System.Windows.Controls.Button]::new()
            $btn.Content = $cmd.Name
            $btn.DataContext = $cmd
            $btn.Style = $window.FindResource('SidebarNavButtonStyle')
            if ($cmd -eq $script:SelectedCommand) {
                $btn.Tag = 'Selected'
            }
            $btn.Add_Click({
                param($sender, $e)
                Select-Command $sender.DataContext
            })
            [void]$navContainer.Children.Add($btn)
            [void]$script:NavButtons.Add($btn)
        }
    }

    $sidebarFooterText.Text = if ([string]::IsNullOrWhiteSpace($keyword)) {
        "共 $($script:Commands.Count) 项常用操作"
    }
    else {
        "匹配 $matchedCount / $($script:Commands.Count) 项"
    }
}

$script:BrushConverter = [System.Windows.Media.BrushConverter]::new()
$script:OutBrushes = @{
    Command = $script:BrushConverter.ConvertFromString('#38BDF8')
    Meta    = $script:BrushConverter.ConvertFromString('#64748B')
    Success = $script:BrushConverter.ConvertFromString('#4ADE80')
    Warn    = $script:BrushConverter.ConvertFromString('#FBBF24')
    Error   = $script:BrushConverter.ConvertFromString('#F87171')
    Header  = $script:BrushConverter.ConvertFromString('#93C5FD')
    Divider = $script:BrushConverter.ConvertFromString('#475569')
    Default = $script:BrushConverter.ConvertFromString('#E2E8F0')
}

function Clear-Output {
    $outputTextBox.Document.Blocks.Clear()
}

function Append-Output {
    param([string]$Text)

    if ($null -eq $Text -or $Text -eq '') {
        return
    }

    $lines = $Text -split "\r?\n"
    foreach ($line in $lines) {
        $p = [System.Windows.Documents.Paragraph]::new()
        if ($line -eq '') {
            $p.Margin = [System.Windows.Thickness]::new(0, 0, 0, 4)
            [void]$outputTextBox.Document.Blocks.Add($p)
            continue
        }

        $run = [System.Windows.Documents.Run]::new($line)
        if ($line -match '^>\s') {
            $run.Foreground = $script:OutBrushes.Command
            $run.FontWeight = [System.Windows.FontWeights]::SemiBold
        }
        elseif ($line -match '^(?:日志文件|时间|命令)：') {
            $run.Foreground = $script:OutBrushes.Meta
        }
        elseif ($line -match '^退出代码：0$') {
            $run.Foreground = $script:OutBrushes.Success
            $run.FontWeight = [System.Windows.FontWeights]::SemiBold
        }
        elseif ($line -match '^退出代码：\d+') {
            $run.Foreground = $script:OutBrushes.Error
            $run.FontWeight = [System.Windows.FontWeights]::SemiBold
        }
        elseif ($line -match '^\s*(?:ERROR|FATAL)\b' -or $line -match 'Exception:') {
            $run.Foreground = $script:OutBrushes.Error
        }
        elseif ($line -match '^\s*WARN(?:ING)?\b' -or $line -eq '[已手动停止执行]' -or $line -match '^(?:未找到|跳过快捷方式)') {
            $run.Foreground = $script:OutBrushes.Warn
        }
        elseif ($line -match '^\s*(?:OK\.?|Done\.?)\s*$' -or $line -match '(?i)was installed successfully|successfully\b' -or $line -match '^(?:已创建桌面快捷方式：|已导出软件清单：)') {
            $run.Foreground = $script:OutBrushes.Success
        }
        elseif ($line -match '^\s*-{3,}(?:\s+-{2,})*\s*$') {
            $run.Foreground = $script:OutBrushes.Divider
        }
        elseif ($line -match '^(?:Name\s+(?:Installed\s+)?Version|Name\s+Source\s+Updated)') {
            $run.Foreground = $script:OutBrushes.Header
            $run.FontWeight = [System.Windows.FontWeights]::SemiBold
        }
        else {
            $run.Foreground = $script:OutBrushes.Default
        }

        [void]$p.Inlines.Add($run)
        [void]$outputTextBox.Document.Blocks.Add($p)
    }

    $outputTextBox.ScrollToEnd()
}

function Set-RunningState {
    param(
        [bool]$IsRunning,
        [string]$CustomStatus = ''
    )

    $runButton.IsEnabled = -not $IsRunning
    $stopButton.IsEnabled = $IsRunning
    $copyButton.IsEnabled = -not $IsRunning

    if ($IsRunning) {
        $statusDot.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#38BDF8')
        $statusText.Text = '正在执行...'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($CustomStatus)) {
        $statusDot.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F59E0B')
        $statusText.Text = $CustomStatus
    }
    else {
        $statusDot.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#22C55E')
        $statusText.Text = '就绪'
    }
}

function Resolve-ScoopAppsDir {
    if (-not [string]::IsNullOrWhiteSpace($env:SCOOP)) {
        $p = Join-Path $env:SCOOP 'apps'
        if (Test-Path -LiteralPath $p) {
            return $p
        }
    }

    $scoopCmd = Get-Command scoop -ErrorAction SilentlyContinue
    if ($null -ne $scoopCmd -and -not [string]::IsNullOrWhiteSpace($scoopCmd.Source)) {
        $p = Join-Path (Split-Path (Split-Path $scoopCmd.Source)) 'apps'
        if (Test-Path -LiteralPath $p) {
            return $p
        }
    }

    return (Join-Path $env:USERPROFILE 'scoop\apps')
}

function Get-AppManifest {
    param([string]$CurrentDir)

    foreach ($name in @('scoop-manifest.json', 'manifest.json')) {
        $path = Join-Path $CurrentDir $name
        if (Test-Path -LiteralPath $path) {
            try {
                return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json)
            }
            catch {
            }
        }
    }
    return $null
}

function Add-DesktopShortcut {
    param(
        [string]$ShortcutName,
        [string]$TargetPath,
        [string]$Arguments = '',
        [string]$IconLocation = ''
    )

    $desktop = [Environment]::GetFolderPath('Desktop')
    $safeName = ($ShortcutName -replace '[\\/:*?"<>|]', '_').Trim()
    if ([string]::IsNullOrWhiteSpace($safeName)) {
        $safeName = [System.IO.Path]::GetFileNameWithoutExtension($TargetPath)
    }

    $lnkPath = Join-Path $desktop "$safeName.lnk"
    $ws = New-Object -ComObject WScript.Shell
    try {
        $sc = $ws.CreateShortcut($lnkPath)
        $sc.TargetPath = $TargetPath
        $sc.WorkingDirectory = Split-Path -Parent $TargetPath
        if (-not [string]::IsNullOrWhiteSpace($Arguments)) {
            $sc.Arguments = $Arguments
        }
        if (-not [string]::IsNullOrWhiteSpace($IconLocation)) {
            $sc.IconLocation = $IconLocation
        }
        else {
            $sc.IconLocation = "$TargetPath,0"
        }
        $sc.Save()
    }
    finally {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ws)
    }

    return $lnkPath
}

function New-ScoopDesktopShortcuts {
    param([string[]]$AppSpecs)

    $results = New-Object System.Collections.Generic.List[string]
    $appsDir = Resolve-ScoopAppsDir

    foreach ($rawSpec in @($AppSpecs)) {
        if ([string]::IsNullOrWhiteSpace($rawSpec)) { continue }
        $appName = $rawSpec.Trim()
        if ($appName -match '/') {
            $appName = ($appName -split '/')[-1]
        }
        if ($appName -match '@') {
            $appName = ($appName -split '@')[0]
        }

        $currentDir = Join-Path $appsDir "$appName\current"
        if (-not (Test-Path -LiteralPath $currentDir)) {
            $results.Add("未找到已安装目录：$appName ($currentDir)")
            continue
        }

        $createdForApp = $false
        $manifest = Get-AppManifest $currentDir

        # 1. Prefer manifest.shortcuts
        if ($null -ne $manifest -and $null -ne $manifest.shortcuts) {
            $shortcutEntries = @($manifest.shortcuts)
            if ($shortcutEntries.Count -gt 0 -and $shortcutEntries[0] -is [string]) {
                $shortcutEntries = ,$shortcutEntries
            }

            foreach ($entry in $shortcutEntries) {
                $arr = @($entry)
                if ($arr.Count -lt 2) { continue }
                $relTarget = [string]$arr[0]
                $scName = [string]$arr[1]
                $scArgs = if ($arr.Count -ge 3) { [string]$arr[2] } else { '' }
                $scIcon = if ($arr.Count -ge 4 -and -not [string]::IsNullOrWhiteSpace([string]$arr[3])) {
                    Join-Path $currentDir ([string]$arr[3])
                } else { '' }

                $targetFull = Join-Path $currentDir $relTarget
                if (Test-Path -LiteralPath $targetFull) {
                    $lnk = Add-DesktopShortcut -ShortcutName $scName -TargetPath $targetFull -Arguments $scArgs -IconLocation $scIcon
                    $results.Add("已创建桌面快捷方式：$lnk -> $targetFull")
                    $createdForApp = $true
                }
            }
        }

        # 2. Fallback to manifest.bin (.exe)
        if (-not $createdForApp -and $null -ne $manifest -and $null -ne $manifest.bin) {
            foreach ($b in @($manifest.bin)) {
                $binRel = if ($b -is [System.Array]) { [string]$b[0] } else { [string]$b }
                if ($binRel -match '\.exe$' -and $binRel -notmatch '(?i)(?:unins|uninstall|update|updater|crash|elevate)') {
                    $targetFull = Join-Path $currentDir $binRel
                    if (Test-Path -LiteralPath $targetFull) {
                        $lnk = Add-DesktopShortcut -ShortcutName $appName -TargetPath $targetFull
                        $results.Add("已创建桌面快捷方式：$lnk -> $targetFull")
                        $createdForApp = $true
                        break
                    }
                }
            }
        }

        # 3. Fallback to scanning top-level .exe in currentDir
        if (-not $createdForApp) {
            $exes = @(Get-ChildItem -LiteralPath $currentDir -Filter '*.exe' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.BaseName -notmatch '(?i)^(?:unins|uninstall|update|updater|crash|elevate|helper)' })
            if ($exes.Count -gt 0) {
                $preferred = $exes | Where-Object { $_.BaseName -ieq $appName } | Select-Object -First 1
                if ($null -eq $preferred) {
                    $preferred = $exes[0]
                }
                $lnk = Add-DesktopShortcut -ShortcutName $preferred.BaseName -TargetPath $preferred.FullName
                $results.Add("已创建桌面快捷方式：$lnk -> $($preferred.FullName)")
                $createdForApp = $true
            }
        }

        if (-not $createdForApp) {
            $results.Add("未找到可创建桌面快捷方式的主程序：$appName")
        }
    }

    return $results.ToArray()
}

function Flush-CommandOutput {
    $newText = Read-NewLogText
    if (-not [string]::IsNullOrEmpty($newText)) {
        Append-Output ($newText.TrimEnd("`r", "`n"))
    }

    if ($null -ne $script:CurrentProcess -and $script:CurrentProcess.HasExited) {
        $exitCode = $script:CurrentProcess.ExitCode
        $script:CurrentProcess.Dispose()
        $script:CurrentProcess = $null
        $script:OutputTimer.Stop()

        $tailText = Read-NewLogText
        if (-not [string]::IsNullOrEmpty($tailText)) {
            Append-Output ($tailText.TrimEnd("`r", "`n"))
        }

        if ($exitCode -eq 0 -and $script:PendingShortcutApps.Count -gt 0) {
            Append-Output ''
            foreach ($msg in (New-ScoopDesktopShortcuts $script:PendingShortcutApps)) {
                Append-Output $msg
                if (-not [string]::IsNullOrWhiteSpace($script:CurrentLogPath)) {
                    Add-Content -LiteralPath $script:CurrentLogPath -Encoding UTF8 -Value $msg
                }
            }
        }
        $script:PendingShortcutApps = @()

        Append-Output ''
        Append-Output "退出代码：$exitCode"
        Append-Output "日志文件：$script:CurrentLogPath"
        if ($exitCode -eq 0) {
            Set-RunningState $false '执行完成'
        }
        else {
            Set-RunningState $false "执行结束 (代码 $exitCode)"
        }
    }
}

function Stop-ScoopCommand {
    if ($null -eq $script:CurrentProcess -or $script:CurrentProcess.HasExited) {
        return
    }

    try {
        $procId = $script:CurrentProcess.Id
        $null = & taskkill.exe /PID $procId /T /F 2>&1
    }
    catch {
        try {
            $script:CurrentProcess.Kill()
        }
        catch {
        }
    }

    $script:OutputTimer.Stop()
    if ($null -ne $script:CurrentProcess) {
        try {
            $script:CurrentProcess.Dispose()
        }
        catch {
        }
        $script:CurrentProcess = $null
    }

    Append-Output ''
    Append-Output '[已手动停止执行]'
    if (-not [string]::IsNullOrWhiteSpace($script:CurrentLogPath)) {
        Add-Content -LiteralPath $script:CurrentLogPath -Encoding UTF8 -Value '[已手动停止执行]'
        Append-Output "日志文件：$script:CurrentLogPath"
    }
    Set-RunningState $false '已停止'
}

function Start-ScoopCommand {
    param([string]$CommandText)

    if ($null -ne $script:CurrentProcess -and -not $script:CurrentProcess.HasExited) {
        Append-Output '已有命令正在执行。'
        return
    }

    Clear-Output
    Append-Output "> $CommandText"
    $script:CurrentLogPath = New-RunLogPath
    Set-Content -LiteralPath $script:CurrentLogPath -Value @(
        "时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        "命令：$CommandText"
        ''
    ) -Encoding UTF8
    $script:CurrentLogPosition = (Get-Item -LiteralPath $script:CurrentLogPath).Length
    $footerLogText.Text = "当前日志：$script:CurrentLogPath"
    Append-Output "日志文件：$script:CurrentLogPath"
    Append-Output ''
    Set-RunningState $true

    $logPathLiteral = ConvertTo-PowerShellSingleQuotedString $script:CurrentLogPath
$childScript = @"
`$ErrorActionPreference = 'Continue'
`$ProgressPreference = 'SilentlyContinue'
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    `$OutputEncoding = [System.Text.Encoding]::UTF8
}
catch {
}
try {
    & {
        $CommandText
    } *>&1 | Out-String -Stream -Width 200 | ForEach-Object {
        `$line = `$_.TrimEnd("``r", "``n")
        `$line = [regex]::Replace(`$line, '\x1B\[[0-9;?]*[ -/]*[@-~]', '')
        Add-Content -LiteralPath $logPathLiteral -Encoding UTF8 -Value `$line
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
        Set-RunningState $false '启动失败'
    }
}

$script:OutputTimer = [System.Windows.Threading.DispatcherTimer]::new()
$script:OutputTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$script:OutputTimer.Add_Tick({
    Flush-CommandOutput
})

$sidebarFilterBox.Add_TextChanged({
    Update-InputHints
    Build-SidebarNav $sidebarFilterBox.Text
})

$appTextBox.Add_TextChanged({ Update-InputHints; Update-Preview })
$queryTextBox.Add_TextChanged({ Update-InputHints; Update-Preview })
$bucketTextBox.Add_TextChanged({ Update-InputHints; Update-Preview })
$repoTextBox.Add_TextChanged({ Update-InputHints; Update-Preview })
$fileTextBox.Add_TextChanged({ Update-InputHints; Update-Preview })
$exportConfigCheckBox.Add_Checked({ Update-Preview })
$exportConfigCheckBox.Add_Unchecked({ Update-Preview })

$browseFileButton.Add_Click({
    $dlg = [Microsoft.Win32.OpenFileDialog]::new()
    $dlg.Title = '选择 Scoop 导出清单 (scoopfile.json)'
    $dlg.Filter = 'JSON 文件 (*.json)|*.json|所有文件 (*.*)|*.*'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
    if ($dlg.ShowDialog() -eq $true) {
        $fileTextBox.Text = $dlg.FileName
    }
})

$enterHandler = {
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
        $e.Handled = $true
        if ($runButton.IsEnabled) {
            $runButton.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        }
    }
}
$appTextBox.Add_KeyDown($enterHandler)
$queryTextBox.Add_KeyDown($enterHandler)
$bucketTextBox.Add_KeyDown($enterHandler)
$repoTextBox.Add_KeyDown($enterHandler)
$fileTextBox.Add_KeyDown($enterHandler)

$copyButton.Add_Click({
    Update-Preview
    if (-not [string]::IsNullOrWhiteSpace($previewTextBox.Text)) {
        [System.Windows.Clipboard]::SetText($previewTextBox.Text)
        $statusText.Text = '命令已复制'
    }
})

$stopButton.Add_Click({
    Stop-ScoopCommand
})

$clearButton.Add_Click({
    Clear-Output
})

$openLogButton.Add_Click({
    if (-not [string]::IsNullOrWhiteSpace($script:CurrentLogPath) -and (Test-Path -LiteralPath $script:CurrentLogPath)) {
        Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $script:CurrentLogPath + '"')
    }
    elseif (Test-Path -LiteralPath $script:LogDir) {
        Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $script:LogDir + '"')
    }
})

$runButton.Add_Click({
    if ($null -eq $script:SelectedCommand) {
        [void][System.Windows.MessageBox]::Show('请先在左侧选择一个操作。', '提示', 'OK', 'Information')
        return
    }

    $normalized = Get-NormalizedValues $script:SelectedCommand @{
        app = $appTextBox.Text
        query = $queryTextBox.Text
        bucket = $bucketTextBox.Text
        repo = $repoTextBox.Text
        file = $fileTextBox.Text
    }
    foreach ($field in @($script:SelectedCommand.Required)) {
        if ([string]::IsNullOrWhiteSpace($normalized[$field])) {
            $label = switch ($field) {
                'app' { '软件名称' }
                'query' { '搜索关键词' }
                'bucket' { 'Bucket 名称' }
                'file' { '清单路径' }
                default { $field }
            }
            [void][System.Windows.MessageBox]::Show("请填写「$label」。", '缺少参数', 'OK', 'Warning')
            return
        }
    }

    Update-Preview
    $commandText = $previewTextBox.Text

    if ($script:SelectedCommand.PSObject.Properties['LocalAction'] -and $script:SelectedCommand.LocalAction -eq 'ExportScoopfile') {
        $saveDlg = [Microsoft.Win32.SaveFileDialog]::new()
        $saveDlg.Title = '保存 Scoop 软件清单'
        $saveDlg.Filter = 'JSON 文件 (*.json)|*.json|所有文件 (*.*)|*.*'
        $saveDlg.FileName = 'scoopfile.json'
        $saveDlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
        if ($saveDlg.ShowDialog() -ne $true) {
            return
        }

        $exportCmd = if ($exportConfigCheckBox.IsChecked) { 'scoop export -c' } else { 'scoop export' }
        $targetLit = Escape-Arg $saveDlg.FileName
        Start-ScoopCommand "$exportCmd | Out-File -LiteralPath $targetLit -Encoding UTF8; Write-Output ('已导出软件清单：' + $targetLit)"
        return
    }

    if ($script:SelectedCommand.PSObject.Properties['LocalAction'] -and $script:SelectedCommand.LocalAction -eq 'CreateShortcut') {
        Clear-Output
        Append-Output "> $commandText"
        Append-Output ''
        $apps = @(Split-TokenList $normalized['app'])
        foreach ($msg in (New-ScoopDesktopShortcuts $apps)) {
            Append-Output $msg
        }
        Set-RunningState $false '执行完成'
        return
    }

    if ($script:SelectedCommand.Name -eq '安装软件' -and $desktopShortcutCheckBox.IsChecked) {
        $script:PendingShortcutApps = @(Split-TokenList $normalized['app'])
    }
    else {
        $script:PendingShortcutApps = @()
    }

    if ($script:SelectedCommand.Confirm) {
        $result = [System.Windows.MessageBox]::Show("确认执行以下命令？`n`n$commandText", '确认操作', 'YesNo', 'Warning')
        if ($result -ne 'Yes') {
            $script:PendingShortcutApps = @()
            return
        }
    }

    Start-ScoopCommand $commandText
})

$window.Add_Loaded({
    Build-SidebarNav
    Update-InputHints
    Select-Command $script:Commands[0]
})

$window.Add_Closing({
    if ($null -ne $script:CurrentProcess -and -not $script:CurrentProcess.HasExited) {
        try {
            $null = & taskkill.exe /PID $script:CurrentProcess.Id /T /F 2>&1
        }
        catch {
        }
    }

    if ($null -ne $script:OutputTimer) {
        $script:OutputTimer.Stop()
    }
})

[void]$window.ShowDialog()
