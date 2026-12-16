$ErrorActionPreference = "Stop"
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$wpf = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\WPF"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$srcDir = Join-Path $root "src"
$outExe = Join-Path $root "Scoop助手.exe"

& $csc /nologo /utf8output /target:winexe /optimize+ `
  /win32icon:"$srcDir\app.ico" `
  /win32manifest:"$srcDir\app.manifest" `
  /out:$outExe `
  /r:System.dll `
  /r:System.Core.dll `
  /r:System.Xaml.dll `
  /r:"$wpf\WindowsBase.dll" `
  /r:"$wpf\PresentationCore.dll" `
  /r:"$wpf\PresentationFramework.dll" `
  "$srcDir\Program.cs" "$srcDir\ThemeManager.cs" "$srcDir\ScoopRunner.cs" "$srcDir\UiHelpers.cs" "$srcDir\Dialogs.cs" "$srcDir\MainWindow.cs"

Write-Host "Build succeeded: $outExe"
