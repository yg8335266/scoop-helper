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

$script:HasScoopSearch = ($null -ne (Get-Command scoop-search -ErrorAction SilentlyContinue))

$script:Commands = @(
    [pscustomobject]@{
        Category = '软件管理'
        Name = '搜索软件'
        Command = if ($script:HasScoopSearch) { 'scoop-search {query}' } else { 'scoop search {query}' }
        Description = if ($script:HasScoopSearch) { '按关键词搜索可用 Scoop 软件包（已自动启用 scoop-search 本地高速搜索）。' } else { '按关键词搜索可用 Scoop 软件包。' }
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
    if ($prefix -eq 'scoop-search' -and $trimmed -match '^(?i)scoop\s+search(?:\s+(.*))?$') {
        if ($null -ne $Matches[1]) {
            return $Matches[1].Trim()
        }
        return ''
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
        Width="1160" Height="760"
        MinWidth="960" MinHeight="640"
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

        <Style x:Key="ModernMultilineInputStyle" TargetType="TextBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#0F172A"/>
            <Setter Property="BorderBrush" Value="#CBD5E1"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,6"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="FontFamily" Value="Consolas"/>
            <Setter Property="AcceptsReturn" Value="True"/>
            <Setter Property="VerticalScrollBarVisibility" Value="Auto"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="2">
                            <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Stretch"/>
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

        <Style x:Key="ModernComboBoxStyle" TargetType="ComboBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#0F172A"/>
            <Setter Property="BorderBrush" Value="#CBD5E1"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,6"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="SnapsToDevicePixels" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6"/>
                            <ToggleButton Focusable="False" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}" ClickMode="Press" Background="Transparent" BorderThickness="0" Cursor="Hand">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Grid Background="Transparent">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="28"/>
                                            </Grid.ColumnDefinitions>
                                            <Path Grid.Column="1" Data="M 0,0 L 4,4 L 8,0" Stroke="#64748B" StrokeThickness="1.4" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Grid>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter x:Name="ContentSite" IsHitTestVisible="False" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" Margin="10,0,28,0" VerticalAlignment="Center" HorizontalAlignment="Left"/>
                            <TextBox x:Name="PART_EditableTextBox" Style="{x:Null}" Background="Transparent" Foreground="{TemplateBinding Foreground}" BorderThickness="0" Padding="8,0" Margin="2,0,28,0" VerticalAlignment="Center" Visibility="Hidden" IsReadOnly="{TemplateBinding IsReadOnly}"/>
                            <Popup x:Name="Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Slide">
                                <Grid MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}" Margin="0,4,0,0">
                                    <Border Background="#FFFFFF" BorderBrush="#CBD5E1" BorderThickness="1" CornerRadius="6" Padding="3">
                                        <ScrollViewer SnapsToDevicePixels="True">
                                            <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                                        </ScrollViewer>
                                    </Border>
                                </Grid>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEditable" Value="True">
                                <Setter TargetName="PART_EditableTextBox" Property="Visibility" Value="Visible"/>
                                <Setter TargetName="ContentSite" Property="Visibility" Value="Hidden"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#94A3B8"/>
                            </Trigger>
                            <Trigger Property="IsDropDownOpen" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#2563EB"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#334155"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" Background="Transparent">
                            <Border x:Name="Box" Width="17" Height="17" CornerRadius="4" Background="#FFFFFF" BorderBrush="#CBD5E1" BorderThickness="1.2" VerticalAlignment="Center" Margin="0,0,8,0">
                                <Path x:Name="CheckMark" Data="M 3,8.5 L 6.5,12 L 13,4.5" Stroke="#FFFFFF" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center" RecognizesAccessKey="True"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Box" Property="BorderBrush" Value="#2563EB"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="#2563EB"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="#2563EB"/>
                                <Setter TargetName="CheckMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.5"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DarkNoCornerScrollViewerStyle" TargetType="ScrollViewer">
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
    </Window.Resources>

    <Grid x:Name="RootGrid">
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="236"/>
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

                <!-- Brand Header + Mode Switcher -->
                <StackPanel Grid.Row="0" Margin="16,16,16,10">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="2,0,0,12">
                        <Border Width="28" Height="28" CornerRadius="7" Background="#2563EB" Margin="0,0,10,0">
                            <TextBlock Text="S" Foreground="#FFFFFF" FontWeight="Bold" FontSize="15" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="Scoop 助手" Foreground="#F8FAFC" FontSize="16" FontWeight="Bold"/>
                            <TextBlock Text="Windows 软件包管理面板" Foreground="#94A3B8" FontSize="11"/>
                        </StackPanel>
                    </StackPanel>

                    <!-- Mode Segmented Switcher -->
                    <Border Background="#151922" CornerRadius="7" Padding="3">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Button x:Name="ModeCommandsBtn" Grid.Column="0" Content="日常命令" Height="28" FontSize="12" FontWeight="SemiBold" Cursor="Hand" BorderThickness="0" Background="#2563EB" Foreground="#FFFFFF">
                                <Button.Resources>
                                    <Style TargetType="Border"><Setter Property="CornerRadius" Value="5"/></Style>
                                </Button.Resources>
                            </Button>
                            <Button x:Name="ModeBucketBtn" Grid.Column="1" Content="Bucket 制作" Height="28" FontSize="12" FontWeight="Normal" Cursor="Hand" BorderThickness="0" Background="Transparent" Foreground="#94A3B8">
                                <Button.Resources>
                                    <Style TargetType="Border"><Setter Property="CornerRadius" Value="5"/></Style>
                                </Button.Resources>
                            </Button>
                        </Grid>
                    </Border>
                </StackPanel>

                <!-- Mode 1 Sidebar: Commands -->
                <Grid x:Name="CommandsSidebarPanel" Grid.Row="1" Grid.RowSpan="3">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <!-- Sidebar Filter -->
                    <Border Grid.Row="0" Margin="12,0,12,10" Background="#293244" CornerRadius="6" BorderBrush="#334155" BorderThickness="1">
                        <Grid>
                            <TextBox x:Name="SidebarFilterBox" Background="Transparent" Foreground="#F1F5F9" CaretBrush="#F1F5F9" BorderThickness="0" Padding="10,6" FontSize="12"/>
                            <TextBlock x:Name="SidebarFilterHint" Text="筛选命令..." Foreground="#64748B" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                        </Grid>
                    </Border>

                    <!-- Navigation List -->
                    <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,2,0">
                        <ScrollViewer.Resources>
                            <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                        </ScrollViewer.Resources>
                        <StackPanel x:Name="NavContainer" Margin="0,0,0,12"/>
                    </ScrollViewer>

                    <!-- Sidebar Footer -->
                    <Border Grid.Row="2" BorderBrush="#2D3748" BorderThickness="0,1,0,0" Padding="14,10">
                        <TextBlock x:Name="SidebarFooterText" Text="共 23 项常用操作" Foreground="#64748B" FontSize="11"/>
                    </Border>
                </Grid>

                <!-- Mode 2 Sidebar: Bucket Studio -->
                <Grid x:Name="BucketSidebarPanel" Grid.Row="1" Grid.RowSpan="3" Visibility="Collapsed">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <StackPanel Grid.Row="0" Margin="12,0,12,10">
                        <Grid Margin="0,0,0,6">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="6"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Button x:Name="NewBucketBtn" Grid.Column="0" Content="+ 新建仓库" Height="30" Background="#2563EB" Foreground="#FFFFFF" BorderThickness="0" FontSize="12" FontWeight="SemiBold" Cursor="Hand">
                                <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="5"/></Style></Button.Resources>
                            </Button>
                            <Button x:Name="OpenBucketBtn" Grid.Column="2" Content="打开仓库" Height="30" Background="#293244" Foreground="#E2E8F0" BorderBrush="#334155" BorderThickness="1" FontSize="12" Cursor="Hand">
                                <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="5"/></Style></Button.Resources>
                            </Button>
                        </Grid>
                        <TextBlock x:Name="BucketRepoPathText" Text="尚未打开 Bucket 仓库" Foreground="#94A3B8" FontSize="11" TextTrimming="CharacterEllipsis" Margin="2,2,2,0"/>
                    </StackPanel>

                    <Grid Grid.Row="1" Margin="12,0,12,6">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <Grid Grid.Row="0" Margin="0,0,0,6">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <TextBlock Text="软件清单 (bucket/*.json)" Foreground="#64748B" FontSize="11" FontWeight="Bold" VerticalAlignment="Center" Margin="4,0,0,0"/>
                            <Button x:Name="NewManifestBtn" Grid.Column="1" Content="+ 新建清单" Padding="8,3" Background="#293244" Foreground="#93C5FD" BorderThickness="0" FontSize="11" FontWeight="SemiBold" Cursor="Hand">
                                <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="4"/></Style></Button.Resources>
                            </Button>
                        </Grid>
                        <Border Grid.Row="1" Background="#293244" CornerRadius="6" BorderBrush="#334155" BorderThickness="1">
                            <Grid>
                                <TextBox x:Name="BucketManifestFilterBox" Background="Transparent" Foreground="#F1F5F9" CaretBrush="#F1F5F9" BorderThickness="0" Padding="10,5" FontSize="12"/>
                                <TextBlock x:Name="BucketManifestFilterHint" Text="筛选软件..." Foreground="#64748B" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                        </Border>
                    </Grid>

                    <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,2,0">
                        <ScrollViewer.Resources>
                            <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                        </ScrollViewer.Resources>
                        <StackPanel x:Name="BucketManifestListPanel" Margin="0,0,0,12"/>
                    </ScrollViewer>

                    <Border Grid.Row="3" BorderBrush="#2D3748" BorderThickness="0,1,0,0" Padding="14,10">
                        <TextBlock x:Name="BucketSidebarFooterText" Text="支持拖拽 .zip/.exe 算哈希" Foreground="#64748B" FontSize="11"/>
                    </Border>
                </Grid>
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

            <!-- Right Main Content: Mode 1 (Commands) -->
            <Grid x:Name="CommandsMainPanel" Grid.Row="1" Margin="18,4,18,12">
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

                        <!-- Search Online Option (for Search when scoop-search is installed) -->
                        <Grid x:Name="SearchOnlineRow" Margin="0,2,0,4" Visibility="Collapsed">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="96"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <CheckBox x:Name="SearchOnlineCheckBox" Grid.Column="1" Content="使用原版 scoop search 联网搜索（本地未命中时查 GitHub）" IsChecked="False" Foreground="#334155" FontSize="12.5" VerticalAlignment="Center" Cursor="Hand"/>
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

            <!-- Right Main Content: Mode 2 (Bucket Studio) -->
            <Grid x:Name="BucketMainPanel" Grid.Row="1" Margin="14,4,14,12" Visibility="Collapsed">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="10"/>
                    <ColumnDefinition Width="305"/>
                </Grid.ColumnDefinitions>

                <!-- Left Scrollable Form -->
                <ScrollViewer Grid.Column="0" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,6,0">
                    <StackPanel>
                        <!-- Card 1: Basic Info -->
                        <Border Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,10">
                            <StackPanel>
                                <Grid Margin="0,0,0,10">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="1. 基础信息" FontSize="14.5" FontWeight="Bold" Foreground="#0F172A"/>
                                    <TextBlock x:Name="BmEditingFileText" Grid.Column="1" Text="新建软件清单" HorizontalAlignment="Right" Foreground="#2563EB" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="10,0,0,0"/>
                                </Grid>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="1.2*"/>
                                        <ColumnDefinition Width="10"/>
                                        <ColumnDefinition Width="54"/><ColumnDefinition Width="0.8*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="软件名称 *" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="BmAppNameBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}" ToolTip="将自动规范为小写字母和连字符"/>
                                    <TextBlock Text="版本号 *" Grid.Column="3" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="BmVersionBox" Grid.Column="4" Style="{StaticResource ModernInputStyle}"/>
                                </Grid>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="软件简介" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="BmDescBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                </Grid>

                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="1.3*"/>
                                        <ColumnDefinition Width="10"/>
                                        <ColumnDefinition Width="58"/><ColumnDefinition Width="0.9*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="软件官网" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="BmHomepageBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                    <TextBlock Text="开源协议" Grid.Column="3" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <ComboBox x:Name="BmLicenseBox" Grid.Column="4" Style="{StaticResource ModernComboBoxStyle}" IsEditable="True">
                                        <ComboBoxItem Content="MIT" IsSelected="True"/>
                                        <ComboBoxItem Content="Apache-2.0"/>
                                        <ComboBoxItem Content="GPL-3.0-only"/>
                                        <ComboBoxItem Content="BSD-3-Clause"/>
                                        <ComboBoxItem Content="MPL-2.0"/>
                                        <ComboBoxItem Content="Freeware"/>
                                        <ComboBoxItem Content="Proprietary"/>
                                        <ComboBoxItem Content="Unknown"/>
                                    </ComboBox>
                                </Grid>
                            </StackPanel>
                        </Border>

                        <!-- Card 2: Download & Hash (Drag & Drop supported) -->
                        <Border x:Name="BmHashDropCard" AllowDrop="True" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,10">
                            <StackPanel>
                                <Grid Margin="0,0,0,10">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="2. 安装包与 SHA256" FontSize="14.5" FontWeight="Bold" Foreground="#0F172A"/>
                                    <TextBlock Grid.Column="1" Text="支持直接拖入 .zip / .exe 算哈希" Foreground="#64748B" FontSize="11.5" HorizontalAlignment="Right" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="8,0,0,0"/>
                                </Grid>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="架构模式" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <ComboBox x:Name="BmArchModeBox" Grid.Column="1" Style="{StaticResource ModernComboBoxStyle}" SelectedIndex="0" Margin="0,0,8,0">
                                        <ComboBoxItem Content="通用架构 (不区分 64/32位)"/>
                                        <ComboBoxItem Content="区分 64位 / 32位"/>
                                    </ComboBox>
                                    <Button x:Name="BmPickLocalHashBtn" Grid.Column="2" Content="本地算哈希" Style="{StaticResource SecondaryButtonStyle}" Padding="10,5" FontSize="12"/>
                                </Grid>

                                <!-- Universal URL + Hash -->
                                <StackPanel x:Name="BmUniversalPanel">
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Text="下载直链" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmUrlBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                        <Button x:Name="BmCalcHashBtn" Grid.Column="2" Content="下载算哈希" Style="{StaticResource SecondaryButtonStyle}" Padding="10,6" FontSize="12" Margin="8,0,0,0"/>
                                    </Grid>
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Text="SHA256" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmHashBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}" FontFamily="Consolas"/>
                                    </Grid>
                                </StackPanel>

                                <!-- Split 64/32 Arch -->
                                <StackPanel x:Name="BmSplitArchPanel" Visibility="Collapsed">
                                    <Grid Margin="0,0,0,6">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Text="64位直链" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmUrl64Box" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                        <Button x:Name="BmCalcHash64Btn" Grid.Column="2" Content="下载算哈希" Style="{StaticResource SecondaryButtonStyle}" Padding="10,6" FontSize="12" Margin="8,0,0,0"/>
                                    </Grid>
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Text="64位哈希" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmHash64Box" Grid.Column="1" Style="{StaticResource ModernInputStyle}" FontFamily="Consolas"/>
                                    </Grid>
                                    <Grid Margin="0,0,0,6">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Text="32位直链" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmUrl32Box" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                        <Button x:Name="BmCalcHash32Btn" Grid.Column="2" Content="下载算哈希" Style="{StaticResource SecondaryButtonStyle}" Padding="10,6" FontSize="12" Margin="8,0,0,0"/>
                                    </Grid>
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/>
                                        </Grid.ColumnDefinitions>
                                        <TextBlock Text="32位哈希" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmHash32Box" Grid.Column="1" Style="{StaticResource ModernInputStyle}" FontFamily="Consolas"/>
                                    </Grid>
                                </StackPanel>

                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="150"/><ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="解压目录" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="BmExtractDirBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                    <TextBlock x:Name="BmHashStatusText" Grid.Column="2" Text="压缩包内多套一层目录时填写" Foreground="#64748B" FontSize="11.5" VerticalAlignment="Center" Margin="10,0,0,0" TextTrimming="CharacterEllipsis"/>
                                </Grid>
                            </StackPanel>
                        </Border>

                        <!-- Card 3: Bin / Shortcuts / Persist -->
                        <Border Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,10">
                            <StackPanel>
                                <TextBlock Text="3. 可执行程序、快捷方式与数据持久化" FontSize="14.5" FontWeight="Bold" Foreground="#0F172A" Margin="0,0,0,10"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                    <StackPanel VerticalAlignment="Top" Margin="0,4,0,0">
                                        <TextBlock Text="命令行" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold"/>
                                        <TextBlock Text="bin · 每行" Foreground="#94A3B8" FontSize="11"/>
                                    </StackPanel>
                                    <TextBox x:Name="BmBinBox" Grid.Column="1" Height="50" Style="{StaticResource ModernMultilineInputStyle}" ToolTip="例如：app.exe 或 bin\tool.exe | 别名"/>
                                </Grid>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                    <StackPanel VerticalAlignment="Top" Margin="0,4,0,0">
                                        <TextBlock Text="快捷方式" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold"/>
                                        <TextBlock Text="路径 | 名称" Foreground="#94A3B8" FontSize="11"/>
                                    </StackPanel>
                                    <TextBox x:Name="BmShortcutsBox" Grid.Column="1" Height="50" Style="{StaticResource ModernMultilineInputStyle}" ToolTip="例如：MyApp.exe | MyApp"/>
                                </Grid>

                                <Grid>
                                    <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                    <StackPanel VerticalAlignment="Top" Margin="0,4,0,0">
                                        <TextBlock Text="持久化" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold"/>
                                        <TextBlock Text="persist" Foreground="#94A3B8" FontSize="11"/>
                                    </StackPanel>
                                    <TextBox x:Name="BmPersistBox" Grid.Column="1" Height="48" Style="{StaticResource ModernMultilineInputStyle}" ToolTip="每行一个文件夹或配置文件名，如 data 或 config.ini"/>
                                </Grid>
                            </StackPanel>
                        </Border>

                        <!-- Card 4: Auto-update rules -->
                        <Border Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,4">
                            <StackPanel>
                                <TextBlock Text="4. 自动更新规则 (checkver &amp; autoupdate)" FontSize="14.5" FontWeight="Bold" Foreground="#0F172A" Margin="0,0,0,10"/>

                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                    <TextBlock Text="更新模式" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <ComboBox x:Name="BmUpdateModeBox" Grid.Column="1" Style="{StaticResource ModernComboBoxStyle}" SelectedIndex="0">
                                        <ComboBoxItem Content="不启用自动更新"/>
                                        <ComboBoxItem Content="GitHub Releases 自动检测 (推荐)"/>
                                        <ComboBoxItem Content="通用网页正则抓取"/>
                                    </ComboBox>
                                </Grid>

                                <!-- GitHub Releases mode -->
                                <StackPanel x:Name="BmGitHubUpdatePanel" Visibility="Collapsed">
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                        <TextBlock Text="GitHub库" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmGhRepoBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}" ToolTip="如 https://github.com/user/repo（若软件官网就是该仓库可留空）"/>
                                    </Grid>
                                    <Grid>
                                        <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                        <TextBlock Text="更新 URL" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmGhAutoUrlBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}" ToolTip="用 $version 代替版本号，例如 .../v$version/app-$version.zip"/>
                                        <Button x:Name="BmGenAutoUrlBtn" Grid.Column="2" Content="从直链生成" Style="{StaticResource SecondaryButtonStyle}" Padding="10,6" FontSize="12" Margin="8,0,0,0"/>
                                    </Grid>
                                </StackPanel>

                                <!-- Regex mode -->
                                <StackPanel x:Name="BmRegexUpdatePanel" Visibility="Collapsed">
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                        <TextBlock Text="检测网页" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmRegexUrlBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                    </Grid>
                                    <Grid Margin="0,0,0,8">
                                        <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                        <TextBlock Text="版本正则" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmRegexPatternBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}" FontFamily="Consolas" Text="([\d.]+)"/>
                                        <Button x:Name="BmTestRegexBtn" Grid.Column="2" Content="测试抓取" Style="{StaticResource SecondaryButtonStyle}" Padding="10,6" FontSize="12" Margin="8,0,0,0"/>
                                    </Grid>
                                    <TextBlock x:Name="BmRegexResultText" Text="" Foreground="#2563EB" FontSize="12" Margin="78,0,0,8" TextWrapping="Wrap"/>
                                    <Grid>
                                        <Grid.ColumnDefinitions><ColumnDefinition Width="78"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                                        <TextBlock Text="更新 URL" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                        <TextBox x:Name="BmRegexAutoUrlBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}" ToolTip="用 $version 代替版本号"/>
                                    </Grid>
                                </StackPanel>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </ScrollViewer>

                <!-- Right Preview + Test & Publish -->
                <Grid Grid.Column="2">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="10"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <!-- Live JSON Preview -->
                    <Border Grid.Row="0" Background="#0F172A" CornerRadius="10" BorderBrush="#1E293B" BorderThickness="1">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>
                            <Border Grid.Row="0" Background="#1E293B" CornerRadius="10,10,0,0" Padding="12,7">
                                <Grid>
                                    <TextBlock Text="实时 JSON 预览" Foreground="#E2E8F0" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <Button x:Name="BmCopyJsonBtn" Content="复制 JSON" HorizontalAlignment="Right" Padding="8,3" FontSize="11.5" Background="#334155" Foreground="#F8FAFC" BorderThickness="0" Cursor="Hand">
                                        <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="4"/></Style></Button.Resources>
                                    </Button>
                                </Grid>
                            </Border>
                            <TextBox x:Name="BmJsonPreviewBox" Grid.Row="1" Background="Transparent" Foreground="#93C5FD" BorderThickness="0" Padding="12,10,8,6" FontFamily="Consolas" FontSize="11.5" IsReadOnly="True" TextWrapping="NoWrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Margin="0,0,4,4">
                                <TextBox.Resources>
                                    <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                                    <Style TargetType="ScrollViewer" BasedOn="{StaticResource DarkNoCornerScrollViewerStyle}"/>
                                </TextBox.Resources>
                            </TextBox>
                        </Grid>
                    </Border>

                    <!-- Save, Test & Publish Card -->
                    <Border Grid.Row="2" Background="#FFFFFF" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="10" Padding="14,12">
                        <StackPanel>
                            <Grid Margin="0,0,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <Button x:Name="BmSaveJsonBtn" Grid.Column="0" Content="保存 JSON" Style="{StaticResource PrimaryButtonStyle}" Padding="10,7" FontSize="12.5"/>
                                <Button x:Name="BmTestInstallBtn" Grid.Column="2" Content="本地测试安装" Style="{StaticResource SecondaryButtonStyle}" Padding="10,7" FontSize="12.5"/>
                            </Grid>

                            <TextBlock Text="Git 提交说明" Foreground="#475569" FontSize="11.5" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <Grid Margin="0,0,0,8">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBox x:Name="BmCommitMsgBox" Grid.Column="0" Style="{StaticResource ModernInputStyle}" FontSize="12" Padding="8,5"/>
                                <Button x:Name="BmGitPushBtn" Grid.Column="2" Content="一键 Git 推送" Style="{StaticResource PrimaryButtonStyle}" Padding="12,6" FontSize="12"/>
                            </Grid>

                            <Border Background="#0F172A" CornerRadius="6" Padding="8,6">
                                <TextBox x:Name="BmActionLogBox" Height="96" Background="Transparent" Foreground="#CBD5E1" BorderThickness="0" FontFamily="Consolas" FontSize="11" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto">
                                    <TextBox.Resources>
                                        <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                                    </TextBox.Resources>
                                </TextBox>
                            </Border>
                        </StackPanel>
                    </Border>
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
        $window.MaxHeight = [System.Windows.SystemParameters]::MaximizedPrimaryScreenHeight
        $window.MaxWidth = [System.Windows.SystemParameters]::MaximizedPrimaryScreenWidth
        $rootGrid.Margin = [System.Windows.Thickness]::new(7)
        $maxButtonIcon.Data = [System.Windows.Media.Geometry]::Parse('M 2.5,2.5 L 2.5,0.5 L 9.5,0.5 L 9.5,7.5 L 7.5,7.5 M 0.5,2.5 L 7.5,2.5 L 7.5,9.5 L 0.5,9.5 Z')
    }
    else {
        $window.MaxHeight = [double]::PositiveInfinity
        $window.MaxWidth = [double]::PositiveInfinity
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
$searchOnlineRow = $window.FindName('SearchOnlineRow')
$searchOnlineCheckBox = $window.FindName('SearchOnlineCheckBox')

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
    $cmdObj = $script:SelectedCommand
    if ($cmdObj.Name -eq '搜索软件' -and $script:HasScoopSearch -and $searchOnlineCheckBox.IsChecked) {
        $cmdObj = [pscustomobject]@{
            Name = $cmdObj.Name
            Command = 'scoop search {query}'
            Required = $cmdObj.Required
        }
    }
    $previewTextBox.Text = New-CommandText $cmdObj $values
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
    $isSearch = ($CommandInfo.Name -eq '搜索软件' -and $script:HasScoopSearch)
    $isExport = ($CommandInfo.PSObject.Properties['LocalAction'] -and $CommandInfo.LocalAction -eq 'ExportScoopfile')

    $appRow.Visibility = if ($allFields -contains 'app') { 'Visible' } else { 'Collapsed' }
    $queryRow.Visibility = if ($allFields -contains 'query') { 'Visible' } else { 'Collapsed' }
    $bucketRow.Visibility = if ($allFields -contains 'bucket') { 'Visible' } else { 'Collapsed' }
    $repoRow.Visibility = if ($allFields -contains 'repo') { 'Visible' } else { 'Collapsed' }
    $fileRow.Visibility = if ($allFields -contains 'file') { 'Visible' } else { 'Collapsed' }
    $exportConfigRow.Visibility = if ($isExport) { 'Visible' } else { 'Collapsed' }
    $desktopShortcutRow.Visibility = if ($isInstall) { 'Visible' } else { 'Collapsed' }
    $searchOnlineRow.Visibility = if ($isSearch) { 'Visible' } else { 'Collapsed' }
    $paramsPanel.Visibility = if ($allFields.Count -gt 0 -or $isInstall -or $isExport -or $isSearch) { 'Visible' } else { 'Collapsed' }

    foreach ($btn in $script:NavButtons) {
        $btn.Tag = if ($btn.DataContext -eq $CommandInfo) { 'Selected' } else { $null }
    }

    Update-Preview

    if ($appRow.Visibility -eq 'Visible') { [void]$appTextBox.Focus() }
    elseif ($queryRow.Visibility -eq 'Visible') { [void]$queryTextBox.Focus() }
    elseif ($bucketRow.Visibility -eq 'Visible') { [void]$bucketTextBox.Focus() }
    elseif ($fileRow.Visibility -eq 'Visible') { [void]$fileTextBox.Focus() }
}

function Show-ModernDialog {
    param(
        [string]$Title = '提示',
        [string]$Message,
        [string]$CodeText = '',
        [ValidateSet('Information', 'Warning', 'Error')][string]$Kind = 'Information',
        [switch]$Confirm
    )

    $bc = [System.Windows.Media.BrushConverter]::new()
    $dlg = [System.Windows.Window]::new()
    $dlg.Title = $Title
    $dlg.Width = 430
    $dlg.SizeToContent = 'Height'
    $dlg.WindowStartupLocation = 'CenterOwner'
    if ($window.IsVisible) { $dlg.Owner = $window }
    $dlg.ResizeMode = 'NoResize'
    $dlg.WindowStyle = 'None'
    $dlg.BorderThickness = [System.Windows.Thickness]::new(1)
    $dlg.BorderBrush = $bc.ConvertFromString('#CBD5E1')
    $dlg.Background = $bc.ConvertFromString('#F8FAFC')
    $dlg.FontFamily = $window.FontFamily
    try { $dlg.Icon = $window.Icon } catch {}

    $chrome = [System.Windows.Shell.WindowChrome]::new()
    $chrome.CaptionHeight = 38
    $chrome.GlassFrameThickness = [System.Windows.Thickness]::new(0)
    $chrome.CornerRadius = [System.Windows.CornerRadius]::new(0)
    $chrome.UseAeroCaptionButtons = $false
    [System.Windows.Shell.WindowChrome]::SetWindowChrome($dlg, $chrome)

    $dlg.Add_SourceInitialized({
        try {
            $h = [System.Windows.Interop.WindowInteropHelper]::new($dlg).Handle
            if ($h -ne [IntPtr]::Zero) {
                $cp = 2
                [void][Win11Dwm]::DwmSetWindowAttribute($h, 33, [ref]$cp, 4)
            }
        }
        catch {
        }
    })

    $root = [System.Windows.Controls.StackPanel]::new()

    # Header
    $header = [System.Windows.Controls.Grid]::new()
    $header.Height = 38
    $header.Background = $bc.ConvertFromString('#FFFFFF')
    $titleTb = [System.Windows.Controls.TextBlock]::new()
    $titleTb.Text = $Title
    $titleTb.FontSize = 13.5
    $titleTb.FontWeight = [System.Windows.FontWeights]::Bold
    $titleTb.Foreground = $bc.ConvertFromString('#0F172A')
    $titleTb.VerticalAlignment = 'Center'
    $titleTb.Margin = [System.Windows.Thickness]::new(16, 0, 0, 0)
    [void]$header.Children.Add($titleTb)

    $closeDlgBtn = [System.Windows.Controls.Button]::new()
    $closeDlgBtn.Style = $window.FindResource('CloseButtonStyle')
    $closeDlgBtn.HorizontalAlignment = 'Right'
    $closeDlgBtn.Width = 42
    $closePath = [System.Windows.Shapes.Path]::new()
    $closePath.Data = [System.Windows.Media.Geometry]::Parse('M 0.5,0.5 L 9.5,9.5 M 9.5,0.5 L 0.5,9.5')
    $closePath.Width = 10
    $closePath.Height = 10
    $closePath.StrokeThickness = 1.1
    $closePath.Stroke = $bc.ConvertFromString('#475569')
    $closeDlgBtn.Content = $closePath
    $closeDlgBtn.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })
    [void]$header.Children.Add($closeDlgBtn)
    [void]$root.Children.Add($header)

    # Body
    $bodyWrap = [System.Windows.Controls.StackPanel]::new()
    $bodyWrap.Margin = [System.Windows.Thickness]::new(18, 16, 18, 18)

    $contentGrid = [System.Windows.Controls.Grid]::new()
    $c0 = [System.Windows.Controls.ColumnDefinition]::new(); $c0.Width = [System.Windows.GridLength]::Auto
    $c1 = [System.Windows.Controls.ColumnDefinition]::new(); $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    [void]$contentGrid.ColumnDefinitions.Add($c0)
    [void]$contentGrid.ColumnDefinitions.Add($c1)

    $badgeColors = switch ($Kind) {
        'Warning' { @{ Bg = '#FEF3C7'; Fg = '#D97706'; Glyph = '!' } }
        'Error'   { @{ Bg = '#FEE2E2'; Fg = '#DC2626'; Glyph = '✕' } }
        default   { @{ Bg = '#DBEAFE'; Fg = '#2563EB'; Glyph = 'i' } }
    }
    $badge = [System.Windows.Controls.Border]::new()
    $badge.Width = 34
    $badge.Height = 34
    $badge.CornerRadius = [System.Windows.CornerRadius]::new(17)
    $badge.Background = $bc.ConvertFromString($badgeColors.Bg)
    $badge.VerticalAlignment = 'Top'
    $badge.Margin = [System.Windows.Thickness]::new(0, 0, 14, 0)
    $glyphTb = [System.Windows.Controls.TextBlock]::new()
    $glyphTb.Text = $badgeColors.Glyph
    $glyphTb.FontSize = 15
    $glyphTb.FontWeight = [System.Windows.FontWeights]::Bold
    $glyphTb.Foreground = $bc.ConvertFromString($badgeColors.Fg)
    $glyphTb.HorizontalAlignment = 'Center'
    $glyphTb.VerticalAlignment = 'Center'
    $badge.Child = $glyphTb
    [void]$contentGrid.Children.Add($badge)

    $textStack = [System.Windows.Controls.StackPanel]::new()
    [System.Windows.Controls.Grid]::SetColumn($textStack, 1)
    $msgTb = [System.Windows.Controls.TextBlock]::new()
    $msgTb.Text = $Message
    $msgTb.FontSize = 13
    $msgTb.Foreground = $bc.ConvertFromString('#0F172A')
    $msgTb.TextWrapping = 'Wrap'
    $msgTb.VerticalAlignment = 'Center'
    [void]$textStack.Children.Add($msgTb)

    if (-not [string]::IsNullOrWhiteSpace($CodeText)) {
        $codeBorder = [System.Windows.Controls.Border]::new()
        $codeBorder.Background = $bc.ConvertFromString('#FFFFFF')
        $codeBorder.BorderBrush = $bc.ConvertFromString('#E2E8F0')
        $codeBorder.BorderThickness = [System.Windows.Thickness]::new(1)
        $codeBorder.CornerRadius = [System.Windows.CornerRadius]::new(6)
        $codeBorder.Padding = [System.Windows.Thickness]::new(10, 7, 10, 7)
        $codeBorder.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0)
        $codeTb = [System.Windows.Controls.TextBlock]::new()
        $codeTb.Text = $CodeText
        $codeTb.FontFamily = [System.Windows.Media.FontFamily]::new('Consolas')
        $codeTb.FontSize = 12.5
        $codeTb.Foreground = $bc.ConvertFromString('#0F172A')
        $codeTb.TextWrapping = 'Wrap'
        $codeBorder.Child = $codeTb
        [void]$textStack.Children.Add($codeBorder)
    }

    [void]$contentGrid.Children.Add($textStack)
    [void]$bodyWrap.Children.Add($contentGrid)

    # Buttons
    $btnPanel = [System.Windows.Controls.StackPanel]::new()
    $btnPanel.Orientation = 'Horizontal'
    $btnPanel.HorizontalAlignment = 'Right'
    $btnPanel.Margin = [System.Windows.Thickness]::new(0, 18, 0, 0)

    if ($Confirm) {
        $okBtn = [System.Windows.Controls.Button]::new()
        $okBtn.Content = '确认执行'
        $okBtn.Style = $window.FindResource($(if ($Kind -eq 'Warning' -or $Kind -eq 'Error') { 'DangerButtonStyle' } else { 'PrimaryButtonStyle' }))
        $okBtn.IsDefault = $true
        $okBtn.Margin = [System.Windows.Thickness]::new(0, 0, 10, 0)
        $okBtn.Add_Click({ $dlg.DialogResult = $true; $dlg.Close() })

        $cancelBtn = [System.Windows.Controls.Button]::new()
        $cancelBtn.Content = '取消'
        $cancelBtn.Style = $window.FindResource('SecondaryButtonStyle')
        $cancelBtn.IsCancel = $true
        $cancelBtn.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })

        [void]$btnPanel.Children.Add($okBtn)
        [void]$btnPanel.Children.Add($cancelBtn)
    }
    else {
        $okBtn = [System.Windows.Controls.Button]::new()
        $okBtn.Content = '确定'
        $okBtn.Style = $window.FindResource('PrimaryButtonStyle')
        $okBtn.IsDefault = $true
        $okBtn.IsCancel = $true
        $okBtn.Add_Click({ $dlg.DialogResult = $true; $dlg.Close() })
        [void]$btnPanel.Children.Add($okBtn)
    }

    [void]$bodyWrap.Children.Add($btnPanel)
    [void]$root.Children.Add($bodyWrap)
    $dlg.Content = $root

    return ($dlg.ShowDialog() -eq $true)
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
$searchOnlineCheckBox.Add_Checked({ Update-Preview })
$searchOnlineCheckBox.Add_Unchecked({ Update-Preview })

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
        [void](Show-ModernDialog -Title '提示' -Message '请先在左侧选择一个操作。' -Kind 'Information')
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
            [void](Show-ModernDialog -Title '缺少参数' -Message "请填写「$label」。" -Kind 'Warning')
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
        $confirmed = Show-ModernDialog -Title '确认操作' -Message '确认执行以下操作？' -CodeText $commandText -Kind 'Warning' -Confirm
        if (-not $confirmed) {
            $script:PendingShortcutApps = @()
            return
        }
    }

    Start-ScoopCommand $commandText
})

# =====================================================================
# Bucket Studio (Mode 2)
# =====================================================================
$script:BucketRepoDir = $null
$script:CurrentManifestPath = $null
$script:BucketManifestButtons = New-Object System.Collections.Generic.List[System.Windows.Controls.Button]
$script:BucketBusy = $false
$script:SuppressBucketPreview = $false

$modeCommandsBtn = $window.FindName('ModeCommandsBtn')
$modeBucketBtn = $window.FindName('ModeBucketBtn')
$commandsSidebarPanel = $window.FindName('CommandsSidebarPanel')
$bucketSidebarPanel = $window.FindName('BucketSidebarPanel')
$commandsMainPanel = $window.FindName('CommandsMainPanel')
$bucketMainPanel = $window.FindName('BucketMainPanel')

$newBucketBtn = $window.FindName('NewBucketBtn')
$openBucketBtn = $window.FindName('OpenBucketBtn')
$bucketRepoPathText = $window.FindName('BucketRepoPathText')
$newManifestBtn = $window.FindName('NewManifestBtn')
$bucketManifestFilterBox = $window.FindName('BucketManifestFilterBox')
$bucketManifestFilterHint = $window.FindName('BucketManifestFilterHint')
$bucketManifestListPanel = $window.FindName('BucketManifestListPanel')
$bucketSidebarFooterText = $window.FindName('BucketSidebarFooterText')

$bmEditingFileText = $window.FindName('BmEditingFileText')
$bmAppNameBox = $window.FindName('BmAppNameBox')
$bmVersionBox = $window.FindName('BmVersionBox')
$bmDescBox = $window.FindName('BmDescBox')
$bmHomepageBox = $window.FindName('BmHomepageBox')
$bmLicenseBox = $window.FindName('BmLicenseBox')

$bmHashDropCard = $window.FindName('BmHashDropCard')
$bmArchModeBox = $window.FindName('BmArchModeBox')
$bmPickLocalHashBtn = $window.FindName('BmPickLocalHashBtn')
$bmUniversalPanel = $window.FindName('BmUniversalPanel')
$bmSplitArchPanel = $window.FindName('BmSplitArchPanel')
$bmUrlBox = $window.FindName('BmUrlBox')
$bmHashBox = $window.FindName('BmHashBox')
$bmCalcHashBtn = $window.FindName('BmCalcHashBtn')
$bmUrl64Box = $window.FindName('BmUrl64Box')
$bmHash64Box = $window.FindName('BmHash64Box')
$bmCalcHash64Btn = $window.FindName('BmCalcHash64Btn')
$bmUrl32Box = $window.FindName('BmUrl32Box')
$bmHash32Box = $window.FindName('BmHash32Box')
$bmCalcHash32Btn = $window.FindName('BmCalcHash32Btn')
$bmExtractDirBox = $window.FindName('BmExtractDirBox')
$bmHashStatusText = $window.FindName('BmHashStatusText')

$bmBinBox = $window.FindName('BmBinBox')
$bmShortcutsBox = $window.FindName('BmShortcutsBox')
$bmPersistBox = $window.FindName('BmPersistBox')

$bmUpdateModeBox = $window.FindName('BmUpdateModeBox')
$bmGitHubUpdatePanel = $window.FindName('BmGitHubUpdatePanel')
$bmGhRepoBox = $window.FindName('BmGhRepoBox')
$bmGhAutoUrlBox = $window.FindName('BmGhAutoUrlBox')
$bmGenAutoUrlBtn = $window.FindName('BmGenAutoUrlBtn')
$bmRegexUpdatePanel = $window.FindName('BmRegexUpdatePanel')
$bmRegexUrlBox = $window.FindName('BmRegexUrlBox')
$bmRegexPatternBox = $window.FindName('BmRegexPatternBox')
$bmTestRegexBtn = $window.FindName('BmTestRegexBtn')
$bmRegexResultText = $window.FindName('BmRegexResultText')
$bmRegexAutoUrlBox = $window.FindName('BmRegexAutoUrlBox')

$bmJsonPreviewBox = $window.FindName('BmJsonPreviewBox')
$bmCopyJsonBtn = $window.FindName('BmCopyJsonBtn')
$bmSaveJsonBtn = $window.FindName('BmSaveJsonBtn')
$bmTestInstallBtn = $window.FindName('BmTestInstallBtn')
$bmCommitMsgBox = $window.FindName('BmCommitMsgBox')
$bmGitPushBtn = $window.FindName('BmGitPushBtn')
$bmActionLogBox = $window.FindName('BmActionLogBox')

function Set-AppMode {
    param([ValidateSet('Commands', 'Bucket')][string]$Mode)

    $bc = [System.Windows.Media.BrushConverter]::new()
    if ($Mode -eq 'Commands') {
        $commandsSidebarPanel.Visibility = 'Visible'
        $commandsMainPanel.Visibility = 'Visible'
        $bucketSidebarPanel.Visibility = 'Collapsed'
        $bucketMainPanel.Visibility = 'Collapsed'

        $modeCommandsBtn.Background = $bc.ConvertFromString('#2563EB')
        $modeCommandsBtn.Foreground = $bc.ConvertFromString('#FFFFFF')
        $modeCommandsBtn.FontWeight = [System.Windows.FontWeights]::SemiBold
        $modeBucketBtn.Background = [System.Windows.Media.Brushes]::Transparent
        $modeBucketBtn.Foreground = $bc.ConvertFromString('#94A3B8')
        $modeBucketBtn.FontWeight = [System.Windows.FontWeights]::Normal
    }
    else {
        $commandsSidebarPanel.Visibility = 'Collapsed'
        $commandsMainPanel.Visibility = 'Collapsed'
        $bucketSidebarPanel.Visibility = 'Visible'
        $bucketMainPanel.Visibility = 'Visible'

        $modeBucketBtn.Background = $bc.ConvertFromString('#2563EB')
        $modeBucketBtn.Foreground = $bc.ConvertFromString('#FFFFFF')
        $modeBucketBtn.FontWeight = [System.Windows.FontWeights]::SemiBold
        $modeCommandsBtn.Background = [System.Windows.Media.Brushes]::Transparent
        $modeCommandsBtn.Foreground = $bc.ConvertFromString('#94A3B8')
        $modeCommandsBtn.FontWeight = [System.Windows.FontWeights]::Normal
        Update-BucketJsonPreview
    }
}

$modeCommandsBtn.Add_Click({ Set-AppMode 'Commands' })
$modeBucketBtn.Add_Click({ Set-AppMode 'Bucket' })

function Append-BucketLog {
    param([string]$Text)
    if ($null -eq $Text) { return }
    $bmActionLogBox.AppendText($Text + [Environment]::NewLine)
    $bmActionLogBox.ScrollToEnd()
}

function Normalize-ScoopAppName {
    param([string]$Name)
    $n = $Name.Trim().ToLowerInvariant()
    $n = $n -replace '[^a-z0-9._-]+', '-'
    $n = $n -replace '-{2,}', '-'
    return $n.Trim('-')
}

function ConvertTo-JsonStringLiteral {
    param([string]$Value)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $Value.ToCharArray()) {
        switch ([int][char]$ch) {
            34 { [void]$sb.Append('\"') }
            92 { [void]$sb.Append('\\') }
            8  { [void]$sb.Append('\b') }
            12 { [void]$sb.Append('\f') }
            10 { [void]$sb.Append('\n') }
            13 { [void]$sb.Append('\r') }
            9  { [void]$sb.Append('\t') }
            default {
                if ([int][char]$ch -lt 32) {
                    [void]$sb.Append(('\u{0:x4}' -f [int][char]$ch))
                }
                else {
                    [void]$sb.Append($ch)
                }
            }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function ConvertTo-ScoopJson {
    param(
        $Value,
        [int]$Indent = 0
    )

    $pad = '    ' * $Indent
    $childPad = '    ' * ($Indent + 1)

    if ($null -eq $Value) {
        return 'null'
    }
    if ($Value -is [bool]) {
        return $(if ($Value) { 'true' } else { 'false' })
    }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) {
        return [string]$Value
    }
    if ($Value -is [string]) {
        return (ConvertTo-JsonStringLiteral $Value)
    }
    if ($Value -is [System.Collections.IDictionary]) {
        if ($Value.Count -eq 0) { return '{}' }
        $items = New-Object System.Collections.Generic.List[string]
        foreach ($k in $Value.Keys) {
            $kLit = ConvertTo-JsonStringLiteral ([string]$k)
            $vLit = ConvertTo-ScoopJson $Value[$k] ($Indent + 1)
            $items.Add("$childPad$kLit`: $vLit")
        }
        return "{`r`n" + ($items -join ",`r`n") + "`r`n$pad}"
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $arr = @($Value)
        if ($arr.Count -eq 0) { return '[]' }
        $items = New-Object System.Collections.Generic.List[string]
        foreach ($item in $arr) {
            $vLit = ConvertTo-ScoopJson $item ($Indent + 1)
            $items.Add("$childPad$vLit")
        }
        return "[`r`n" + ($items -join ",`r`n") + "`r`n$pad]"
    }
    return (ConvertTo-JsonStringLiteral ([string]$Value))
}

function Parse-PipePairs {
    param(
        [string]$Text,
        [switch]$RequireAlias
    )

    $list = New-Object System.Collections.Generic.List[object]
    foreach ($rawLine in ($Text -split "\r?\n")) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '\|') {
            $parts = $line -split '\|', 2
            $p0 = $parts[0].Trim()
            $p1 = $parts[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($p0)) {
                if (-not [string]::IsNullOrWhiteSpace($p1)) {
                    $list.Add(@($p0, $p1))
                }
                elseif (-not $RequireAlias) {
                    $list.Add($p0)
                }
                else {
                    $list.Add(@($p0, [System.IO.Path]::GetFileNameWithoutExtension($p0)))
                }
            }
        }
        else {
            if ($RequireAlias) {
                $list.Add(@($line, [System.IO.Path]::GetFileNameWithoutExtension($line)))
            }
            else {
                $list.Add($line)
            }
        }
    }
    return ,$list
}

function Build-ManifestObject {
    $obj = [ordered]@{}
    $ver = $bmVersionBox.Text.Trim()
    $desc = $bmDescBox.Text.Trim()
    $homeUrl = $bmHomepageBox.Text.Trim()
    $lic = $bmLicenseBox.Text.Trim()

    $obj['version'] = if ($ver) { $ver } else { '1.0.0' }
    if (-not [string]::IsNullOrWhiteSpace($desc)) { $obj['description'] = $desc }
    if (-not [string]::IsNullOrWhiteSpace($homeUrl)) { $obj['homepage'] = $homeUrl }
    if (-not [string]::IsNullOrWhiteSpace($lic)) { $obj['license'] = $lic }

    if ($bmArchModeBox.SelectedIndex -eq 1) {
        $arch = [ordered]@{}
        $u64 = $bmUrl64Box.Text.Trim()
        $h64 = $bmHash64Box.Text.Trim().ToLowerInvariant()
        if (-not [string]::IsNullOrWhiteSpace($u64) -or -not [string]::IsNullOrWhiteSpace($h64)) {
            $a64 = [ordered]@{}
            if ($u64) { $a64['url'] = $u64 }
            if ($h64) { $a64['hash'] = $h64 }
            $arch['64bit'] = $a64
        }
        $u32 = $bmUrl32Box.Text.Trim()
        $h32 = $bmHash32Box.Text.Trim().ToLowerInvariant()
        if (-not [string]::IsNullOrWhiteSpace($u32) -or -not [string]::IsNullOrWhiteSpace($h32)) {
            $a32 = [ordered]@{}
            if ($u32) { $a32['url'] = $u32 }
            if ($h32) { $a32['hash'] = $h32 }
            $arch['32bit'] = $a32
        }
        if ($arch.Count -gt 0) { $obj['architecture'] = $arch }
    }
    else {
        $u = $bmUrlBox.Text.Trim()
        $h = $bmHashBox.Text.Trim().ToLowerInvariant()
        if ($u) { $obj['url'] = $u }
        if ($h) { $obj['hash'] = $h }
    }

    $extDir = $bmExtractDirBox.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($extDir)) {
        $obj['extract_dir'] = $extDir
    }

    $bins = Parse-PipePairs $bmBinBox.Text
    if ($bins.Count -eq 1) {
        $obj['bin'] = $bins[0]
    }
    elseif ($bins.Count -gt 1) {
        $obj['bin'] = $bins.ToArray()
    }

    $shortcuts = Parse-PipePairs $bmShortcutsBox.Text -RequireAlias
    if ($shortcuts.Count -gt 0) {
        $obj['shortcuts'] = $shortcuts.ToArray()
    }

    $persists = @($bmPersistBox.Text -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    if ($persists.Count -eq 1) {
        $obj['persist'] = $persists[0]
    }
    elseif ($persists.Count -gt 1) {
        $obj['persist'] = $persists
    }

    if ($bmUpdateModeBox.SelectedIndex -eq 1) {
        $ghRepo = $bmGhRepoBox.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($ghRepo)) {
            $obj['checkver'] = 'github'
        }
        else {
            $obj['checkver'] = [ordered]@{ github = $ghRepo }
        }
        $autoUrl = $bmGhAutoUrlBox.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($autoUrl)) {
            if ($bmArchModeBox.SelectedIndex -eq 1) {
                $obj['autoupdate'] = [ordered]@{
                    architecture = [ordered]@{
                        '64bit' = [ordered]@{ url = $autoUrl }
                    }
                }
            }
            else {
                $obj['autoupdate'] = [ordered]@{ url = $autoUrl }
            }
        }
    }
    elseif ($bmUpdateModeBox.SelectedIndex -eq 2) {
        $rUrl = $bmRegexUrlBox.Text.Trim()
        $rPat = $bmRegexPatternBox.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($rUrl) -or -not [string]::IsNullOrWhiteSpace($rPat)) {
            $cv = [ordered]@{}
            if ($rUrl) { $cv['url'] = $rUrl }
            if ($rPat) { $cv['regex'] = $rPat }
            $obj['checkver'] = $cv
        }
        $autoUrl = $bmRegexAutoUrlBox.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($autoUrl)) {
            if ($bmArchModeBox.SelectedIndex -eq 1) {
                $obj['autoupdate'] = [ordered]@{
                    architecture = [ordered]@{
                        '64bit' = [ordered]@{ url = $autoUrl }
                    }
                }
            }
            else {
                $obj['autoupdate'] = [ordered]@{ url = $autoUrl }
            }
        }
    }

    return $obj
}

function Update-BucketJsonPreview {
    if ($script:SuppressBucketPreview) { return }
    $obj = Build-ManifestObject
    $bmJsonPreviewBox.Text = ConvertTo-ScoopJson $obj
}

function Clear-ManifestForm {
    $script:SuppressBucketPreview = $true
    $script:CurrentManifestPath = $null
    $bmEditingFileText.Text = '新建软件清单'
    $bmAppNameBox.Text = ''
    $bmVersionBox.Text = '1.0.0'
    $bmDescBox.Text = ''
    $bmHomepageBox.Text = ''
    $bmLicenseBox.Text = 'MIT'
    $bmArchModeBox.SelectedIndex = 0
    $bmUrlBox.Text = ''
    $bmHashBox.Text = ''
    $bmUrl64Box.Text = ''
    $bmHash64Box.Text = ''
    $bmUrl32Box.Text = ''
    $bmHash32Box.Text = ''
    $bmExtractDirBox.Text = ''
    $bmBinBox.Text = ''
    $bmShortcutsBox.Text = ''
    $bmPersistBox.Text = ''
    $bmUpdateModeBox.SelectedIndex = 0
    $bmGhRepoBox.Text = ''
    $bmGhAutoUrlBox.Text = ''
    $bmRegexUrlBox.Text = ''
    $bmRegexPatternBox.Text = '([\d.]+)'
    $bmRegexResultText.Text = ''
    $bmRegexAutoUrlBox.Text = ''
    $bmCommitMsgBox.Text = ''
    $bmHashStatusText.Text = '提示：压缩包内若多套一层目录可填于此'
    foreach ($b in $script:BucketManifestButtons) { $b.Tag = $null }
    $script:SuppressBucketPreview = $false
    Update-BucketJsonPreview
}

function Load-ManifestIntoForm {
    param([string]$JsonPath)

    if (-not (Test-Path -LiteralPath $JsonPath)) { return }
    try {
        $raw = Get-Content -LiteralPath $JsonPath -Raw -Encoding UTF8
        $m = $raw | ConvertFrom-Json
    }
    catch {
        [void](Show-ModernDialog -Title '读取失败' -Message "解析 JSON 失败：`n$($_.Exception.Message)" -Kind 'Error')
        return
    }

    $script:SuppressBucketPreview = $true
    $script:CurrentManifestPath = $JsonPath
    $appName = [System.IO.Path]::GetFileNameWithoutExtension($JsonPath)
    $bmEditingFileText.Text = "正在编辑：bucket\$appName.json"
    $bmAppNameBox.Text = $appName
    $bmVersionBox.Text = if ($m.version) { [string]$m.version } else { '' }
    $bmDescBox.Text = if ($m.description) { [string]$m.description } else { '' }
    $bmHomepageBox.Text = if ($m.homepage) { [string]$m.homepage } else { '' }
    $bmLicenseBox.Text = if ($m.license) {
        if ($m.license -is [string]) { $m.license } elseif ($m.license.identifier) { [string]$m.license.identifier } else { '' }
    } else { '' }

    $bmUrlBox.Text = ''; $bmHashBox.Text = ''
    $bmUrl64Box.Text = ''; $bmHash64Box.Text = ''
    $bmUrl32Box.Text = ''; $bmHash32Box.Text = ''

    if ($null -ne $m.architecture) {
        $bmArchModeBox.SelectedIndex = 1
        if ($m.architecture.'64bit') {
            $bmUrl64Box.Text = [string](@($m.architecture.'64bit'.url)[0])
            $bmHash64Box.Text = [string](@($m.architecture.'64bit'.hash)[0])
        }
        if ($m.architecture.'32bit') {
            $bmUrl32Box.Text = [string](@($m.architecture.'32bit'.url)[0])
            $bmHash32Box.Text = [string](@($m.architecture.'32bit'.hash)[0])
        }
    }
    else {
        $bmArchModeBox.SelectedIndex = 0
        $bmUrlBox.Text = if ($m.url) { [string](@($m.url)[0]) } else { '' }
        $bmHashBox.Text = if ($m.hash) { [string](@($m.hash)[0]) } else { '' }
    }

    $bmExtractDirBox.Text = if ($m.extract_dir) { [string](@($m.extract_dir)[0]) } else { '' }

    $binLines = New-Object System.Collections.Generic.List[string]
    if ($null -ne $m.bin) {
        $binItems = @($m.bin)
        if ($binItems.Count -gt 0 -and $binItems[0] -is [string] -and $binItems.Count -eq 2 -and $binItems[1] -notmatch '\.(?:exe|bat|cmd|ps1)$') {
            # could be 2 separate bins or [exe, alias]; treat string array carefully
        }
        foreach ($item in $binItems) {
            if ($item -is [System.Array]) {
                $arr = @($item)
                if ($arr.Count -ge 2) { $binLines.Add("$($arr[0]) | $($arr[1])") }
                elseif ($arr.Count -eq 1) { $binLines.Add([string]$arr[0]) }
            }
            else {
                $binLines.Add([string]$item)
            }
        }
    }
    $bmBinBox.Text = ($binLines -join [Environment]::NewLine)

    $scLines = New-Object System.Collections.Generic.List[string]
    if ($null -ne $m.shortcuts) {
        $scItems = @($m.shortcuts)
        if ($scItems.Count -gt 0 -and $scItems[0] -is [string]) {
            $scItems = ,$scItems
        }
        foreach ($sc in $scItems) {
            $arr = @($sc)
            if ($arr.Count -ge 2) { $scLines.Add("$($arr[0]) | $($arr[1])") }
        }
    }
    $bmShortcutsBox.Text = ($scLines -join [Environment]::NewLine)

    $persistLines = New-Object System.Collections.Generic.List[string]
    if ($null -ne $m.persist) {
        foreach ($p in @($m.persist)) {
            if ($p -is [System.Array]) { $persistLines.Add([string](@($p)[0])) }
            else { $persistLines.Add([string]$p) }
        }
    }
    $bmPersistBox.Text = ($persistLines -join [Environment]::NewLine)

    $bmGhRepoBox.Text = ''; $bmGhAutoUrlBox.Text = ''
    $bmRegexUrlBox.Text = ''; $bmRegexPatternBox.Text = '([\d.]+)'; $bmRegexAutoUrlBox.Text = ''
    if ($null -ne $m.checkver) {
        if ($m.checkver -eq 'github' -or ($m.checkver.PSObject.Properties['github'])) {
            $bmUpdateModeBox.SelectedIndex = 1
            if ($m.checkver.PSObject.Properties['github']) {
                $bmGhRepoBox.Text = [string]$m.checkver.github
            }
            if ($m.autoupdate) {
                if ($m.autoupdate.url) { $bmGhAutoUrlBox.Text = [string](@($m.autoupdate.url)[0]) }
                elseif ($m.autoupdate.architecture.'64bit'.url) { $bmGhAutoUrlBox.Text = [string](@($m.autoupdate.architecture.'64bit'.url)[0]) }
            }
        }
        else {
            $bmUpdateModeBox.SelectedIndex = 2
            if ($m.checkver.url) { $bmRegexUrlBox.Text = [string]$m.checkver.url }
            if ($m.checkver.regex) { $bmRegexPatternBox.Text = [string]$m.checkver.regex }
            if ($m.autoupdate) {
                if ($m.autoupdate.url) { $bmRegexAutoUrlBox.Text = [string](@($m.autoupdate.url)[0]) }
                elseif ($m.autoupdate.architecture.'64bit'.url) { $bmRegexAutoUrlBox.Text = [string](@($m.autoupdate.architecture.'64bit'.url)[0]) }
            }
        }
    }
    else {
        $bmUpdateModeBox.SelectedIndex = 0
    }

    $bmCommitMsgBox.Text = "chore: update $appName $($bmVersionBox.Text)"

    foreach ($b in $script:BucketManifestButtons) {
        $b.Tag = if ($b.DataContext -eq $JsonPath) { 'Selected' } else { $null }
    }

    $script:SuppressBucketPreview = $false
    Update-BucketJsonPreview
}

function Refresh-BucketManifestList {
    param([string]$Filter = $bucketManifestFilterBox.Text)

    $bucketManifestListPanel.Children.Clear()
    $script:BucketManifestButtons.Clear()

    if ([string]::IsNullOrWhiteSpace($script:BucketRepoDir) -or -not (Test-Path -LiteralPath $script:BucketRepoDir)) {
        return
    }

    $bucketSub = Join-Path $script:BucketRepoDir 'bucket'
    if (-not (Test-Path -LiteralPath $bucketSub)) {
        [void][System.IO.Directory]::CreateDirectory($bucketSub)
    }

    $allFiles = @(Get-ChildItem -LiteralPath $bucketSub -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($allFiles.Count -eq 0) {
        $emptyTb = [System.Windows.Controls.TextBlock]::new()
        $emptyTb.Text = '暂无 .json 清单，点击「+ 新建清单」开始制作'
        $emptyTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#64748B')
        $emptyTb.FontSize = 11.5
        $emptyTb.TextWrapping = 'Wrap'
        $emptyTb.Margin = [System.Windows.Thickness]::new(16, 10, 16, 10)
        [void]$bucketManifestListPanel.Children.Add($emptyTb)
        $bucketSidebarFooterText.Text = '共 0 个软件清单'
        return
    }

    $kw = if ($null -ne $Filter) { $Filter.Trim() } else { '' }
    $matched = if ([string]::IsNullOrWhiteSpace($kw)) {
        $allFiles
    }
    else {
        @($allFiles | Where-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Name) -like "*$kw*" })
    }

    $maxShow = 120
    $toShow = if ($matched.Count -gt $maxShow) { $matched[0..($maxShow - 1)] } else { $matched }

    foreach ($f in $toShow) {
        $btn = [System.Windows.Controls.Button]::new()
        $btn.Content = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
        $btn.DataContext = $f.FullName
        $btn.Style = $window.FindResource('SidebarNavButtonStyle')
        if ($f.FullName -eq $script:CurrentManifestPath) {
            $btn.Tag = 'Selected'
        }
        $btn.Add_Click({
            param($sender, $e)
            Load-ManifestIntoForm $sender.DataContext
        })
        [void]$bucketManifestListPanel.Children.Add($btn)
        [void]$script:BucketManifestButtons.Add($btn)
    }

    if ($matched.Count -gt $maxShow) {
        $bucketSidebarFooterText.Text = "显示前 $maxShow / $($matched.Count) 个，输入关键词筛选"
    }
    elseif ([string]::IsNullOrWhiteSpace($kw)) {
        $bucketSidebarFooterText.Text = "共 $($allFiles.Count) 个软件清单"
    }
    else {
        $bucketSidebarFooterText.Text = "匹配 $($matched.Count) / $($allFiles.Count) 个"
    }
}

$bucketManifestFilterBox.Add_TextChanged({
    $bucketManifestFilterHint.Visibility = if ([string]::IsNullOrEmpty($bucketManifestFilterBox.Text)) { 'Visible' } else { 'Collapsed' }
    Refresh-BucketManifestList $bucketManifestFilterBox.Text
})

function Open-BucketRepoFolder {
    param([string]$FolderPath)
    if ([string]::IsNullOrWhiteSpace($FolderPath) -or -not (Test-Path -LiteralPath $FolderPath)) { return }
    $script:BucketRepoDir = $FolderPath
    $bucketRepoPathText.Text = $FolderPath
    Refresh-BucketManifestList
    Append-BucketLog "已打开 Bucket 仓库：$FolderPath"
}

function Initialize-ScoopBucketRepo {
    param(
        [string]$TargetDir,
        [string]$BucketName,
        [string]$RemoteUrl
    )

    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    foreach ($sub in @('bucket', 'deprecated', 'scripts', '.github\workflows')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $TargetDir $sub))
    }

    [System.IO.File]::WriteAllText((Join-Path $TargetDir 'deprecated\.gitkeep'), '', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $TargetDir 'scripts\.gitkeep'), '', $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $TargetDir '.gitignore'), "*.sublime-workspace`n*~`n._*`npage.html`ncheckver-*.html`n", $utf8NoBom)

    $addCmd = if (-not [string]::IsNullOrWhiteSpace($RemoteUrl)) {
        "scoop bucket add $BucketName $($RemoteUrl -replace '\.git$', '')"
    } else {
        "scoop bucket add $BucketName <你的GitHub仓库URL>"
    }

    $readmeText = @"
# $BucketName

个人 Scoop 软件源（Bucket），基于官方 [ScoopInstaller/BucketTemplate](https://github.com/ScoopInstaller/BucketTemplate) 骨架生成。

## 添加方法

``````powershell
$addCmd
``````
"@
    [System.IO.File]::WriteAllText((Join-Path $TargetDir 'README.md'), $readmeText, $utf8NoBom)

    $excavatorYml = @'
name: Excavator

on:
  workflow_dispatch:
  schedule:
    # run every 4 hours
    - cron: '20 */4 * * *'

permissions:
  contents: write

jobs:
  excavate:
    name: Excavate
    runs-on: windows-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4
      - name: Excavate
        uses: ScoopInstaller/GithubActions@v3
        env:
          SKIP_UPDATED: 1
'@
    [System.IO.File]::WriteAllText((Join-Path $TargetDir '.github\workflows\excavator.yml'), $excavatorYml, $utf8NoBom)

    $ciYml = @'
name: CI

on:
  push:
    branches:
      - 'main'
      - 'master'
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  test:
    name: Test
    runs-on: windows-latest
    steps:
      - name: Checkout Bucket
        uses: actions/checkout@v4
        with:
          fetch-depth: 2
          path: 'my_bucket'
      - name: Checkout Scoop
        uses: actions/checkout@v4
        with:
          repository: ScoopInstaller/Scoop
          path: 'scoop_core'
      - name: Validate JSON
        shell: pwsh
        run: |
          Get-ChildItem .\my_bucket\bucket\*.json | ForEach-Object {
            Get-Content $_.FullName -Raw | ConvertFrom-Json | Out-Null
            Write-Output "OK: $($_.Name)"
          }
'@
    [System.IO.File]::WriteAllText((Join-Path $TargetDir '.github\workflows\ci.yml'), $ciYml, $utf8NoBom)

    if ((Get-Command git -ErrorAction SilentlyContinue) -and -not (Test-Path -LiteralPath (Join-Path $TargetDir '.git'))) {
        try {
            $null = & git -C $TargetDir init -b main 2>&1
            if (-not [string]::IsNullOrWhiteSpace($RemoteUrl)) {
                $null = & git -C $TargetDir remote add origin $RemoteUrl 2>&1
            }
        }
        catch {
        }
    }
}

function Show-NewBucketDialog {
    $dlg = [System.Windows.Window]::new()
    $dlg.Title = '新建 Scoop Bucket 仓库'
    $dlg.Width = 490
    $dlg.SizeToContent = 'Height'
    $dlg.WindowStartupLocation = 'CenterOwner'
    $dlg.Owner = $window
    $dlg.ResizeMode = 'NoResize'
    $dlg.WindowStyle = 'None'
    $dlg.BorderThickness = [System.Windows.Thickness]::new(1)
    $dlg.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CBD5E1')
    $dlg.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F8FAFC')
    $dlg.FontFamily = $window.FontFamily
    try { $dlg.Icon = $window.Icon } catch {}

    $chrome = [System.Windows.Shell.WindowChrome]::new()
    $chrome.CaptionHeight = 38
    $chrome.GlassFrameThickness = [System.Windows.Thickness]::new(0)
    $chrome.CornerRadius = [System.Windows.CornerRadius]::new(0)
    $chrome.UseAeroCaptionButtons = $false
    [System.Windows.Shell.WindowChrome]::SetWindowChrome($dlg, $chrome)

    $dlg.Add_SourceInitialized({
        try {
            $h = [System.Windows.Interop.WindowInteropHelper]::new($dlg).Handle
            if ($h -ne [IntPtr]::Zero) {
                $cp = 2
                [void][Win11Dwm]::DwmSetWindowAttribute($h, 33, [ref]$cp, 4)
            }
        }
        catch {
        }
    })

    $root = [System.Windows.Controls.StackPanel]::new()

    # Custom Title Bar
    $header = [System.Windows.Controls.Grid]::new()
    $header.Height = 38
    $header.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
    $titleTb = [System.Windows.Controls.TextBlock]::new()
    $titleTb.Text = '新建 Scoop Bucket 仓库'
    $titleTb.FontSize = 13.5
    $titleTb.FontWeight = [System.Windows.FontWeights]::Bold
    $titleTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0F172A')
    $titleTb.VerticalAlignment = 'Center'
    $titleTb.Margin = [System.Windows.Thickness]::new(16, 0, 0, 0)
    [void]$header.Children.Add($titleTb)

    $closeDlgBtn = [System.Windows.Controls.Button]::new()
    $closeDlgBtn.Style = $window.FindResource('CloseButtonStyle')
    $closeDlgBtn.HorizontalAlignment = 'Right'
    $closeDlgBtn.Width = 42
    $closePath = [System.Windows.Shapes.Path]::new()
    $closePath.Data = [System.Windows.Media.Geometry]::Parse('M 0.5,0.5 L 9.5,9.5 M 9.5,0.5 L 0.5,9.5')
    $closePath.Width = 10
    $closePath.Height = 10
    $closePath.StrokeThickness = 1.1
    $closePath.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#475569')
    $closeDlgBtn.Content = $closePath
    $closeDlgBtn.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })
    [void]$header.Children.Add($closeDlgBtn)
    [void]$root.Children.Add($header)

    $sp = [System.Windows.Controls.StackPanel]::new()
    $sp.Margin = [System.Windows.Thickness]::new(18, 14, 18, 18)

    $l1 = [System.Windows.Controls.TextBlock]::new()
    $l1.Text = 'Bucket 名称（例如 my-bucket）'
    $l1.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#334155')
    $l1.FontSize = 12.5
    $l1.FontWeight = [System.Windows.FontWeights]::SemiBold
    $l1.Margin = [System.Windows.Thickness]::new(0, 0, 0, 6)
    [void]$sp.Children.Add($l1)

    $nameBox = [System.Windows.Controls.TextBox]::new()
    $nameBox.Style = $window.FindResource('ModernInputStyle')
    $nameBox.Text = 'my-scoop-bucket'
    $nameBox.Margin = [System.Windows.Thickness]::new(0, 0, 0, 14)
    [void]$sp.Children.Add($nameBox)

    $l2 = [System.Windows.Controls.TextBlock]::new()
    $l2.Text = 'GitHub 仓库地址（可选，如 https://github.com/用户名/仓库名.git）'
    $l2.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#334155')
    $l2.FontSize = 12.5
    $l2.FontWeight = [System.Windows.FontWeights]::SemiBold
    $l2.TextWrapping = 'Wrap'
    $l2.Margin = [System.Windows.Thickness]::new(0, 0, 0, 6)
    [void]$sp.Children.Add($l2)

    $urlBox = [System.Windows.Controls.TextBox]::new()
    $urlBox.Style = $window.FindResource('ModernInputStyle')
    $urlBox.Margin = [System.Windows.Thickness]::new(0, 0, 0, 18)
    [void]$sp.Children.Add($urlBox)

    $btnPanel = [System.Windows.Controls.StackPanel]::new()
    $btnPanel.Orientation = 'Horizontal'
    $btnPanel.HorizontalAlignment = 'Right'

    $okBtn = [System.Windows.Controls.Button]::new()
    $okBtn.Content = '选择文件夹并创建'
    $okBtn.Style = $window.FindResource('PrimaryButtonStyle')
    $okBtn.Margin = [System.Windows.Thickness]::new(0, 0, 10, 0)
    $okBtn.Add_Click({ $dlg.DialogResult = $true; $dlg.Close() })

    $cancelBtn = [System.Windows.Controls.Button]::new()
    $cancelBtn.Content = '取消'
    $cancelBtn.Style = $window.FindResource('SecondaryButtonStyle')
    $cancelBtn.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })

    [void]$btnPanel.Children.Add($okBtn)
    [void]$btnPanel.Children.Add($cancelBtn)
    [void]$sp.Children.Add($btnPanel)
    [void]$root.Children.Add($sp)
    $dlg.Content = $root

    if ($dlg.ShowDialog() -ne $true) { return }

    $bName = Normalize-ScoopAppName $nameBox.Text
    if ([string]::IsNullOrWhiteSpace($bName)) { $bName = 'my-scoop-bucket' }
    $rUrl = $urlBox.Text.Trim()

    $fbd = [System.Windows.Forms.FolderBrowserDialog]::new()
    $fbd.Description = '请选择用于存放新建 Bucket 仓库的本地文件夹'
    if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    Initialize-ScoopBucketRepo -TargetDir $fbd.SelectedPath -BucketName $bName -RemoteUrl $rUrl
    Open-BucketRepoFolder $fbd.SelectedPath
    Clear-ManifestForm
    Append-BucketLog "已生成官方骨架结构（含 bucket/、README.md、.github/workflows/）！"
}

function Compute-LocalFileSha256 {
    param([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath)) { return '' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        $hashBytes = $sha.ComputeHash($fs)
        return ([BitConverter]::ToString($hashBytes) -replace '-', '').ToLowerInvariant()
    }
    finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

function Apply-HashToTarget {
    param(
        [string]$HashValue,
        [ValidateSet('Universal', '64bit', '32bit')][string]$Target = 'Universal'
    )
    if ($Target -eq '64bit') { $bmHash64Box.Text = $HashValue }
    elseif ($Target -eq '32bit') { $bmHash32Box.Text = $HashValue }
    else { $bmHashBox.Text = $HashValue }
}

function Start-DownloadAndHash {
    param(
        [string]$Url,
        [ValidateSet('Universal', '64bit', '32bit')][string]$Target = 'Universal'
    )

    $u = $Url.Trim()
    if ([string]::IsNullOrWhiteSpace($u)) {
        [void](Show-ModernDialog -Title '提示' -Message '请先填写下载直链 URL。' -Kind 'Information')
        return
    }
    # Strip Scoop #/rename suffix for downloading
    $cleanUrl = ($u -split '#/')[0]
    $tmpFile = Join-Path ([System.IO.Path]::GetTempPath()) ("scoop_hash_" + [Guid]::NewGuid().ToString('N'))

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    }
    catch {
    }

    $wc = [System.Net.WebClient]::new()
    $wc.Headers.Add('User-Agent', 'ScoopHelper/1.1')
    $bmHashStatusText.Text = '正在下载并计算 SHA256...'
    $bmCalcHashBtn.IsEnabled = $false
    $bmCalcHash64Btn.IsEnabled = $false
    $bmCalcHash32Btn.IsEnabled = $false

    $wc.Add_DownloadProgressChanged({
        param($sender, $e)
        $bmHashStatusText.Text = "正在下载：$($e.ProgressPercentage)% ($($e.BytesReceived) bytes)"
    })

    $wc.Add_DownloadFileCompleted({
        param($sender, $e)
        try {
            if ($null -ne $e.Error) {
                $bmHashStatusText.Text = "下载失败：$($e.Error.Message)"
                Append-BucketLog "下载算哈希失败：$($e.Error.Message)"
            }
            else {
                $h = Compute-LocalFileSha256 $tmpFile
                Apply-HashToTarget -HashValue $h -Target $Target
                $bmHashStatusText.Text = "SHA256 计算完成：$($h.Substring(0, 16))..."
                Append-BucketLog "已自动计算 SHA256 ($Target)：$h"
            }
        }
        finally {
            $bmCalcHashBtn.IsEnabled = $true
            $bmCalcHash64Btn.IsEnabled = $true
            $bmCalcHash32Btn.IsEnabled = $true
            if (Test-Path -LiteralPath $tmpFile) {
                Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
            }
            $sender.Dispose()
        }
    })

    $wc.DownloadFileAsync([Uri]$cleanUrl, $tmpFile)
}

function Save-CurrentManifest {
    if ([string]::IsNullOrWhiteSpace($script:BucketRepoDir) -or -not (Test-Path -LiteralPath $script:BucketRepoDir)) {
        [void](Show-ModernDialog -Title '未选择 Bucket' -Message '请先在左侧「+ 新建仓库」或「打开仓库」。' -Kind 'Warning')
        return $null
    }

    $normName = Normalize-ScoopAppName $bmAppNameBox.Text
    if ([string]::IsNullOrWhiteSpace($normName)) {
        [void](Show-ModernDialog -Title '缺少参数' -Message '请填写「软件名称」。' -Kind 'Warning')
        return $null
    }
    if ($bmAppNameBox.Text.Trim() -ne $normName) {
        $script:SuppressBucketPreview = $true
        $bmAppNameBox.Text = $normName
        $script:SuppressBucketPreview = $false
        Update-BucketJsonPreview
    }

    $bucketSub = Join-Path $script:BucketRepoDir 'bucket'
    [void][System.IO.Directory]::CreateDirectory($bucketSub)
    $outPath = Join-Path $bucketSub "$normName.json"
    $isNew = -not (Test-Path -LiteralPath $outPath)

    $jsonText = ConvertTo-ScoopJson (Build-ManifestObject)
    [System.IO.File]::WriteAllText($outPath, ($jsonText + "`n"), [System.Text.UTF8Encoding]::new($false))

    $script:CurrentManifestPath = $outPath
    $bmEditingFileText.Text = "正在编辑：bucket\$normName.json"
    if ([string]::IsNullOrWhiteSpace($bmCommitMsgBox.Text)) {
        $ver = $bmVersionBox.Text.Trim()
        $bmCommitMsgBox.Text = if ($isNew) { "feat: add $normName $ver" } else { "chore: update $normName $ver" }
    }
    Refresh-BucketManifestList
    Append-BucketLog "已保存：$outPath"
    return $outPath
}

function Start-BucketBackgroundCommand {
    param(
        [string]$Title,
        [string]$WorkingDir,
        [string]$CommandLine
    )

    if ($script:BucketBusy) {
        Append-BucketLog '已有任务正在运行，请稍候...'
        return
    }

    $script:BucketBusy = $true
    $bmTestInstallBtn.IsEnabled = $false
    $bmGitPushBtn.IsEnabled = $false
    Append-BucketLog "> $Title"

    $tmpLog = Join-Path ([System.IO.Path]::GetTempPath()) ("scoop_bm_" + [Guid]::NewGuid().ToString('N') + ".log")
    $logLit = ConvertTo-PowerShellSingleQuotedString $tmpLog
    $dirLit = ConvertTo-PowerShellSingleQuotedString $WorkingDir

$scriptBody = @"
`$ErrorActionPreference = 'Continue'
`$ProgressPreference = 'SilentlyContinue'
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    `$OutputEncoding = [System.Text.Encoding]::UTF8
}
catch {
}
Set-Location -LiteralPath $dirLit
try {
    & {
        $CommandLine
    } *>&1 | Out-String -Stream -Width 180 | ForEach-Object {
        `$l = [regex]::Replace(`$_.TrimEnd("``r", "``n"), '\x1B\[[0-9;?]*[ -/]*[@-~]', '')
        Add-Content -LiteralPath $logLit -Encoding UTF8 -Value `$l
    }
    if (`$null -ne `$LASTEXITCODE) { exit `$LASTEXITCODE }
    exit 0
}
catch {
    Add-Content -LiteralPath $logLit -Encoding UTF8 -Value `$_.Exception.ToString()
    exit 1
}
"@

    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($scriptBody))
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true

    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $psi
    [void]$proc.Start()

    $pos = 0L
    $bmTimer = [System.Windows.Threading.DispatcherTimer]::new()
    $bmTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $bmTimer.Tag = @{ Proc = $proc; Log = $tmpLog; Pos = 0L }
    $bmTimer.Add_Tick({
        param($sender, $e)
        $state = $sender.Tag
        if (Test-Path -LiteralPath $state.Log) {
            try {
                $fs = [System.IO.File]::Open($state.Log, 'Open', 'Read', 'ReadWrite')
                if ($fs.Length -gt $state.Pos) {
                    [void]$fs.Seek($state.Pos, 'Begin')
                    $sr = [System.IO.StreamReader]::new($fs, [System.Text.Encoding]::UTF8, $true, 4096, $true)
                    $txt = $sr.ReadToEnd()
                    $state.Pos = $fs.Position
                    $sr.Dispose()
                    if (-not [string]::IsNullOrWhiteSpace($txt)) {
                        Append-BucketLog ($txt.TrimEnd("`r", "`n"))
                    }
                }
                $fs.Dispose()
            }
            catch {
            }
        }

        if ($state.Proc.HasExited) {
            $sender.Stop()
            $code = $state.Proc.ExitCode
            $state.Proc.Dispose()
            if (Test-Path -LiteralPath $state.Log) {
                Remove-Item -LiteralPath $state.Log -Force -ErrorAction SilentlyContinue
            }
            Append-BucketLog "完成（退出代码：$code）"
            $script:BucketBusy = $false
            $bmTestInstallBtn.IsEnabled = $true
            $bmGitPushBtn.IsEnabled = $true
        }
    })
    $bmTimer.Start()
}

# Wire Bucket Studio events
$newBucketBtn.Add_Click({ Show-NewBucketDialog })

$openBucketBtn.Add_Click({
    $fbd = [System.Windows.Forms.FolderBrowserDialog]::new()
    $fbd.Description = '请选择本地已有的 Scoop Bucket 仓库文件夹'
    if ($fbd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        Open-BucketRepoFolder $fbd.SelectedPath
    }
})

$newManifestBtn.Add_Click({ Clear-ManifestForm })

$bmArchModeBox.Add_SelectionChanged({
    if ($bmArchModeBox.SelectedIndex -eq 1) {
        $bmUniversalPanel.Visibility = 'Collapsed'
        $bmSplitArchPanel.Visibility = 'Visible'
    }
    else {
        $bmUniversalPanel.Visibility = 'Visible'
        $bmSplitArchPanel.Visibility = 'Collapsed'
    }
    Update-BucketJsonPreview
})

$bmUpdateModeBox.Add_SelectionChanged({
    $bmGitHubUpdatePanel.Visibility = if ($bmUpdateModeBox.SelectedIndex -eq 1) { 'Visible' } else { 'Collapsed' }
    $bmRegexUpdatePanel.Visibility = if ($bmUpdateModeBox.SelectedIndex -eq 2) { 'Visible' } else { 'Collapsed' }
    Update-BucketJsonPreview
})

$bmGenAutoUrlBtn.Add_Click({
    $ver = $bmVersionBox.Text.Trim()
    $srcUrl = if ($bmArchModeBox.SelectedIndex -eq 1) { $bmUrl64Box.Text.Trim() } else { $bmUrlBox.Text.Trim() }
    if (-not [string]::IsNullOrWhiteSpace($srcUrl) -and -not [string]::IsNullOrWhiteSpace($ver)) {
        $bmGhAutoUrlBox.Text = $srcUrl.Replace($ver, '$version')
    }
    elseif (-not [string]::IsNullOrWhiteSpace($srcUrl)) {
        $bmGhAutoUrlBox.Text = $srcUrl
    }
})

$bmTestRegexBtn.Add_Click({
    $u = $bmRegexUrlBox.Text.Trim()
    $pat = $bmRegexPatternBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($u) -or [string]::IsNullOrWhiteSpace($pat)) {
        $bmRegexResultText.Text = '请先填写检测网页 URL 和正则表达式。'
        return
    }
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
    $bmRegexResultText.Text = '正在抓取网页测试...'
    $bmTestRegexBtn.IsEnabled = $false

    $wc = [System.Net.WebClient]::new()
    $wc.Encoding = [System.Text.Encoding]::UTF8
    $wc.Headers.Add('User-Agent', 'ScoopHelper/1.1')
    $wc.Add_DownloadStringCompleted({
        param($sender, $e)
        try {
            if ($null -ne $e.Error) {
                $bmRegexResultText.Text = "抓取失败：$($e.Error.Message)"
            }
            else {
                $m = [regex]::Match($e.Result, $pat)
                if ($m.Success) {
                    $ver = if ($m.Groups.Count -gt 1) { $m.Groups[1].Value } else { $m.Value }
                    $bmRegexResultText.Text = "匹配成功！提取到版本号：$ver"
                }
                else {
                    $bmRegexResultText.Text = '未匹配到任何内容，请调整正则表达式。'
                }
            }
        }
        finally {
            $bmTestRegexBtn.IsEnabled = $true
            $sender.Dispose()
        }
    })
    $wc.DownloadStringAsync([Uri]$u)
})

$bmCalcHashBtn.Add_Click({ Start-DownloadAndHash -Url $bmUrlBox.Text -Target 'Universal' })
$bmCalcHash64Btn.Add_Click({ Start-DownloadAndHash -Url $bmUrl64Box.Text -Target '64bit' })
$bmCalcHash32Btn.Add_Click({ Start-DownloadAndHash -Url $bmUrl32Box.Text -Target '32bit' })

$bmPickLocalHashBtn.Add_Click({
    $dlg = [Microsoft.Win32.OpenFileDialog]::new()
    $dlg.Title = '选择本地安装包计算 SHA256'
    $dlg.Filter = '安装包 (*.zip;*.7z;*.exe;*.msi)|*.zip;*.7z;*.exe;*.msi|所有文件 (*.*)|*.*'
    if ($dlg.ShowDialog() -eq $true) {
        $h = Compute-LocalFileSha256 $dlg.FileName
        $target = if ($bmArchModeBox.SelectedIndex -eq 1) { '64bit' } else { 'Universal' }
        Apply-HashToTarget -HashValue $h -Target $target
        $bmHashStatusText.Text = "已计算 $([System.IO.Path]::GetFileName($dlg.FileName)) 的 SHA256"
        Append-BucketLog "本地文件 SHA256 ($target)：$h"
    }
})

$bmHashDropCard.Add_DragOver({
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $e.Effects = [System.Windows.DragDropEffects]::Copy
    }
    else {
        $e.Effects = [System.Windows.DragDropEffects]::None
    }
    $e.Handled = $true
})

$bmHashDropCard.Add_Drop({
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $files = $e.Data.GetData([System.Windows.DataFormats]::FileDrop)
        if ($files -and $files.Count -gt 0 -and (Test-Path -LiteralPath $files[0] -PathType Leaf)) {
            $h = Compute-LocalFileSha256 $files[0]
            $target = if ($bmArchModeBox.SelectedIndex -eq 1) { '64bit' } else { 'Universal' }
            Apply-HashToTarget -HashValue $h -Target $target
            $bmHashStatusText.Text = "已拖入计算 $([System.IO.Path]::GetFileName($files[0])) 的 SHA256"
            Append-BucketLog "拖入文件 SHA256 ($target)：$h"
        }
    }
})

foreach ($tb in @($bmAppNameBox, $bmVersionBox, $bmDescBox, $bmHomepageBox, $bmUrlBox, $bmHashBox, $bmUrl64Box, $bmHash64Box, $bmUrl32Box, $bmHash32Box, $bmExtractDirBox, $bmBinBox, $bmShortcutsBox, $bmPersistBox, $bmGhRepoBox, $bmGhAutoUrlBox, $bmRegexUrlBox, $bmRegexPatternBox, $bmRegexAutoUrlBox)) {
    $tb.Add_TextChanged({ Update-BucketJsonPreview })
}
$bmLicenseBox.Add_SelectionChanged({ Update-BucketJsonPreview })
$bmLicenseBox.AddHandler([System.Windows.Controls.Primitives.TextBoxBase]::TextChangedEvent, [System.Windows.RoutedEventHandler]{ Update-BucketJsonPreview })

$bmCopyJsonBtn.Add_Click({
    Update-BucketJsonPreview
    if (-not [string]::IsNullOrWhiteSpace($bmJsonPreviewBox.Text)) {
        [System.Windows.Clipboard]::SetText($bmJsonPreviewBox.Text)
        Append-BucketLog '已复制 JSON 到剪贴板。'
    }
})

$bmSaveJsonBtn.Add_Click({
    [void](Save-CurrentManifest)
})

$bmTestInstallBtn.Add_Click({
    $savedPath = Save-CurrentManifest
    if ([string]::IsNullOrWhiteSpace($savedPath)) { return }
    $lit = ConvertTo-PowerShellSingleQuotedString $savedPath
    Start-BucketBackgroundCommand -Title "scoop install $savedPath" -WorkingDir $script:BucketRepoDir -CommandLine "scoop install $lit"
})

$bmGitPushBtn.Add_Click({
    if ([string]::IsNullOrWhiteSpace($script:BucketRepoDir) -or -not (Test-Path -LiteralPath $script:BucketRepoDir)) {
        [void](Show-ModernDialog -Title '未选择 Bucket' -Message '请先打开或新建一个 Bucket 仓库。' -Kind 'Warning')
        return
    }
    if (-not (Test-Path -LiteralPath (Join-Path $script:BucketRepoDir '.git'))) {
        [void](Show-ModernDialog -Title '无法推送' -Message '该目录尚未初始化 Git 仓库，或未关联远程地址。' -Kind 'Warning')
        return
    }
    $msg = $bmCommitMsgBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($msg)) {
        $msg = 'chore: update bucket manifests'
    }
    $msgLit = ConvertTo-PowerShellSingleQuotedString $msg
    Start-BucketBackgroundCommand -Title "git add . && git commit && git push" -WorkingDir $script:BucketRepoDir -CommandLine "`$env:GIT_TERMINAL_PROMPT='0'; git add .; git commit -m $msgLit; git push"
})

$window.Add_Loaded({
    Build-SidebarNav
    Update-InputHints
    Select-Command $script:Commands[0]
    Update-BucketJsonPreview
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
