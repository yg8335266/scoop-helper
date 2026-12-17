using System;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shell;

namespace ScoopHelper
{
    internal static class DialogChrome
    {
        [DllImport("dwmapi.dll", PreserveSig = true)]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        public static void Apply(Window win)
        {
            win.UseLayoutRounding = true;
            win.SnapsToDevicePixels = true;
            TextOptions.SetTextFormattingMode(win, TextFormattingMode.Display);
            TextOptions.SetTextRenderingMode(win, TextRenderingMode.ClearType);
            win.FontFamily = new FontFamily("Microsoft YaHei UI");
            win.SetResourceReference(Control.BackgroundProperty, "BgBrush");

            var chrome = new WindowChrome
            {
                CaptionHeight = 36,
                CornerRadius = new CornerRadius(0),
                GlassFrameThickness = new Thickness(0),
                ResizeBorderThickness = new Thickness(5),
                UseAeroCaptionButtons = false
            };
            WindowChrome.SetWindowChrome(win, chrome);

            win.SourceInitialized += (s, e) =>
            {
                try
                {
                    var hwnd = new WindowInteropHelper(win).Handle;
                    int pref = 2;
                    DwmSetWindowAttribute(hwnd, 33, ref pref, sizeof(int));
                }
                catch { }
            };
        }
    }

    public class NoticeDialog : Window
    {
        public NoticeDialog(Window owner, string title, string message, bool isError = false)
        {
            Owner = owner;
            Title = title;
            Width = 380;
            MinWidth = 320;
            SizeToContent = SizeToContent.Height;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            DialogChrome.Apply(this);

            var root = new StackPanel { Margin = new Thickness(20, 16, 20, 18) };

            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 10) };
            var ic = UiHelpers.MakeIcon(isError ? "\uEA39" : "\uE946", 17, isError ? "DangerBrush" : "PrimaryBrush");
            ic.Margin = new Thickness(0, 1, 8, 0);
            titleRow.Children.Add(ic);
            titleRow.Children.Add(UiHelpers.MakeTitle(title, 15.5));
            root.Children.Add(titleRow);

            var msgTb = new TextBlock
            {
                Text = message,
                FontSize = 13.5,
                TextWrapping = TextWrapping.Wrap,
                LineHeight = 20,
                Margin = new Thickness(0, 0, 0, 18)
            };
            msgTb.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
            root.Children.Add(msgTb);

            var btnRow = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            var okBtn = UiHelpers.MakeBtn("确定", BtnKind.Primary, false, (s, e) => { DialogResult = true; Close(); });
            okBtn.IsDefault = true;
            okBtn.IsCancel = true;
            btnRow.Children.Add(okBtn);
            root.Children.Add(btnRow);

            Content = root;
        }
    }

    public class SwitchBucketDialog : Window
    {
        public string SelectedBucket { get; private set; }

        public SwitchBucketDialog(Window owner, string appName, string currentBucket, System.Collections.Generic.IEnumerable<string> buckets)
        {
            Owner = owner;
            Title = "切换来源仓库";
            Width = 420;
            MinWidth = 340;
            SizeToContent = SizeToContent.Height;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            DialogChrome.Apply(this);

            var root = new StackPanel { Margin = new Thickness(20, 16, 20, 18) };

            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 8) };
            var ic = UiHelpers.MakeIcon("\uE8AB", 17, "PrimaryBrush");
            ic.Margin = new Thickness(0, 1, 8, 0);
            titleRow.Children.Add(ic);
            titleRow.Children.Add(UiHelpers.MakeTitle("切换来源仓库（" + appName + "）", 15.5));
            root.Children.Add(titleRow);

            root.Children.Add(UiHelpers.MakeDesc("无损修改软件记录的来源仓库（不卸载、不丢失任何数据），以后将从新仓库检查并更新。"));

            var curTb = new TextBlock { Text = "当前来源：" + currentBucket, FontSize = 12.5, Margin = new Thickness(0, 2, 0, 8) };
            curTb.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            root.Children.Add(curTb);

            var combo = UiHelpers.MakeCombo(240);
            combo.HorizontalAlignment = HorizontalAlignment.Stretch;
            combo.Margin = new Thickness(0, 0, 0, 18);
            foreach (var b in buckets) combo.Items.Add(b);
            if (combo.Items.Contains(currentBucket)) combo.SelectedItem = currentBucket;
            else if (combo.Items.Count > 0) combo.SelectedIndex = 0;
            root.Children.Add(combo);

            var btnRow = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            var cancelBtn = UiHelpers.MakeBtn("取消", BtnKind.Default, false, (s, e) => { DialogResult = false; Close(); });
            cancelBtn.Margin = new Thickness(0, 0, 10, 0);
            cancelBtn.IsCancel = true;
            var okBtn = UiHelpers.MakeBtn("确认切换", BtnKind.Primary, false, (s, e) =>
            {
                SelectedBucket = combo.SelectedItem != null ? combo.SelectedItem.ToString() : null;
                DialogResult = true;
                Close();
            });
            okBtn.IsDefault = true;
            btnRow.Children.Add(cancelBtn);
            btnRow.Children.Add(okBtn);
            root.Children.Add(btnRow);

            Content = root;
        }
    }

    public class ConfirmDialog : Window
    {
        public string[] FinalArgs { get; private set; }

        public ConfirmDialog(Window owner, string title, string desc, string[] baseArgs, string checkLabel = null, Func<bool, string[]> argsBuilder = null)
        {
            Owner = owner;
            Title = title;
            Width = 520;
            MinWidth = 420;
            SizeToContent = SizeToContent.Height;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            DialogChrome.Apply(this);

            FinalArgs = baseArgs;

            var root = new StackPanel { Margin = new Thickness(20) };

            var header = (FrameworkElement)UiHelpers.MakeTitle(title, 16);
            header.Margin = new Thickness(0, 0, 0, 8);
            root.Children.Add(header);

            var descTb = new TextBlock
            {
                Text = desc,
                FontSize = 13.5,
                TextWrapping = TextWrapping.Wrap,
                LineHeight = 20,
                Margin = new Thickness(0, 0, 0, 10)
            };
            descTb.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
            root.Children.Add(descTb);

            var cmdBoxText = new TextBlock
            {
                Text = ScoopRunner.FormatCommand(FinalArgs),
                FontFamily = new FontFamily("Consolas"),
                FontSize = 12.5,
                Foreground = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#7DD3FC")),
                TextWrapping = TextWrapping.Wrap
            };

            if (!string.IsNullOrEmpty(checkLabel) && argsBuilder != null)
            {
                var chk = UiHelpers.MakeCheckBox(checkLabel, false);
                chk.Margin = new Thickness(0, 0, 0, 10);
                chk.Checked += (s, e) =>
                {
                    FinalArgs = argsBuilder(true);
                    cmdBoxText.Text = ScoopRunner.FormatCommand(FinalArgs);
                };
                chk.Unchecked += (s, e) =>
                {
                    FinalArgs = argsBuilder(false);
                    cmdBoxText.Text = ScoopRunner.FormatCommand(FinalArgs);
                };
                root.Children.Add(chk);
            }

            var cmdLabel = new TextBlock
            {
                Text = "将要执行的 Scoop 命令：",
                FontSize = 12,
                Margin = new Thickness(0, 2, 0, 6)
            };
            cmdLabel.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            root.Children.Add(cmdLabel);

            var cmdBorder = new Border
            {
                Background = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#1E242B")),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(12, 10, 12, 10),
                Margin = new Thickness(0, 0, 0, 16),
                Child = cmdBoxText
            };
            root.Children.Add(cmdBorder);

            var btnRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Right
            };
            var cancelBtn = UiHelpers.MakeBtn("取消", BtnKind.Default, false, (s, e) => { DialogResult = false; Close(); });
            cancelBtn.Margin = new Thickness(0, 0, 10, 0);
            cancelBtn.IsCancel = true;
            var okBtn = UiHelpers.MakeBtn("确认执行", BtnKind.Primary, false, (s, e) => { DialogResult = true; Close(); });
            okBtn.IsDefault = true;
            btnRow.Children.Add(cancelBtn);
            btnRow.Children.Add(okBtn);
            root.Children.Add(btnRow);

            Content = root;
        }
    }

    public class OutputDialog : Window
    {
        private readonly TextBox _console;
        private readonly TextBlock _statusBadge;
        private readonly Border _statusBorder;
        private readonly Button _closeBtn;
        private readonly Button _stopBtn;
        private readonly TextBox _inputBox;
        private readonly Button _sendBtn;
        private System.Diagnostics.Process _proc;
        private bool _isDone;

        public OutputDialog(Window owner, string title, string[] args)
        {
            Owner = owner;
            Title = title;
            Width = 680;
            Height = 500;
            MinWidth = 500;
            MinHeight = 380;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            DialogChrome.Apply(this);

            var grid = new Grid { Margin = new Thickness(18) };
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            // Header
            var topDock = new DockPanel { Margin = new Thickness(0, 0, 0, 10) };
            _statusBadge = new TextBlock { Text = "⏳ 正在执行...", FontSize = 12.5, FontWeight = FontWeights.SemiBold };
            _statusBadge.SetResourceReference(TextBlock.ForegroundProperty, "PrimaryBrush");
            _statusBorder = new Border
            {
                CornerRadius = new CornerRadius(12),
                Padding = new Thickness(10, 4, 10, 4),
                Child = _statusBadge
            };
            _statusBorder.SetResourceReference(Border.BackgroundProperty, "PrimarySoftBrush");
            DockPanel.SetDock(_statusBorder, Dock.Right);
            topDock.Children.Add(_statusBorder);
            topDock.Children.Add(UiHelpers.MakeTitle(title, 15.5));
            Grid.SetRow(topDock, 0);
            grid.Children.Add(topDock);

            // Command line
            var cmdBorder = new Border
            {
                Background = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#1E242B")),
                CornerRadius = new CornerRadius(7),
                Padding = new Thickness(12, 8, 12, 8),
                Margin = new Thickness(0, 0, 0, 10),
                Child = new TextBlock
                {
                    Text = ScoopRunner.FormatCommand(args),
                    FontFamily = new FontFamily("Consolas"),
                    FontSize = 12.5,
                    Foreground = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#7DD3FC")),
                    TextWrapping = TextWrapping.Wrap
                }
            };
            Grid.SetRow(cmdBorder, 1);
            grid.Children.Add(cmdBorder);

            // Console output
            var consoleBorder = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#171C22")),
                Padding = new Thickness(12)
            };
            _console = new TextBox
            {
                IsReadOnly = true,
                TextWrapping = TextWrapping.Wrap,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                Background = Brushes.Transparent,
                Foreground = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#E2E8F0")),
                FontFamily = new FontFamily("Consolas"),
                FontSize = 12.5,
                BorderThickness = new Thickness(0)
            };
            consoleBorder.Child = _console;
            Grid.SetRow(consoleBorder, 2);
            grid.Children.Add(consoleBorder);

            // Footer: interactive input + Stop + Close
            var footer = new DockPanel { Margin = new Thickness(0, 12, 0, 0) };
            var rightBtns = new StackPanel { Orientation = Orientation.Horizontal };
            _stopBtn = UiHelpers.MakeBtn("终止任务", BtnKind.Danger, false, (s, e) => KillProc());
            _stopBtn.Margin = new Thickness(0, 0, 8, 0);
            rightBtns.Children.Add(_stopBtn);

            _closeBtn = UiHelpers.MakeBtn("关闭", BtnKind.Primary, false, (s, e) => Close());
            _closeBtn.IsEnabled = false;
            rightBtns.Children.Add(_closeBtn);
            DockPanel.SetDock(rightBtns, Dock.Right);
            footer.Children.Add(rightBtns);

            var inputDock = new DockPanel { Margin = new Thickness(0, 0, 12, 0) };
            _sendBtn = UiHelpers.MakeBtn("发送", BtnKind.Default, false, (s, e) => SendInput());
            _sendBtn.Margin = new Thickness(6, 0, 0, 0);
            DockPanel.SetDock(_sendBtn, Dock.Right);
            inputDock.Children.Add(_sendBtn);

            _inputBox = UiHelpers.MakeInput("若命令提示选择或输入，可在此输入后回车...", 160);
            _inputBox.KeyDown += (s, e) => { if (e.Key == System.Windows.Input.Key.Enter) SendInput(); };
            inputDock.Children.Add(_inputBox);
            footer.Children.Add(inputDock);

            Grid.SetRow(footer, 3);
            grid.Children.Add(footer);

            Content = grid;

            Closing += (s, e) =>
            {
                if (!_isDone) { _isDone = true; KillProc(); }
            };

            Loaded += (s, e) =>
            {
                _proc = RunWithProgress(
                    Dispatcher,
                    _console,
                    args,
                    () => _isDone,
                    code =>
                    {
                        _isDone = true;
                        _closeBtn.IsEnabled = true;
                        _stopBtn.IsEnabled = false;
                        _inputBox.IsEnabled = false;
                        _sendBtn.IsEnabled = false;
                        if (code == 0)
                        {
                            _statusBadge.Text = "✅ 执行成功";
                            _statusBadge.SetResourceReference(TextBlock.ForegroundProperty, "SuccessBrush");
                            _statusBorder.SetResourceReference(Border.BackgroundProperty, "SuccessSoftBrush");
                        }
                        else
                        {
                            _statusBadge.Text = "❌ 结束 (状态码 " + code + ")";
                            _statusBadge.SetResourceReference(TextBlock.ForegroundProperty, "DangerBrush");
                            _statusBorder.SetResourceReference(Border.BackgroundProperty, "DangerSoftBrush");
                        }
                    }
                );
            };
        }

        public static System.Diagnostics.Process RunWithProgress(
            System.Windows.Threading.Dispatcher dispatcher,
            TextBox console,
            string[] args,
            Func<bool> isStopped,
            Action<int> onDone)
        {
            System.Threading.Timer progTimer = null;
            long targetBytes = 0;
            DateTime dlStartUtc = DateTime.UtcNow;
            bool hasShownProgLine = false;

            Action stopProg = () =>
            {
                targetBytes = 0;
                hasShownProgLine = false;
                if (progTimer != null) { try { progTimer.Dispose(); } catch { } progTimer = null; }
            };

            return ScoopRunner.RunStreamAsync(
                args,
                (line, replaceLast) => dispatcher.BeginInvoke(new Action(() =>
                {
                    var dlMatch = System.Text.RegularExpressions.Regex.Match(line ?? "", @"^Downloading\s+\S+\s+\(([^)]+)\)\.\.\.");
                    if (dlMatch.Success)
                    {
                        AppendConsoleLine(console, line, replaceLast);
                        targetBytes = ScoopRunner.ParseSizeBytes(dlMatch.Groups[1].Value);
                        dlStartUtc = DateTime.UtcNow.AddSeconds(-2);
                        hasShownProgLine = false;
                        var cacheDir = ScoopRunner.GetCacheDir();
                        if (targetBytes > 0 && !string.IsNullOrEmpty(cacheDir) && progTimer == null)
                        {
                            progTimer = new System.Threading.Timer(_ =>
                            {
                                if (targetBytes <= 0 || isStopped()) return;
                                try
                                {
                                    var newest = new System.IO.DirectoryInfo(cacheDir)
                                        .GetFiles()
                                        .Where(f => f.CreationTimeUtc >= dlStartUtc || f.LastWriteTimeUtc >= dlStartUtc)
                                        .OrderByDescending(f => f.CreationTimeUtc)
                                        .FirstOrDefault();
                                    if (newest != null)
                                    {
                                        long cur = new System.IO.FileInfo(newest.FullName).Length;
                                        int pct = (int)Math.Min(100, Math.Round(cur * 100.0 / targetBytes));
                                        string msg = string.Format("下载进度：{0} / {1} ({2}%)",
                                            ScoopRunner.FormatBytes(cur), ScoopRunner.FormatBytes(targetBytes), pct);
                                        dispatcher.BeginInvoke(new Action(() =>
                                        {
                                            if (targetBytes <= 0 || isStopped()) return;
                                            AppendConsoleLine(console, msg, hasShownProgLine);
                                            hasShownProgLine = true;
                                        }));
                                    }
                                }
                                catch { }
                            }, null, 300, 300);
                        }
                    }
                    else
                    {
                        if (!replaceLast && targetBytes > 0) stopProg();
                        AppendConsoleLine(console, line, replaceLast);
                    }
                })),
                code => dispatcher.BeginInvoke(new Action(() =>
                {
                    stopProg();
                    onDone(code);
                }))
            );
        }

        public static void AppendConsoleLine(TextBox tb, string line, bool replaceLast)
        {
            if (replaceLast && tb.Text.Length > 0)
            {
                var txt = tb.Text;
                int end = txt.EndsWith(Environment.NewLine) ? txt.Length - Environment.NewLine.Length : txt.Length;
                int prevNl = txt.LastIndexOf('\n', Math.Max(0, end - 1));
                int start = prevNl >= 0 ? prevNl + 1 : 0;
                tb.Text = txt.Substring(0, start) + line + Environment.NewLine;
            }
            else
            {
                tb.AppendText(line + Environment.NewLine);
            }
            tb.ScrollToEnd();
        }

        private void SendInput()
        {
            if (_isDone || _proc == null) return;
            var txt = _inputBox.Text ?? "";
            try
            {
                _proc.StandardInput.WriteLine(txt);
                _proc.StandardInput.Flush();
                _console.AppendText("> " + txt + Environment.NewLine);
                _console.ScrollToEnd();
                _inputBox.Text = "";
            }
            catch { }
        }

        private void KillProc()
        {
            try
            {
                if (_proc != null && !_proc.HasExited)
                {
                    _proc.Kill();
                    _console.AppendText(Environment.NewLine + "[已手动终止任务]" + Environment.NewLine);
                }
            }
            catch { }
        }
    }
}
