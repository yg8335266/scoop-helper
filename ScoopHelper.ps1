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
$script:ConfigPath = Join-Path $script:BaseDir 'scoop-helper-config.json'
$script:RecentBuckets = New-Object System.Collections.Generic.List[string]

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
        Background="#FFFFFF"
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
                        <Border x:Name="ThumbBd" Background="#D4D4D8" CornerRadius="3" Margin="1"/>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="ThumbBd" Property="Background" Value="#A1A1AA"/>
                            </Trigger>
                            <Trigger Property="IsDragging" Value="True">
                                <Setter TargetName="ThumbBd" Property="Background" Value="#71717A"/>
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
            <Setter Property="Foreground" Value="#52525B"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="Margin" Value="10,1.5,10,1.5"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}">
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
                                <Setter TargetName="Bd" Property="Background" Value="#F4F4F5"/>
                                <Setter Property="Foreground" Value="#18181B"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="Selected">
                                <Setter TargetName="Bd" Property="Background" Value="#EFF6FF"/>
                                <Setter TargetName="AccentBar" Property="Background" Value="#2563EB"/>
                                <Setter Property="Foreground" Value="#1D4ED8"/>
                                <Setter Property="FontWeight" Value="SemiBold"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="RecentBucketButtonStyle" TargetType="Button">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#3F3F46"/>
            <Setter Property="BorderBrush" Value="#E4E4E7"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="9,5"/>
            <Setter Property="Margin" Value="0,0,0,4"/>
            <Setter Property="HorizontalContentAlignment" Value="Left"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#F4F4F5"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#D4D4D8"/>
                            </Trigger>
                            <Trigger Property="Tag" Value="Selected">
                                <Setter TargetName="Bd" Property="Background" Value="#2563EB"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#2563EB"/>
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
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#1D4ED8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="#93C5FD"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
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
            <Setter Property="Foreground" Value="#18181B"/>
            <Setter Property="BorderBrush" Value="#E4E4E7"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,7"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#F4F4F5"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#D4D4D8"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="#FAFAFA"/>
                                <Setter Property="Foreground" Value="#A1A1AA"/>
                                <Setter Property="Cursor" Value="Arrow"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ModernInputStyle" TargetType="TextBox">
            <Setter Property="Background" Value="#FFFFFF"/>
            <Setter Property="Foreground" Value="#111827"/>
            <Setter Property="BorderBrush" Value="#E4E4E7"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8">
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
            <Setter Property="Foreground" Value="#111827"/>
            <Setter Property="BorderBrush" Value="#E4E4E7"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,6"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="FontFamily" Value="Consolas"/>
            <Setter Property="AcceptsReturn" Value="True"/>
            <Setter Property="VerticalScrollBarVisibility" Value="Auto"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="2">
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
            <Setter Property="Foreground" Value="#111827"/>
            <Setter Property="BorderBrush" Value="#E4E4E7"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,6"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="MinHeight" Value="32"/>
            <Setter Property="SnapsToDevicePixels" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8"/>
                            <ToggleButton Focusable="False" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}" ClickMode="Press" Background="Transparent" BorderThickness="0" Cursor="Hand">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Grid Background="Transparent">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="28"/>
                                            </Grid.ColumnDefinitions>
                                            <Path Grid.Column="1" Data="M 0,0 L 4,4 L 8,0" Stroke="#71717A" StrokeThickness="1.4" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                        </Grid>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter x:Name="ContentSite" IsHitTestVisible="False" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" Margin="10,0,28,0" VerticalAlignment="Center" HorizontalAlignment="Left"/>
                            <TextBox x:Name="PART_EditableTextBox" Style="{x:Null}" Background="Transparent" Foreground="{TemplateBinding Foreground}" BorderThickness="0" Padding="8,0" Margin="2,0,28,0" VerticalAlignment="Center" Visibility="Hidden" IsReadOnly="{TemplateBinding IsReadOnly}"/>
                            <Popup x:Name="Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Slide">
                                <Grid MinWidth="{TemplateBinding ActualWidth}" MaxHeight="{TemplateBinding MaxDropDownHeight}" Margin="0,4,0,0">
                                    <Border Background="#FFFFFF" BorderBrush="#E4E4E7" BorderThickness="1" CornerRadius="8" Padding="3">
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
                                <Setter TargetName="Bd" Property="BorderBrush" Value="#D4D4D8"/>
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
            <Setter Property="Foreground" Value="#3F3F46"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" Background="Transparent">
                            <Border x:Name="Box" Width="17" Height="17" CornerRadius="4" Background="#FFFFFF" BorderBrush="#D4D4D8" BorderThickness="1.2" VerticalAlignment="Center" Margin="0,0,8,0">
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
        <Border Grid.Column="0" Background="#FAFAFA" BorderBrush="#E4E4E7" BorderThickness="0,0,1,0">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <!-- Brand Header + Mode Switcher -->
                <StackPanel Grid.Row="0" Margin="16,16,16,12">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="2,0,0,14">
                        <Image x:Name="BrandLogoImg" Width="28" Height="28" Margin="0,0,10,0" RenderOptions.BitmapScalingMode="HighQuality"/>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="Scoop 助手" Foreground="#111827" FontSize="15.5" FontWeight="Bold"/>
                            <TextBlock Text="Windows 软件包管理" Foreground="#71717A" FontSize="11"/>
                        </StackPanel>
                    </StackPanel>

                    <!-- Mode Segmented Switcher -->
                    <Border Background="#F4F4F5" CornerRadius="8" Padding="3" BorderBrush="#E4E4E7" BorderThickness="1">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Button x:Name="ModeCommandsBtn" Grid.Column="0" Content="日常命令" Height="28" FontSize="12" FontWeight="SemiBold" Cursor="Hand" BorderThickness="0" Background="#FFFFFF" Foreground="#111827">
                                <Button.Resources>
                                    <Style TargetType="Border"><Setter Property="CornerRadius" Value="6"/></Style>
                                </Button.Resources>
                            </Button>
                            <Button x:Name="ModeBucketBtn" Grid.Column="1" Content="Bucket 制作" Height="28" FontSize="12" FontWeight="Normal" Cursor="Hand" BorderThickness="0" Background="Transparent" Foreground="#71717A">
                                <Button.Resources>
                                    <Style TargetType="Border"><Setter Property="CornerRadius" Value="6"/></Style>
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
                    <Border Grid.Row="0" Margin="12,0,12,10" Background="#FFFFFF" CornerRadius="8" BorderBrush="#E4E4E7" BorderThickness="1">
                        <Grid>
                            <TextBox x:Name="SidebarFilterBox" Background="Transparent" Foreground="#111827" CaretBrush="#18181B" BorderThickness="0" Padding="10,6" FontSize="12"/>
                            <TextBlock x:Name="SidebarFilterHint" Text="筛选命令..." Foreground="#A1A1AA" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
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
                    <Border Grid.Row="2" BorderBrush="#E4E4E7" BorderThickness="0,1,0,0" Padding="14,10">
                        <TextBlock x:Name="SidebarFooterText" Text="共 23 项常用操作" Foreground="#71717A" FontSize="11"/>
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
                                <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="7"/></Style></Button.Resources>
                            </Button>
                            <Button x:Name="OpenBucketBtn" Grid.Column="2" Content="打开仓库" Height="30" Background="#FFFFFF" Foreground="#18181B" BorderBrush="#E4E4E7" BorderThickness="1" FontSize="12" Cursor="Hand">
                                <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="7"/></Style></Button.Resources>
                            </Button>
                        </Grid>
                        <TextBlock x:Name="BucketRepoPathText" Text="尚未打开 Bucket 仓库" Foreground="#71717A" FontSize="11" TextTrimming="CharacterEllipsis" Margin="2,2,2,0"/>
                        <StackPanel x:Name="RecentBucketsSection" Visibility="Collapsed" Margin="0,8,0,0">
                            <TextBlock Text="最近打开" Foreground="#A1A1AA" FontSize="10.5" FontWeight="Bold" Margin="2,0,0,4"/>
                            <StackPanel x:Name="RecentBucketsPanel"/>
                        </StackPanel>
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
                            <TextBlock Text="软件清单 (bucket/*.json)" Foreground="#A1A1AA" FontSize="11" FontWeight="Bold" VerticalAlignment="Center" Margin="4,0,0,0"/>
                            <Button x:Name="NewManifestBtn" Grid.Column="1" Content="+ 新建清单" Padding="8,3" Background="#F4F4F5" Foreground="#18181B" BorderBrush="#E4E4E7" BorderThickness="1" FontSize="11" FontWeight="SemiBold" Cursor="Hand">
                                <Button.Resources><Style TargetType="Border"><Setter Property="CornerRadius" Value="5"/></Style></Button.Resources>
                            </Button>
                        </Grid>
                        <Border Grid.Row="1" Background="#FFFFFF" CornerRadius="8" BorderBrush="#E4E4E7" BorderThickness="1">
                            <Grid>
                                <TextBox x:Name="BucketManifestFilterBox" Background="Transparent" Foreground="#111827" CaretBrush="#18181B" BorderThickness="0" Padding="10,5" FontSize="12"/>
                                <TextBlock x:Name="BucketManifestFilterHint" Text="筛选软件..." Foreground="#A1A1AA" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                            </Grid>
                        </Border>
                    </Grid>

                    <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="0,0,2,0">
                        <ScrollViewer.Resources>
                            <Style TargetType="ScrollBar" BasedOn="{StaticResource DarkScrollBarStyle}"/>
                        </ScrollViewer.Resources>
                        <StackPanel x:Name="BucketManifestListPanel" Margin="0,0,0,12"/>
                    </ScrollViewer>

                    <Border Grid.Row="3" BorderBrush="#E4E4E7" BorderThickness="0,1,0,0" Padding="14,10">
                        <TextBlock x:Name="BucketSidebarFooterText" Text="支持拖拽 .zip/.exe 算哈希" Foreground="#71717A" FontSize="11"/>
                    </Border>
                </Grid>
            </Grid>
        </Border>

        <!-- Right Column: Custom TitleBar + Main Content -->
        <Grid Grid.Column="1" Background="#FFFFFF">
            <Grid.RowDefinitions>
                <RowDefinition Height="38"/>
                <RowDefinition Height="*"/>
            </Grid.RowDefinitions>

            <!-- Integrated Caption Bar -->
            <Grid Grid.Row="0" Background="#FFFFFF">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="20,0,0,0" IsHitTestVisible="False">
                    <TextBlock Text="Scoop 助手" Foreground="#A1A1AA" FontSize="12" VerticalAlignment="Center"/>
                    <TextBlock Text=" / " Foreground="#D4D4D8" FontSize="12" VerticalAlignment="Center"/>
                    <TextBlock x:Name="HeaderBreadcrumbText" Text="日常命令" Foreground="#111827" FontSize="12" FontWeight="SemiBold" VerticalAlignment="Center"/>
                </StackPanel>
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
                            <TextBlock x:Name="CommandTitleText" Text="搜索软件" FontSize="21" FontWeight="Bold" Foreground="#111827" VerticalAlignment="Center"/>
                            <Border x:Name="CategoryBadge" Background="#EFF6FF" CornerRadius="999" Padding="10,3.5" Margin="12,0,0,0" VerticalAlignment="Center">
                                <TextBlock x:Name="CategoryBadgeText" Text="软件管理" Foreground="#1D4ED8" FontSize="11" FontWeight="SemiBold"/>
                            </Border>
                            <Border x:Name="DangerBadge" Background="#FEF3C7" CornerRadius="999" Padding="10,3.5" Margin="8,0,0,0" VerticalAlignment="Center" Visibility="Collapsed">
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
                        <!-- Card 0: Smart Search & Auto-Fill -->
                        <Border Background="#FAFAFA" BorderBrush="#E4E4E7" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,0,0,10">
                            <StackPanel>
                                <Grid Margin="0,0,0,8">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="Auto"/>
                                        <ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="智能搜索填充" FontSize="14" FontWeight="Bold" Foreground="#111827"/>
                                    <TextBlock Grid.Column="1" Text="搜索其他 Bucket 或 GitHub 项目，自动填充下方信息" Foreground="#71717A" FontSize="11.5" HorizontalAlignment="Right" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="8,0,0,0"/>
                                </Grid>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="8"/>
                                        <ColumnDefinition Width="132"/>
                                        <ColumnDefinition Width="8"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <Grid Grid.Column="0">
                                        <TextBox x:Name="BmAutoSearchBox" Style="{StaticResource ModernInputStyle}" Background="#FFFFFF"/>
                                        <TextBlock x:Name="BmAutoSearchHint" Text="输入软件名、owner/repo 或 GitHub 链接..." Foreground="#94A3B8" FontSize="12" IsHitTestVisible="False" VerticalAlignment="Center" Margin="12,0,0,0"/>
                                    </Grid>
                                    <ComboBox x:Name="BmAutoSearchSourceBox" Grid.Column="2" Style="{StaticResource ModernComboBoxStyle}" SelectedIndex="0">
                                        <ComboBoxItem Content="全部来源"/>
                                        <ComboBoxItem Content="仅其他 Bucket"/>
                                        <ComboBoxItem Content="仅 GitHub 项目"/>
                                    </ComboBox>
                                    <Button x:Name="BmAutoSearchBtn" Grid.Column="4" Content="搜索导入" Style="{StaticResource PrimaryButtonStyle}" Padding="14,6" FontSize="12.5"/>
                                </Grid>
                            </StackPanel>
                        </Border>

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

                                <Grid Margin="0,0,0,6">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="150"/><ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Text="解压目录" Foreground="#334155" FontSize="12.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                    <TextBox x:Name="BmExtractDirBox" Grid.Column="1" Style="{StaticResource ModernInputStyle}"/>
                                    <TextBlock x:Name="BmHashStatusText" Grid.Column="2" Text="压缩包内多套一层目录时填写" Foreground="#64748B" FontSize="11.5" VerticalAlignment="Center" Margin="10,0,0,0" TextTrimming="CharacterEllipsis"/>
                                </Grid>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="78"/><ColumnDefinition Width="*"/>
                                    </Grid.ColumnDefinitions>
                                    <CheckBox x:Name="BmInnoSetupCheckBox" Grid.Column="1" Content="InnoSetup 安装包自动解包 (innosetup: true)" Foreground="#334155" FontSize="12" VerticalAlignment="Center" Cursor="Hand" ToolTip="当下载的是 InnoSetup 格式的 .exe 安装包时勾选，Scoop 将自动调用 innounp 解包而不弹出安装向导"/>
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

$script:AppIconPngBase64 = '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'

function New-AppIconBitmap {
    param([int]$Size = 256)

    Add-Type -AssemblyName System.Drawing
    $bytes = [Convert]::FromBase64String($script:AppIconPngBase64)
    $ms = New-Object System.IO.MemoryStream(,$bytes)
    $src = [System.Drawing.Bitmap]::FromStream($ms)
    if ($Size -eq $src.Width -and $Size -eq $src.Height) {
        $clone = New-Object System.Drawing.Bitmap($src)
        $src.Dispose()
        $ms.Dispose()
        return $clone
    }
    $bmp = New-Object System.Drawing.Bitmap($Size, $Size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.DrawImage($src, 0, 0, $Size, $Size)
    $g.Dispose()
    $src.Dispose()
    $ms.Dispose()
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
    $appIconSource = New-AppIconSource
    $window.Icon = $appIconSource
    $brandLogoImg = $window.FindName('BrandLogoImg')
    if ($null -ne $brandLogoImg) { $brandLogoImg.Source = $appIconSource }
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
    $dlg.BorderBrush = $bc.ConvertFromString('#E4E4E7')
    $dlg.Background = $bc.ConvertFromString('#FFFFFF')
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
        $header.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#A1A1AA')
        $header.FontSize = 10.5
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

$headerBreadcrumbText = $window.FindName('HeaderBreadcrumbText')
$modeCommandsBtn = $window.FindName('ModeCommandsBtn')
$modeBucketBtn = $window.FindName('ModeBucketBtn')
$commandsSidebarPanel = $window.FindName('CommandsSidebarPanel')
$bucketSidebarPanel = $window.FindName('BucketSidebarPanel')
$commandsMainPanel = $window.FindName('CommandsMainPanel')
$bucketMainPanel = $window.FindName('BucketMainPanel')

$newBucketBtn = $window.FindName('NewBucketBtn')
$openBucketBtn = $window.FindName('OpenBucketBtn')
$bucketRepoPathText = $window.FindName('BucketRepoPathText')
$recentBucketsSection = $window.FindName('RecentBucketsSection')
$recentBucketsPanel = $window.FindName('RecentBucketsPanel')
$newManifestBtn = $window.FindName('NewManifestBtn')
$bucketManifestFilterBox = $window.FindName('BucketManifestFilterBox')
$bucketManifestFilterHint = $window.FindName('BucketManifestFilterHint')
$bucketManifestListPanel = $window.FindName('BucketManifestListPanel')
$bucketSidebarFooterText = $window.FindName('BucketSidebarFooterText')

$bmAutoSearchBox = $window.FindName('BmAutoSearchBox')
$bmAutoSearchHint = $window.FindName('BmAutoSearchHint')
$bmAutoSearchSourceBox = $window.FindName('BmAutoSearchSourceBox')
$bmAutoSearchBtn = $window.FindName('BmAutoSearchBtn')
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
$bmInnoSetupCheckBox = $window.FindName('BmInnoSetupCheckBox')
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
        if ($null -ne $headerBreadcrumbText) { $headerBreadcrumbText.Text = '日常命令' }

        $modeCommandsBtn.Background = $bc.ConvertFromString('#FFFFFF')
        $modeCommandsBtn.Foreground = $bc.ConvertFromString('#111827')
        $modeCommandsBtn.FontWeight = [System.Windows.FontWeights]::SemiBold
        $modeBucketBtn.Background = [System.Windows.Media.Brushes]::Transparent
        $modeBucketBtn.Foreground = $bc.ConvertFromString('#71717A')
        $modeBucketBtn.FontWeight = [System.Windows.FontWeights]::Normal
    }
    else {
        $commandsSidebarPanel.Visibility = 'Collapsed'
        $commandsMainPanel.Visibility = 'Collapsed'
        $bucketSidebarPanel.Visibility = 'Visible'
        $bucketMainPanel.Visibility = 'Visible'
        if ($null -ne $headerBreadcrumbText) { $headerBreadcrumbText.Text = 'Bucket 制作' }

        $modeBucketBtn.Background = $bc.ConvertFromString('#FFFFFF')
        $modeBucketBtn.Foreground = $bc.ConvertFromString('#111827')
        $modeBucketBtn.FontWeight = [System.Windows.FontWeights]::SemiBold
        $modeCommandsBtn.Background = [System.Windows.Media.Brushes]::Transparent
        $modeCommandsBtn.Foreground = $bc.ConvertFromString('#71717A')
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
    if ($bmInnoSetupCheckBox.IsChecked) {
        $obj['innosetup'] = $true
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
    $bmInnoSetupCheckBox.IsChecked = $false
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

function Apply-ManifestObjectToForm {
    param(
        [Parameter(Mandatory = $true)]$Manifest,
        [string]$AppName = '',
        [string]$HeaderLabel = '',
        [string]$CommitPrefix = 'chore: update'
    )

    $m = $Manifest
    $script:SuppressBucketPreview = $true
    if (-not [string]::IsNullOrWhiteSpace($HeaderLabel)) {
        $bmEditingFileText.Text = $HeaderLabel
    }
    $bmAppNameBox.Text = $AppName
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
    $bmInnoSetupCheckBox.IsChecked = ($m.innosetup -eq $true)

    $binLines = New-Object System.Collections.Generic.List[string]
    if ($null -ne $m.bin) {
        $binItems = @($m.bin)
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

    $bmCommitMsgBox.Text = "$CommitPrefix $AppName $($bmVersionBox.Text)".Trim()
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

    $script:CurrentManifestPath = $JsonPath
    $appName = [System.IO.Path]::GetFileNameWithoutExtension($JsonPath)
    Apply-ManifestObjectToForm -Manifest $m -AppName $appName -HeaderLabel "正在编辑：bucket\$appName.json"

    foreach ($b in $script:BucketManifestButtons) {
        $b.Tag = if ($b.DataContext -eq $JsonPath) { 'Selected' } else { $null }
    }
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

function Load-HelperConfig {
    if (-not (Test-Path -LiteralPath $script:ConfigPath)) { return $null }
    try {
        return ((Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8) | ConvertFrom-Json)
    }
    catch {
        return $null
    }
}

function Save-HelperConfig {
    param([string]$LastRepo)
    try {
        $cfg = [ordered]@{
            LastBucketRepo = $LastRepo
            RecentBuckets  = @($script:RecentBuckets)
        }
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($script:ConfigPath, ($cfg | ConvertTo-Json -Depth 4), $utf8NoBom)
    }
    catch {}
}

function Refresh-RecentBucketsUI {
    $recentBucketsPanel.Children.Clear()
    $valid = @($script:RecentBuckets | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_ -PathType Container) })
    if ($valid.Count -eq 0) {
        $recentBucketsSection.Visibility = 'Collapsed'
        return
    }
    $recentBucketsSection.Visibility = 'Visible'
    foreach ($dir in ($valid | Select-Object -First 5)) {
        $leaf = [System.IO.Path]::GetFileName($dir.TrimEnd('\', '/'))
        if ([string]::IsNullOrWhiteSpace($leaf)) { $leaf = $dir }
        $btn = [System.Windows.Controls.Button]::new()
        $btn.Content = $leaf
        $btn.ToolTip = $dir
        $btn.DataContext = $dir
        $btn.Style = $window.FindResource('RecentBucketButtonStyle')
        if ($script:BucketRepoDir -ieq $dir) {
            $btn.Tag = 'Selected'
        }
        $btn.Add_Click({
            param($sender, $e)
            Open-BucketRepoFolder $sender.DataContext
        })
        [void]$recentBucketsPanel.Children.Add($btn)
    }
}

function Add-RecentBucket {
    param([string]$FolderPath)
    if ([string]::IsNullOrWhiteSpace($FolderPath)) { return }
    $norm = $FolderPath.TrimEnd('\', '/')
    $newList = New-Object System.Collections.Generic.List[string]
    $newList.Add($norm)
    foreach ($item in $script:RecentBuckets) {
        if (-not [string]::IsNullOrWhiteSpace($item) -and ($item.TrimEnd('\', '/') -ine $norm)) {
            $newList.Add($item.TrimEnd('\', '/'))
        }
        if ($newList.Count -ge 8) { break }
    }
    $script:RecentBuckets = $newList
    Save-HelperConfig -LastRepo $norm
    Refresh-RecentBucketsUI
}

function Open-BucketRepoFolder {
    param([string]$FolderPath)
    if ([string]::IsNullOrWhiteSpace($FolderPath) -or -not (Test-Path -LiteralPath $FolderPath)) { return }
    $script:BucketRepoDir = $FolderPath
    $bucketRepoPathText.Text = $FolderPath
    Add-RecentBucket $FolderPath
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
    $dlg.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E4E4E7')
    $dlg.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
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
    $fbd.Description = "请选择存放目录（若所选文件夹名不是 $bName，将自动在其下创建 $bName 子文件夹）"
    if ($fbd.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    $selectedLeaf = [System.IO.Path]::GetFileName($fbd.SelectedPath.TrimEnd('\', '/'))
    $targetDir = if ($selectedLeaf -ieq $bName) { $fbd.SelectedPath } else { Join-Path $fbd.SelectedPath $bName }
    if (-not (Test-Path -LiteralPath $targetDir)) {
        [void][System.IO.Directory]::CreateDirectory($targetDir)
    }

    Initialize-ScoopBucketRepo -TargetDir $targetDir -BucketName $bName -RemoteUrl $rUrl
    Open-BucketRepoFolder $targetDir
    if ([string]::IsNullOrWhiteSpace($bmAppNameBox.Text)) {
        Clear-ManifestForm
    }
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
$bmInnoSetupCheckBox.Add_Checked({ Update-BucketJsonPreview })
$bmInnoSetupCheckBox.Add_Unchecked({ Update-BucketJsonPreview })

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
    Start-BucketBackgroundCommand -Title "git add . && git commit && git push -u origin HEAD" -WorkingDir $script:BucketRepoDir -CommandLine "`$env:GIT_TERMINAL_PROMPT='0'; git add .; git commit -m $msgLit; git push -u origin HEAD"
})

function Get-LocalScoopBucketsRoot {
    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($env:SCOOP)) {
        $candidates.Add((Join-Path $env:SCOOP 'buckets'))
    }
    try {
        $scoopCmd = Get-Command scoop -ErrorAction SilentlyContinue
        if ($scoopCmd -and $scoopCmd.Source) {
            $shimsDir = Split-Path -Parent $scoopCmd.Source
            $scoopRoot = Split-Path -Parent $shimsDir
            $candidates.Add((Join-Path $scoopRoot 'buckets'))
        }
    }
    catch {}
    $candidates.Add((Join-Path $env:USERPROFILE 'scoop\buckets'))

    foreach ($c in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($c) -and (Test-Path -LiteralPath $c -PathType Container)) {
            return $c
        }
    }
    return $null
}

function Invoke-BucketAndGitHubSearch {
    param(
        [string]$Keyword,
        [int]$SourceMode = 0
    )

    $kw = if ($null -ne $Keyword) { $Keyword.Trim() } else { '' }
    $localBucketsRoot = Get-LocalScoopBucketsRoot

    $ps = [powershell]::Create()
    $null = $ps.AddScript({
        param($Kw, $Mode, $LocalRoot)

        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $results = New-Object System.Collections.Generic.List[object]

        $searchBuckets = ($Mode -eq 0 -or $Mode -eq 1)
        $searchGitHub = ($Mode -eq 0 -or $Mode -eq 2)

        # 1. Local Scoop Buckets
        if ($searchBuckets -and -not [string]::IsNullOrWhiteSpace($LocalRoot) -and (Test-Path -LiteralPath $LocalRoot)) {
            $bucketDirs = @(Get-ChildItem -LiteralPath $LocalRoot -Directory -ErrorAction SilentlyContinue)
            foreach ($bDir in $bucketDirs) {
                $bSub = Join-Path $bDir.FullName 'bucket'
                if (-not (Test-Path -LiteralPath $bSub)) { continue }
                $files = @(Get-ChildItem -LiteralPath $bSub -Filter "*$Kw*.json" -File -ErrorAction SilentlyContinue | Select-Object -First 15)
                foreach ($f in $files) {
                    if ($results.Count -ge 60) { break }
                    $appName = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
                    $ver = ''; $desc = ''
                    try {
                        $obj = (Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8) | ConvertFrom-Json
                        if ($obj.version) { $ver = [string]$obj.version }
                        if ($obj.description) { $desc = [string]$obj.description }
                    }
                    catch {}
                    $results.Add([pscustomobject]@{
                        SourceType  = 'LocalBucket'
                        Badge       = "本地 Bucket · $($bDir.Name)"
                        Title       = $appName
                        SubTitle    = if ($ver) { "v$ver" } else { '本地清单' }
                        Description = $desc
                        FilePath    = $f.FullName
                        RawUrl      = ''
                        FullName    = ''
                        RepoObj     = $null
                        Score       = if ($appName -eq $Kw) { 1000 } elseif ($appName -like "$Kw*") { 800 } else { 500 }
                    })
                }
            }
        }

        # 2. Online ScoopSearch API
        if ($searchBuckets) {
            try {
                $wc = [System.Net.WebClient]::new()
                $wc.Encoding = [System.Text.Encoding]::UTF8
                $wc.Headers.Add('Content-Type', 'application/json')
                $wc.Headers.Add('api-key', 'DC6D2BBE65FC7313F2C52BBD2B0286ED')
                $wc.Headers.Add('User-Agent', 'ScoopHelper/1.1')
                $reqBody = (@{ count = $true; search = $Kw; top = 18 } | ConvertTo-Json -Compress)
                $respText = $wc.UploadString('https://scoopsearch.search.windows.net/indexes/apps/docs/search?api-version=2020-06-30', 'POST', $reqBody)
                $ss = $respText | ConvertFrom-Json
                if ($ss -and $ss.value) {
                    foreach ($item in $ss.value) {
                        $repoUrl = if ($item.Metadata -and $item.Metadata.Repository) { [string]$item.Metadata.Repository } else { '' }
                        $branch = if ($item.Metadata -and $item.Metadata.BranchName) { [string]$item.Metadata.BranchName } else { 'master' }
                        $filePath = if ($item.Metadata -and $item.Metadata.FilePath) { [string]$item.Metadata.FilePath } else { '' }
                        if ($repoUrl -match 'github\.com/([^/]+/[^/]+?)(?:\.git)?/?$' -and -not [string]::IsNullOrWhiteSpace($filePath)) {
                            $repoSlug = $Matches[1]
                            $rawUrl = "https://raw.githubusercontent.com/$repoSlug/$branch/$($filePath.TrimStart('/'))"
                            $stars = if ($item.Metadata.RepositoryStars) { "★$($item.Metadata.RepositoryStars)" } else { '' }
                            $results.Add([pscustomobject]@{
                                SourceType  = 'OnlineBucket'
                                Badge       = "在线 Bucket · $repoSlug $stars".Trim()
                                Title       = [string]$item.Name
                                SubTitle    = if ($item.Version) { "v$($item.Version)" } else { '' }
                                Description = [string]$item.Description
                                FilePath    = ''
                                RawUrl      = $rawUrl
                                FullName    = $repoSlug
                                RepoObj     = $null
                                Score       = if ([string]$item.Name -eq $Kw) { 950 } elseif ($item.Metadata.OfficialRepository) { 750 } else { 450 }
                            })
                        }
                    }
                }
            }
            catch {}
        }

        # 3. GitHub Repositories
        if ($searchGitHub) {
            try {
                $wcGh = [System.Net.WebClient]::new()
                $wcGh.Encoding = [System.Text.Encoding]::UTF8
                $wcGh.Headers.Add('User-Agent', 'ScoopHelper/1.1')
                $wcGh.Headers.Add('Accept', 'application/vnd.github+json')

                $directSlug = ''
                if ($Kw -match '^https?://github\.com/([^/]+)/([^/?#]+)') {
                    $directSlug = "$($Matches[1])/$($Matches[2] -replace '\.git$', '')"
                }
                elseif ($Kw -match '^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$') {
                    $directSlug = $Kw
                }

                $ghItems = @()
                if (-not [string]::IsNullOrWhiteSpace($directSlug)) {
                    $repoJson = $wcGh.DownloadString("https://api.github.com/repos/$directSlug")
                    $ghItems = @(($repoJson | ConvertFrom-Json))
                }
                else {
                    $q = [Uri]::EscapeDataString($Kw)
                    $searchJson = $wcGh.DownloadString("https://api.github.com/search/repositories?q=$q&sort=stars&order=desc&per_page=15")
                    $searchObj = $searchJson | ConvertFrom-Json
                    if ($searchObj -and $searchObj.items) { $ghItems = @($searchObj.items) }
                }

                foreach ($r in $ghItems) {
                    $lic = if ($r.license -and $r.license.spdx_id -and $r.license.spdx_id -ne 'NOASSERTION') { [string]$r.license.spdx_id } else { '' }
                    $starCount = [int]$r.stargazers_count
                    $starLabel = if ($starCount -ge 1000) { "{0:N1}k" -f ($starCount / 1000) } else { "$starCount" }
                    $subParts = New-Object System.Collections.Generic.List[string]
                    $subParts.Add("★$starLabel")
                    if ($r.language) { $subParts.Add([string]$r.language) }
                    if ($lic) { $subParts.Add($lic) }

                    $results.Add([pscustomobject]@{
                        SourceType  = 'GitHub'
                        Badge       = "GitHub 项目"
                        Title       = [string]$r.full_name
                        SubTitle    = ($subParts -join ' · ')
                        Description = [string]$r.description
                        FilePath    = ''
                        RawUrl      = ''
                        FullName    = [string]$r.full_name
                        RepoObj     = $r
                        Score       = if (-not [string]::IsNullOrWhiteSpace($directSlug)) { 1100 } else { 400 + [Math]::Min(300, [int]($starCount / 50)) }
                    })
                }
            }
            catch {}
        }

        return @($results | Sort-Object -Property Score -Descending)
    }).AddArgument($kw).AddArgument($SourceMode).AddArgument($localBucketsRoot)

    return $ps
}

function Apply-GitHubRepoToForm {
    param(
        [Parameter(Mandatory = $true)]$RepoObj
    )

    $fullName = [string]$RepoObj.full_name
    $appName = Normalize-ScoopAppName ([string]$RepoObj.name)
    if ([string]::IsNullOrWhiteSpace($appName)) { $appName = 'my-app' }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = [System.Net.WebClient]::new()
    $wc.Encoding = [System.Text.Encoding]::UTF8
    $wc.Headers.Add('User-Agent', 'ScoopHelper/1.1')
    $wc.Headers.Add('Accept', 'application/vnd.github+json')

    $release = $null
    $tagName = ''
    try {
        $relText = $wc.DownloadString("https://api.github.com/repos/$fullName/releases/latest")
        $release = $relText | ConvertFrom-Json
        if ($release -and $release.tag_name) { $tagName = [string]$release.tag_name }
    }
    catch {
        try {
            $relsText = $wc.DownloadString("https://api.github.com/repos/$fullName/releases?per_page=1")
            $rels = @($relsText | ConvertFrom-Json)
            if ($rels.Count -gt 0) {
                $release = $rels[0]
                if ($release.tag_name) { $tagName = [string]$release.tag_name }
            }
        }
        catch {}
    }

    if ([string]::IsNullOrWhiteSpace($tagName)) {
        try {
            $tagsText = $wc.DownloadString("https://api.github.com/repos/$fullName/tags?per_page=1")
            $tags = @($tagsText | ConvertFrom-Json)
            if ($tags.Count -gt 0 -and $tags[0].name) { $tagName = [string]$tags[0].name }
        }
        catch {}
    }

    $version = ($tagName -replace '^[vV](?=\d)', '').Trim()
    $homepage = if (-not [string]::IsNullOrWhiteSpace([string]$RepoObj.homepage)) { [string]$RepoObj.homepage } else { [string]$RepoObj.html_url }
    $license = if ($RepoObj.license -and $RepoObj.license.spdx_id -and $RepoObj.license.spdx_id -ne 'NOASSERTION') { [string]$RepoObj.license.spdx_id } else { 'Unknown' }

    $script:SuppressBucketPreview = $true
    $bmEditingFileText.Text = "已从 GitHub 导入：$fullName"
    $bmAppNameBox.Text = $appName
    $bmVersionBox.Text = $version
    $bmDescBox.Text = if ($RepoObj.description) { ([string]$RepoObj.description).Trim() } else { '' }
    $bmHomepageBox.Text = $homepage
    $bmLicenseBox.Text = $license
    $bmExtractDirBox.Text = ''
    $bmInnoSetupCheckBox.IsChecked = $false
    $bmBinBox.Text = ''
    $bmShortcutsBox.Text = ''
    $bmPersistBox.Text = ''
    $bmUrlBox.Text = ''; $bmHashBox.Text = ''
    $bmUrl64Box.Text = ''; $bmHash64Box.Text = ''
    $bmUrl32Box.Text = ''; $bmHash32Box.Text = ''

    $primaryUrl = ''
    $autoHashUrl = ''
    $autoHashTarget = 'Universal'
    $autoHashSize = 0L

    if ($release -and $release.assets) {
        $candidates = @($release.assets | Where-Object {
            $n = [string]$_.name
            $n -notmatch '(?i)\.(sha256|sha512|sha1|md5|sig|asc|minisig|blockmap|yml|yaml|txt|json|deb|rpm|AppImage|dmg|pkg)$' -and
            $n -notmatch '(?i)(linux|macos|darwin|osx|ubuntu|debian|android|\.delta$)' -and
            ($n -notmatch '(?i)\.(tar\.gz|tar\.xz|tar\.bz2)$' -or $n -match '(?i)(windows|win64|win32|win[-_.])')
        })

        $scored = @($candidates | ForEach-Object {
            $n = [string]$_.name
            $s = 0
            if ($n -match '(?i)\.zip$') { $s += 40 }
            elseif ($n -match '(?i)\.7z$') { $s += 35 }
            elseif ($n -match '(?i)\.tar\.gz$') { $s += 32 }
            elseif ($n -match '(?i)\.exe$') { $s += if ($n -match '(?i)(setup|install|installer)') { 12 } else { 28 } }
            elseif ($n -match '(?i)\.msi$') { $s += 15 }
            elseif ($n -match '(?i)\.msix$') { $s += 10 }
            else { $s -= 20 }

            if ($n -match '(?i)(win64|win32|windows|win[-_.])') { $s += 30 }
            if ($n -match '(?i)(x64|amd64|x86_64|64bit)') { $s += 20 }
            if ($n -match '(?i)portable') { $s += 15 }
            if ($n -match '(?i)(arm64|aarch64)') { $s -= 30 }
            [pscustomobject]@{ Asset = $_; Score = $s; Name = $n }
        } | Sort-Object -Property Score -Descending)

        $asset64 = $scored | Where-Object { $_.Name -match '(?i)(x64|amd64|win64|x86_64|64bit)' -and $_.Score -gt 0 } | Select-Object -First 1
        $asset32 = $scored | Where-Object { $_.Name -match '(?i)(x86|win32|i386|i686|32bit)' -and $_.Name -notmatch '(?i)x86_64' -and $_.Score -gt 0 } | Select-Object -First 1

        if ($null -ne $asset64 -and $null -ne $asset32) {
            $bmArchModeBox.SelectedIndex = 1
            $bmUrl64Box.Text = [string]$asset64.Asset.browser_download_url
            $bmUrl32Box.Text = [string]$asset32.Asset.browser_download_url
            if ($asset64.Asset.digest -and [string]$asset64.Asset.digest -match '^sha256:([a-fA-F0-9]{64})$') {
                $bmHash64Box.Text = $Matches[1].ToLowerInvariant()
            }
            if ($asset32.Asset.digest -and [string]$asset32.Asset.digest -match '^sha256:([a-fA-F0-9]{64})$') {
                $bmHash32Box.Text = $Matches[1].ToLowerInvariant()
            }
            $primaryUrl = $bmUrl64Box.Text
            if ([string]::IsNullOrWhiteSpace($bmHash64Box.Text)) {
                $autoHashUrl = $bmUrl64Box.Text
                $autoHashTarget = '64bit'
                $autoHashSize = [int64]$asset64.Asset.size
            }
        }
        elseif ($scored.Count -gt 0) {
            $best = $scored[0].Asset
            $bmArchModeBox.SelectedIndex = 0
            $bmUrlBox.Text = [string]$best.browser_download_url
            if ($best.digest -and [string]$best.digest -match '^sha256:([a-fA-F0-9]{64})$') {
                $bmHashBox.Text = $Matches[1].ToLowerInvariant()
            }
            $primaryUrl = $bmUrlBox.Text
            if ($best.name -match '(?i)\.exe$' -and $best.name -notmatch '(?i)(setup|install|installer)') {
                $bmBinBox.Text = [string]$best.name
            }
            if ([string]::IsNullOrWhiteSpace($bmHashBox.Text)) {
                $autoHashUrl = $bmUrlBox.Text
                $autoHashTarget = 'Universal'
                $autoHashSize = [int64]$best.size
            }
        }
    }

    $bmUpdateModeBox.SelectedIndex = 1
    $ghRepoUrl = "https://github.com/$fullName"
    $bmGhRepoBox.Text = if ($homepage -eq $ghRepoUrl) { '' } else { $ghRepoUrl }
    if (-not [string]::IsNullOrWhiteSpace($primaryUrl) -and -not [string]::IsNullOrWhiteSpace($version)) {
        $bmGhAutoUrlBox.Text = $primaryUrl.Replace($version, '$version')
    }
    else {
        $bmGhAutoUrlBox.Text = ''
    }

    $bmCommitMsgBox.Text = "feat: add $appName $version".Trim()
    $script:SuppressBucketPreview = $false
    Update-BucketJsonPreview

    Append-BucketLog "已从 GitHub 导入 $fullName（版本：$version）"
    if (-not [string]::IsNullOrWhiteSpace($autoHashUrl)) {
        if ($autoHashSize -gt 0 -and $autoHashSize -le 52428800) {
            $bmHashStatusText.Text = '正在自动下载并计算 SHA256...'
            Start-DownloadAndHash -Url $autoHashUrl -Target $autoHashTarget
        }
        else {
            $bmHashStatusText.Text = '直链已填入（安装包较大，可点击右侧「下载算哈希」）'
        }
    }
    elseif (-not [string]::IsNullOrWhiteSpace($primaryUrl)) {
        $bmHashStatusText.Text = '已自动获取 SHA256 与下载地址'
    }
    else {
        $bmHashStatusText.Text = '未检测到 Windows 安装包资产，请手动填写直链'
    }
}

function Import-SearchItemToForm {
    param([Parameter(Mandatory = $true)]$Item)

    try {
        if ($Item.SourceType -eq 'LocalBucket') {
            $raw = Get-Content -LiteralPath $Item.FilePath -Raw -Encoding UTF8
            $m = $raw | ConvertFrom-Json
            $appName = Normalize-ScoopAppName $Item.Title
            Apply-ManifestObjectToForm -Manifest $m -AppName $appName -HeaderLabel "已从 $($Item.Badge) 导入：$appName" -CommitPrefix 'feat: add'
            Append-BucketLog "已从 $($Item.Badge) 导入 $appName"
        }
        elseif ($Item.SourceType -eq 'OnlineBucket') {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $wc = [System.Net.WebClient]::new()
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $wc.Headers.Add('User-Agent', 'ScoopHelper/1.1')
            $raw = $wc.DownloadString($Item.RawUrl)
            $m = $raw | ConvertFrom-Json
            $appName = Normalize-ScoopAppName $Item.Title
            Apply-ManifestObjectToForm -Manifest $m -AppName $appName -HeaderLabel "已从 $($Item.Badge) 导入：$appName" -CommitPrefix 'feat: add'
            Append-BucketLog "已从 $($Item.Badge) 导入 $appName"
        }
        elseif ($Item.SourceType -eq 'GitHub') {
            Apply-GitHubRepoToForm -RepoObj $Item.RepoObj
        }
        return $true
    }
    catch {
        [void](Show-ModernDialog -Title '导入失败' -Message "获取或解析项目信息失败：`n$($_.Exception.Message)" -Kind 'Error')
        return $false
    }
}

function Show-BucketAutoSearchDialog {
    param(
        [string]$InitialQuery = '',
        [int]$InitialSourceMode = 0
    )

    $dlg = [System.Windows.Window]::new()
    $dlg.Title = '搜索其他 Bucket 与 GitHub 项目'
    $dlg.Width = 720
    $dlg.Height = 540
    $dlg.WindowStartupLocation = 'CenterOwner'
    $dlg.Owner = $window
    $dlg.ResizeMode = 'CanResize'
    $dlg.MinWidth = 600
    $dlg.MinHeight = 420
    $dlg.WindowStyle = 'None'
    $dlg.BorderThickness = [System.Windows.Thickness]::new(1)
    $dlg.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E4E4E7')
    $dlg.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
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
        catch {}
    })

    $root = [System.Windows.Controls.Grid]::new()
    $r0 = [System.Windows.Controls.RowDefinition]::new(); $r0.Height = [System.Windows.GridLength]::new(38)
    $r1 = [System.Windows.Controls.RowDefinition]::new(); $r1.Height = [System.Windows.GridLength]::Auto
    $r2 = [System.Windows.Controls.RowDefinition]::new(); $r2.Height = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $r3 = [System.Windows.Controls.RowDefinition]::new(); $r3.Height = [System.Windows.GridLength]::Auto
    [void]$root.RowDefinitions.Add($r0)
    [void]$root.RowDefinitions.Add($r1)
    [void]$root.RowDefinitions.Add($r2)
    [void]$root.RowDefinitions.Add($r3)

    # Header
    $header = [System.Windows.Controls.Grid]::new()
    $header.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
    $titleTb = [System.Windows.Controls.TextBlock]::new()
    $titleTb.Text = '搜索其他 Bucket 与 GitHub 项目'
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
    $closePath.Width = 10; $closePath.Height = 10; $closePath.StrokeThickness = 1.1
    $closePath.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#475569')
    $closeDlgBtn.Content = $closePath
    $closeDlgBtn.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })
    [void]$header.Children.Add($closeDlgBtn)
    [System.Windows.Controls.Grid]::SetRow($header, 0)
    [void]$root.Children.Add($header)

    # Search bar inside dialog
    $barPanel = [System.Windows.Controls.Border]::new()
    $barPanel.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
    $barPanel.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E2E8F0')
    $barPanel.BorderThickness = [System.Windows.Thickness]::new(0, 1, 0, 1)
    $barPanel.Padding = [System.Windows.Thickness]::new(16, 10, 16, 10)
    $barGrid = [System.Windows.Controls.Grid]::new()
    $c0 = [System.Windows.Controls.ColumnDefinition]::new(); $c0.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $c1 = [System.Windows.Controls.ColumnDefinition]::new(); $c1.Width = [System.Windows.GridLength]::new(8)
    $c2 = [System.Windows.Controls.ColumnDefinition]::new(); $c2.Width = [System.Windows.GridLength]::new(132)
    $c3 = [System.Windows.Controls.ColumnDefinition]::new(); $c3.Width = [System.Windows.GridLength]::new(8)
    $c4 = [System.Windows.Controls.ColumnDefinition]::new(); $c4.Width = [System.Windows.GridLength]::Auto
    [void]$barGrid.ColumnDefinitions.Add($c0); [void]$barGrid.ColumnDefinitions.Add($c1); [void]$barGrid.ColumnDefinitions.Add($c2); [void]$barGrid.ColumnDefinitions.Add($c3); [void]$barGrid.ColumnDefinitions.Add($c4)

    $dlgQueryBox = [System.Windows.Controls.TextBox]::new()
    $dlgQueryBox.Style = $window.FindResource('ModernInputStyle')
    $dlgQueryBox.Text = $InitialQuery
    [System.Windows.Controls.Grid]::SetColumn($dlgQueryBox, 0)
    [void]$barGrid.Children.Add($dlgQueryBox)

    $dlgSourceBox = [System.Windows.Controls.ComboBox]::new()
    $dlgSourceBox.Style = $window.FindResource('ModernComboBoxStyle')
    [void]$dlgSourceBox.Items.Add('全部来源')
    [void]$dlgSourceBox.Items.Add('仅其他 Bucket')
    [void]$dlgSourceBox.Items.Add('仅 GitHub 项目')
    $dlgSourceBox.SelectedIndex = $InitialSourceMode
    [System.Windows.Controls.Grid]::SetColumn($dlgSourceBox, 2)
    [void]$barGrid.Children.Add($dlgSourceBox)

    $dlgSearchBtn = [System.Windows.Controls.Button]::new()
    $dlgSearchBtn.Content = '搜索'
    $dlgSearchBtn.Style = $window.FindResource('PrimaryButtonStyle')
    $dlgSearchBtn.Padding = [System.Windows.Thickness]::new(16, 6, 16, 6)
    [System.Windows.Controls.Grid]::SetColumn($dlgSearchBtn, 4)
    [void]$barGrid.Children.Add($dlgSearchBtn)
    $barPanel.Child = $barGrid
    [System.Windows.Controls.Grid]::SetRow($barPanel, 1)
    [void]$root.Children.Add($barPanel)

    # Results ListBox
    $listBox = [System.Windows.Controls.ListBox]::new()
    $listBox.Margin = [System.Windows.Thickness]::new(16, 12, 16, 10)
    $listBox.Background = [System.Windows.Media.Brushes]::Transparent
    $listBox.BorderThickness = [System.Windows.Thickness]::new(0)
    $listBox.HorizontalContentAlignment = 'Stretch'
    [System.Windows.Controls.ScrollViewer]::SetHorizontalScrollBarVisibility($listBox, 'Disabled')
    [System.Windows.Controls.Grid]::SetRow($listBox, 2)
    [void]$root.Children.Add($listBox)

    # Footer
    $footer = [System.Windows.Controls.Border]::new()
    $footer.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
    $footer.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E2E8F0')
    $footer.BorderThickness = [System.Windows.Thickness]::new(0, 1, 0, 0)
    $footer.Padding = [System.Windows.Thickness]::new(16, 10, 16, 12)
    $footerGrid = [System.Windows.Controls.Grid]::new()
    $statusTb = [System.Windows.Controls.TextBlock]::new()
    $statusTb.Text = '输入关键词后点击搜索（支持双击结果直接导入）'
    $statusTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#64748B')
    $statusTb.FontSize = 12
    $statusTb.VerticalAlignment = 'Center'
    [void]$footerGrid.Children.Add($statusTb)

    $btnStack = [System.Windows.Controls.StackPanel]::new()
    $btnStack.Orientation = 'Horizontal'
    $btnStack.HorizontalAlignment = 'Right'

    $importBtn = [System.Windows.Controls.Button]::new()
    $importBtn.Content = '导入选中项并自动填充'
    $importBtn.Style = $window.FindResource('PrimaryButtonStyle')
    $importBtn.IsEnabled = $false
    $importBtn.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)

    $cancelBtn = [System.Windows.Controls.Button]::new()
    $cancelBtn.Content = '取消'
    $cancelBtn.Style = $window.FindResource('SecondaryButtonStyle')
    $cancelBtn.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })

    [void]$btnStack.Children.Add($importBtn)
    [void]$btnStack.Children.Add($cancelBtn)
    [void]$footerGrid.Children.Add($btnStack)
    $footer.Child = $footerGrid
    [System.Windows.Controls.Grid]::SetRow($footer, 3)
    [void]$root.Children.Add($footer)

    $dlg.Content = $root

    $script:ActiveSearchPs = $null
    $script:ActiveSearchAsync = $null
    $script:ActiveSearchTimer = $null
    $script:SelectedSearchItem = $null

    $buildResultCard = {
        param($item)
        $card = [System.Windows.Controls.Border]::new()
        $card.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
        $card.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E2E8F0')
        $card.BorderThickness = [System.Windows.Thickness]::new(1)
        $card.CornerRadius = [System.Windows.CornerRadius]::new(8)
        $card.Padding = [System.Windows.Thickness]::new(12, 9, 12, 9)
        $card.Margin = [System.Windows.Thickness]::new(0, 0, 0, 6)

        $sp = [System.Windows.Controls.StackPanel]::new()
        $top = [System.Windows.Controls.DockPanel]::new()

        $badgeBg = if ($item.SourceType -eq 'GitHub') { '#EEF2FF' } elseif ($item.SourceType -eq 'LocalBucket') { '#ECFDF5' } else { '#EFF6FF' }
        $badgeFg = if ($item.SourceType -eq 'GitHub') { '#4338CA' } elseif ($item.SourceType -eq 'LocalBucket') { '#047857' } else { '#1D4ED8' }

        $badge = [System.Windows.Controls.Border]::new()
        $badge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString($badgeBg)
        $badge.CornerRadius = [System.Windows.CornerRadius]::new(4)
        $badge.Padding = [System.Windows.Thickness]::new(7, 2, 7, 2)
        $badge.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0)
        [System.Windows.Controls.DockPanel]::SetDock($badge, 'Right')
        $badgeTb = [System.Windows.Controls.TextBlock]::new()
        $badgeTb.Text = $item.Badge
        $badgeTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($badgeFg)
        $badgeTb.FontSize = 11
        $badgeTb.FontWeight = [System.Windows.FontWeights]::SemiBold
        $badge.Child = $badgeTb
        [void]$top.Children.Add($badge)

        $titlePanel = [System.Windows.Controls.StackPanel]::new()
        $titlePanel.Orientation = 'Horizontal'
        $t1 = [System.Windows.Controls.TextBlock]::new()
        $t1.Text = $item.Title
        $t1.FontSize = 13.5
        $t1.FontWeight = [System.Windows.FontWeights]::Bold
        $t1.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0F172A')
        [void]$titlePanel.Children.Add($t1)

        if (-not [string]::IsNullOrWhiteSpace($item.SubTitle)) {
            $t2 = [System.Windows.Controls.TextBlock]::new()
            $t2.Text = "  $($item.SubTitle)"
            $t2.FontSize = 12
            $t2.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#64748B')
            $t2.VerticalAlignment = 'Center'
            [void]$titlePanel.Children.Add($t2)
        }
        [void]$top.Children.Add($titlePanel)
        [void]$sp.Children.Add($top)

        if (-not [string]::IsNullOrWhiteSpace($item.Description)) {
            $descTb = [System.Windows.Controls.TextBlock]::new()
            $descTb.Text = $item.Description
            $descTb.FontSize = 12
            $descTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#475569')
            $descTb.TextWrapping = 'Wrap'
            $descTb.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
            [void]$sp.Children.Add($descTb)
        }

        $card.Child = $sp
        $lbi = [System.Windows.Controls.ListBoxItem]::new()
        $lbi.Content = $card
        $lbi.DataContext = $item
        $lbi.Padding = [System.Windows.Thickness]::new(0)
        $lbi.HorizontalContentAlignment = 'Stretch'
        return $lbi
    }

    $runSearch = {
        $q = $dlgQueryBox.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($q)) {
            $statusTb.Text = '请输入要搜索的软件名或 GitHub 仓库'
            return
        }
        if ($null -ne $script:ActiveSearchTimer) { $script:ActiveSearchTimer.Stop() }
        if ($null -ne $script:ActiveSearchPs) { try { $script:ActiveSearchPs.Dispose() } catch {} }

        $listBox.Items.Clear()
        $importBtn.IsEnabled = $false
        $dlgSearchBtn.IsEnabled = $false
        $statusTb.Text = "正在搜索「$q」..."

        $script:ActiveSearchPs = Invoke-BucketAndGitHubSearch -Keyword $q -SourceMode $dlgSourceBox.SelectedIndex
        $script:ActiveSearchAsync = $script:ActiveSearchPs.BeginInvoke()

        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [TimeSpan]::FromMilliseconds(80)
        $timer.Add_Tick({
            if ($null -eq $script:ActiveSearchAsync -or -not $script:ActiveSearchAsync.IsCompleted) { return }
            $script:ActiveSearchTimer.Stop()
            $dlgSearchBtn.IsEnabled = $true
            try {
                $res = @($script:ActiveSearchPs.EndInvoke($script:ActiveSearchAsync))
                $listBox.Items.Clear()
                foreach ($it in $res) {
                    [void]$listBox.Items.Add((& $buildResultCard $it))
                }
                if ($res.Count -eq 0) {
                    $statusTb.Text = '未找到匹配结果，请尝试更换关键词或直接粘贴 GitHub 链接'
                }
                else {
                    $statusTb.Text = "共找到 $($res.Count) 条结果，选择一条点击「导入选中项」或双击导入"
                    $listBox.SelectedIndex = 0
                }
            }
            catch {
                $statusTb.Text = "搜索出错：$($_.Exception.Message)"
            }
            finally {
                try { $script:ActiveSearchPs.Dispose() } catch {}
                $script:ActiveSearchPs = $null
                $script:ActiveSearchAsync = $null
            }
        })
        $script:ActiveSearchTimer = $timer
        $timer.Start()
    }

    $listBox.Add_SelectionChanged({
        $importBtn.IsEnabled = ($null -ne $listBox.SelectedItem)
    })

    $doAccept = {
        if ($null -ne $listBox.SelectedItem) {
            $script:SelectedSearchItem = $listBox.SelectedItem.DataContext
            $dlg.DialogResult = $true
            $dlg.Close()
        }
    }

    $importBtn.Add_Click($doAccept)
    $listBox.Add_MouseDoubleClick($doAccept)
    $dlgSearchBtn.Add_Click($runSearch)
    $dlgQueryBox.Add_KeyDown({
        param($sender, $e)
        if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
            & $runSearch
            $e.Handled = $true
        }
    })

    $dlg.Add_Closed({
        if ($null -ne $script:ActiveSearchTimer) { $script:ActiveSearchTimer.Stop() }
        if ($null -ne $script:ActiveSearchPs) { try { $script:ActiveSearchPs.Dispose() } catch {} }
    })

    if (-not [string]::IsNullOrWhiteSpace($InitialQuery)) {
        $dlg.Add_Loaded({ & $runSearch })
    }
    else {
        $dlg.Add_Loaded({ [void]$dlgQueryBox.Focus() })
    }

    if ($dlg.ShowDialog() -eq $true -and $null -ne $script:SelectedSearchItem) {
        [void](Import-SearchItemToForm -Item $script:SelectedSearchItem)
    }
}

$bmAutoSearchBox.Add_TextChanged({
    $bmAutoSearchHint.Visibility = if ([string]::IsNullOrEmpty($bmAutoSearchBox.Text)) { 'Visible' } else { 'Collapsed' }
})
$bmAutoSearchBox.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
        Show-BucketAutoSearchDialog -InitialQuery $bmAutoSearchBox.Text -InitialSourceMode $bmAutoSearchSourceBox.SelectedIndex
        $e.Handled = $true
    }
})
$bmAutoSearchBtn.Add_Click({
    Show-BucketAutoSearchDialog -InitialQuery $bmAutoSearchBox.Text -InitialSourceMode $bmAutoSearchSourceBox.SelectedIndex
})

$window.Add_Loaded({
    Build-SidebarNav
    Update-InputHints
    Select-Command $script:Commands[0]
    $cfg = Load-HelperConfig
    if ($null -ne $cfg) {
        if ($cfg.RecentBuckets) {
            foreach ($rb in @($cfg.RecentBuckets)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$rb)) {
                    [void]$script:RecentBuckets.Add([string]$rb)
                }
            }
        }
        Refresh-RecentBucketsUI
        if ($cfg.LastBucketRepo -and (Test-Path -LiteralPath ([string]$cfg.LastBucketRepo) -PathType Container)) {
            Open-BucketRepoFolder ([string]$cfg.LastBucketRepo)
        }
    }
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
