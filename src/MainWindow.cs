using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shell;
using Microsoft.Win32;

namespace ScoopHelper
{
    public class MainWindow : Window
    {
        private readonly List<AppItem> _allApps = new List<AppItem>();
        private readonly List<BucketItem> _allBuckets = new List<BucketItem>();
        private readonly Dictionary<string, StatusItem> _statusMap = new Dictionary<string, StatusItem>(StringComparer.OrdinalIgnoreCase);

        private readonly Dictionary<string, UIElement> _pages = new Dictionary<string, UIElement>();
        private readonly Dictionary<string, Button> _navButtons = new Dictionary<string, Button>();
        private readonly Dictionary<string, Border> _navIndicators = new Dictionary<string, Border>();
        private string _currentTab = "apps";

        private Grid _outerRoot;
        private TextBlock _maxBtnIcon;
        private TextBlock _pageTitleText;
        private TextBlock _pageTitleIcon;
        private TextBlock _pageSub;
        private TextBlock _statsText;
        private TextBlock _statusBannerText;
        private Border _statusBanner;

        // Tab 1 controls
        private TextBox _appFilterBox;
        private StackPanel _appsListPanel;

        // Tab 2 controls
        private TextBox _searchBox;
        private ComboBox _searchModeCombo;
        private ScrollViewer _searchResultsScroll;
        private StackPanel _searchListPanel;
        private Border _searchLogCard;
        private TextBlock _searchLogTitle;
        private TextBox _searchLogConsole;
        private TextBlock _searchHint;
        private TextBox _directNameBox;
        private CheckBox _directGlobalChk;

        // Tab 3 controls
        private StackPanel _bucketsListPanel;
        private WrapPanel _knownBucketsPanel;
        private TextBox _customBucketName;
        private TextBox _customBucketUrl;

        // Tab 4 controls
        private TextBox _cacheConsole;
        private TextBlock _cacheTitleText;

        // Tab 5 controls
        private CheckBox _exportConfigChk;

        [DllImport("dwmapi.dll", PreserveSig = true)]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetProcessWorkingSetSize(IntPtr proc, IntPtr min, IntPtr max);

        private Grid _contentHost;

        private static void TrimWorkingSet()
        {
            try
            {
                GC.Collect(GC.MaxGeneration, GCCollectionMode.Optimized, false);
                SetProcessWorkingSetSize(System.Diagnostics.Process.GetCurrentProcess().Handle, new IntPtr(-1), new IntPtr(-1));
            }
            catch { }
        }

        public MainWindow()
        {
            Title = "Scoop 助手";
            Width = 1000;
            Height = 680;
            MinWidth = 860;
            MinHeight = 560;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            UseLayoutRounding = true;
            SnapsToDevicePixels = true;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
            TextOptions.SetTextRenderingMode(this, TextRenderingMode.ClearType);
            FontFamily = new FontFamily("Microsoft YaHei UI");
            SetResourceReference(BackgroundProperty, "BgBrush");

            SourceInitialized += (s, e) =>
            {
                try
                {
                    var hwnd = new WindowInteropHelper(this).Handle;
                    int pref = 2; // DWMWCP_ROUND (Windows 11 rounded corners)
                    DwmSetWindowAttribute(hwnd, 33, ref pref, sizeof(int));
                }
                catch { }
            };

            // Seamless integrated title bar (no stark white OS bar)
            var chrome = new WindowChrome
            {
                CaptionHeight = 36,
                CornerRadius = new CornerRadius(0),
                GlassFrameThickness = new Thickness(0),
                ResizeBorderThickness = new Thickness(6),
                UseAeroCaptionButtons = false
            };
            WindowChrome.SetWindowChrome(this, chrome);

            StateChanged += (s, e) =>
            {
                if (_outerRoot == null) return;
                _outerRoot.Margin = WindowState == WindowState.Maximized ? new Thickness(7) : new Thickness(0);
                if (_maxBtnIcon != null)
                    _maxBtnIcon.Text = WindowState == WindowState.Maximized ? "\uE923" : "\uE922";
            };

            BuildLayout();
            Loaded += async (s, e) => await RefreshOverviewAsync();
        }

        private Button MakeCaptionBtn(string glyph, bool isClose, RoutedEventHandler onClick, out TextBlock iconTb)
        {
            iconTb = UiHelpers.MakeIcon(glyph, 10.5, "TextBrush");
            var btn = new Button
            {
                Width = 44,
                Height = 34,
                BorderThickness = new Thickness(0),
                FocusVisualStyle = null,
                Content = iconTb,
                Cursor = Cursors.Hand
            };
            WindowChrome.SetIsHitTestVisibleInChrome(btn, true);

            var tpl = new ControlTemplate(typeof(Button));
            var bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            var cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            var hov = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            if (isClose)
            {
                hov.Setters.Add(new Setter(Border.BackgroundProperty, new SolidColorBrush((Color)ColorConverter.ConvertFromString("#E81123")), "bd"));
                hov.Setters.Add(new Setter(Control.ForegroundProperty, Brushes.White));
            }
            else
            {
                hov.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("BorderBrush"), "bd"));
            }
            tpl.Triggers.Add(hov);
            btn.Template = tpl;
            btn.Click += onClick;
            return btn;
        }

        private void BuildLayout()
        {
            _outerRoot = new Grid();
            _outerRoot.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(192) });
            _outerRoot.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // Left Sidebar (full height including top title area)
            var sidebarBorder = new Border
            {
                BorderThickness = new Thickness(0, 0, 1, 0),
                Padding = new Thickness(12, 14, 12, 14)
            };
            sidebarBorder.SetResourceReference(Border.BackgroundProperty, "SidebarBrush");
            sidebarBorder.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");

            var sideDock = new DockPanel();

            // Brand
            var brandPanel = new StackPanel { Margin = new Thickness(8, 6, 8, 20) };
            var brandRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var brandIcon = UiHelpers.MakeIcon("\uE74C", 18, "PrimaryBrush");
            brandIcon.Margin = new Thickness(0, 1, 8, 0);
            var brandTitle = new TextBlock { Text = "Scoop 助手", FontSize = 16.5, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            brandTitle.SetResourceReference(TextBlock.ForegroundProperty, "PrimaryBrush");
            brandRow.Children.Add(brandIcon);
            brandRow.Children.Add(brandTitle);
            brandPanel.Children.Add(brandRow);
            DockPanel.SetDock(brandPanel, Dock.Top);
            sideDock.Children.Add(brandPanel);

            // Bottom Stats
            var statsBox = new Border
            {
                CornerRadius = new CornerRadius(8),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 10, 8)
            };
            statsBox.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            statsBox.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            _statsText = new TextBlock { Text = "正在读取本机 Scoop...", FontSize = 12, LineHeight = 19, TextWrapping = TextWrapping.Wrap };
            _statsText.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            statsBox.Child = _statsText;
            DockPanel.SetDock(statsBox, Dock.Bottom);
            sideDock.Children.Add(statsBox);

            // Nav Items (SF-Symbols-style Segoe Fluent Icons)
            var navStack = new StackPanel();
            AddNavBtn(navStack, "apps", "\uE71D", "我的软件");
            AddNavBtn(navStack, "search", "\uE896", "安装软件");
            AddNavBtn(navStack, "buckets", "\uE8F1", "软件仓库");
            AddNavBtn(navStack, "cleanup", "\uE74D", "清理与体检");
            AddNavBtn(navStack, "backup", "\uE74E", "备份与还原");
            AddNavBtn(navStack, "tools", "\uE90F", "高级工具箱");
            sideDock.Children.Add(navStack);

            sidebarBorder.Child = sideDock;
            Grid.SetColumn(sidebarBorder, 0);
            _outerRoot.Children.Add(sidebarBorder);

            // Right Main Area
            var mainGrid = new Grid();
            mainGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(36) }); // Seamless Caption Bar
            mainGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });     // Page Title + Toolbar
            mainGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            // Seamless Window Caption Bar
            var captionBar = new DockPanel { LastChildFill = false };
            var winBtns = new StackPanel { Orientation = Orientation.Horizontal };
            TextBlock minIc, maxIc, clsIc;
            winBtns.Children.Add(MakeCaptionBtn("\uE921", false, (s, e) => WindowState = WindowState.Minimized, out minIc));
            winBtns.Children.Add(MakeCaptionBtn("\uE922", false, (s, e) => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized, out maxIc));
            _maxBtnIcon = maxIc;
            winBtns.Children.Add(MakeCaptionBtn("\uE8BB", true, (s, e) => Close(), out clsIc));
            DockPanel.SetDock(winBtns, Dock.Right);
            captionBar.Children.Add(winBtns);
            Grid.SetRow(captionBar, 0);
            mainGrid.Children.Add(captionBar);

            // Unified Page Header
            var topHeader = new DockPanel { Margin = new Thickness(22, 4, 22, 12) };
            var topActions = new WrapPanel { VerticalAlignment = VerticalAlignment.Center };

            var themeCombo = UiHelpers.MakeCombo(148);
            themeCombo.Margin = new Thickness(0, 0, 8, 0);
            themeCombo.ToolTip = "切换界面配色主题";
            foreach (var p in ThemeManager.Palettes) themeCombo.Items.Add(p.Name);
            themeCombo.SelectedItem = ThemeManager.LoadSavedThemeName();
            themeCombo.SelectionChanged += (s, e) =>
            {
                if (themeCombo.SelectedItem != null)
                    ThemeManager.ApplyTheme(themeCombo.SelectedItem.ToString());
            };
            topActions.Children.Add(themeCombo);

            var refreshBtn = UiHelpers.MakeBtn("刷新", BtnKind.Default, false, async (s, e) => await RefreshOverviewAsync(), "\uE72C");
            refreshBtn.Margin = new Thickness(0, 0, 8, 0);
            topActions.Children.Add(refreshBtn);

            var checkBtn = UiHelpers.MakeBtn("检查新版本", BtnKind.Primary, false, async (s, e) => await CheckUpdatesAsync(), "\uE895");
            topActions.Children.Add(checkBtn);

            DockPanel.SetDock(topActions, Dock.Right);
            topHeader.Children.Add(topActions);

            var titleStack = new StackPanel();
            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _pageTitleIcon = UiHelpers.MakeIcon("\uE71D", 18, "PrimaryBrush");
            _pageTitleIcon.Margin = new Thickness(0, 1, 8, 0);
            _pageTitleText = new TextBlock { Text = "我的软件", FontSize = 18, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _pageTitleText.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
            titleRow.Children.Add(_pageTitleIcon);
            titleRow.Children.Add(_pageTitleText);

            _pageSub = new TextBlock { Text = "查看已安装的软件、检查更新、卸载或锁定版本", FontSize = 12.5, Margin = new Thickness(0, 3, 0, 0) };
            _pageSub.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            titleStack.Children.Add(titleRow);
            titleStack.Children.Add(_pageSub);
            topHeader.Children.Add(titleStack);

            Grid.SetRow(topHeader, 1);
            mainGrid.Children.Add(topHeader);

            // Content host (lazy-built per tab for low memory)
            _contentHost = new Grid { Margin = new Thickness(22, 2, 22, 18) };
            var appsPage = BuildAppsPage();
            _pages["apps"] = appsPage;
            _contentHost.Children.Add(appsPage);

            Grid.SetRow(_contentHost, 2);
            mainGrid.Children.Add(_contentHost);

            Grid.SetColumn(mainGrid, 1);
            _outerRoot.Children.Add(mainGrid);

            Content = _outerRoot;
            SwitchTab("apps");
        }

        private void AddNavBtn(StackPanel parent, string key, string glyph, string label)
        {
            var btn = new Button
            {
                FocusVisualStyle = null,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                Padding = new Thickness(10, 9, 12, 9),
                Margin = new Thickness(0, 0, 0, 4),
                FontSize = 13.5,
                BorderThickness = new Thickness(0),
                Cursor = Cursors.Hand
            };

            var innerRow = new DockPanel();
            var indicator = new Border
            {
                Width = 3,
                Height = 16,
                CornerRadius = new CornerRadius(2),
                Margin = new Thickness(0, 0, 8, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Visibility = Visibility.Hidden
            };
            indicator.SetResourceReference(Border.BackgroundProperty, "PrimaryBrush");
            DockPanel.SetDock(indicator, Dock.Left);
            innerRow.Children.Add(indicator);
            innerRow.Children.Add(UiHelpers.MakeIconText(glyph, label, 14));
            btn.Content = innerRow;

            var tpl = new ControlTemplate(typeof(Button));
            var bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
            bd.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
            bd.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
            var cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Stretch);
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;
            btn.Template = tpl;
            btn.Click += (s, e) => SwitchTab(key);

            _navButtons[key] = btn;
            _navIndicators[key] = indicator;
            parent.Children.Add(btn);
        }

        private void SwitchTab(string key)
        {
            _currentTab = key;
            var meta = new Dictionary<string, Tuple<string, string, string>>
            {
                { "apps", Tuple.Create("\uE71D", "我的软件", "查看已安装的软件、检查更新、卸载或锁定版本") },
                { "search", Tuple.Create("\uE896", "安装软件", "搜索开源软件并一键安装，支持仅下载到缓存") },
                { "buckets", Tuple.Create("\uE8F1", "软件仓库", "管理您的软件来源频道（Bucket），添加更多可用软件") },
                { "cleanup", Tuple.Create("\uE74D", "清理与体检", "检查运行环境问题、清理旧版本软件与安装包缓存") },
                { "backup", Tuple.Create("\uE74E", "备份与还原", "一键导出当前软件清单，重装电脑后轻松还原") },
                { "tools", Tuple.Create("\uE90F", "高级工具箱", "覆盖配置、快捷命令、别名、制作清单与命令帮助") }
            };
            _pageTitleIcon.Text = meta[key].Item1;
            _pageTitleText.Text = meta[key].Item2;
            _pageSub.Text = meta[key].Item3;

            if (!_pages.ContainsKey(key))
            {
                UIElement page = null;
                if (key == "search") page = BuildSearchPage();
                else if (key == "buckets") { page = BuildBucketsPage(); RenderBucketsList(); }
                else if (key == "cleanup") page = BuildCleanupPage();
                else if (key == "backup") page = BuildBackupPage();
                else if (key == "tools") page = BuildToolsPage();
                if (page != null)
                {
                    _pages[key] = page;
                    _contentHost.Children.Add(page);
                }
            }

            foreach (var kv in _pages)
                kv.Value.Visibility = kv.Key == key ? Visibility.Visible : Visibility.Collapsed;

            foreach (var kv in _navButtons)
            {
                if (kv.Key == key)
                {
                    kv.Value.SetResourceReference(Control.BackgroundProperty, "PrimarySoftBrush");
                    kv.Value.SetResourceReference(Control.ForegroundProperty, "PrimaryBrush");
                    kv.Value.FontWeight = FontWeights.SemiBold;
                    _navIndicators[kv.Key].Visibility = Visibility.Visible;
                }
                else
                {
                    kv.Value.Background = Brushes.Transparent;
                    kv.Value.SetResourceReference(Control.ForegroundProperty, "TextBrush");
                    kv.Value.FontWeight = FontWeights.Normal;
                    _navIndicators[kv.Key].Visibility = Visibility.Hidden;
                }
            }

            if (key == "buckets") { var t = LoadKnownBucketsAsync(); }
            if (key == "cleanup") { var t = LoadCacheAsync(); }
        }

        private Border MakeRowCard(UIElement child)
        {
            var card = new Border
            {
                CornerRadius = new CornerRadius(9),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(14, 10, 14, 10),
                Margin = new Thickness(0, 0, 0, 7),
                Child = child
            };
            card.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            card.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            card.MouseEnter += (s, e) => card.SetResourceReference(Border.BorderBrushProperty, "PrimaryBrush");
            card.MouseLeave += (s, e) => card.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            return card;
        }

        /* ==================== TAB 1: 我的软件 ==================== */
        private UIElement BuildAppsPage()
        {
            var grid = new Grid();
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var toolbar = new DockPanel { Margin = new Thickness(0, 0, 0, 12) };
            var rightToolBtns = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var b1 = UiHelpers.MakeBtn("全部更新", BtnKind.Primary, false, (s, e) =>
                ConfirmAndRun(new[] { "update", "*" }, "更新全部软件", "即将检查并更新所有已安装且未锁定的软件到最新版本。"), "\uE74A");
            b1.Margin = new Thickness(0, 0, 8, 0);
            rightToolBtns.Children.Add(b1);

            var b2 = UiHelpers.MakeBtn("更新 Scoop 本体", BtnKind.Default, false, (s, e) =>
                ConfirmAndRun(new[] { "update" }, "更新 Scoop 本体", "即将更新 Scoop 自身以及所有已添加软件仓库的最新软件清单。"), "\uE895");
            b2.Margin = new Thickness(0, 0, 8, 0);
            rightToolBtns.Children.Add(b2);

            var b3 = UiHelpers.MakeBtn("一键清理旧版", BtnKind.Default, false, (s, e) =>
                ConfirmAndRun(new[] { "cleanup", "*" }, "清理所有旧版本", "即将删除所有软件残留的旧版本文件，释放硬盘空间（不影响当前使用版本）。"), "\uE74D");
            rightToolBtns.Children.Add(b3);

            DockPanel.SetDock(rightToolBtns, Dock.Right);
            toolbar.Children.Add(rightToolBtns);

            _appFilterBox = UiHelpers.MakeInput("输入软件名称筛选...", 180);
            _appFilterBox.VerticalAlignment = VerticalAlignment.Center;
            _appFilterBox.Margin = new Thickness(0, 0, 10, 0);
            _appFilterBox.TextChanged += (s, e) => ApplyAppsFilter();
            toolbar.Children.Add(_appFilterBox);

            Grid.SetRow(toolbar, 0);
            grid.Children.Add(toolbar);

            _statusBannerText = new TextBlock { FontSize = 12.5, TextWrapping = TextWrapping.Wrap };
            _statusBannerText.SetResourceReference(TextBlock.ForegroundProperty, "PrimaryBrush");
            _statusBanner = new Border
            {
                Visibility = Visibility.Collapsed,
                CornerRadius = new CornerRadius(8),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(12, 8, 12, 8),
                Margin = new Thickness(0, 0, 0, 10),
                Child = _statusBannerText
            };
            _statusBanner.SetResourceReference(Border.BackgroundProperty, "PrimarySoftBrush");
            _statusBanner.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            Grid.SetRow(_statusBanner, 1);
            grid.Children.Add(_statusBanner);

            var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new Thickness(0, 0, 4, 0) };
            _appsListPanel = new StackPanel();
            scroll.Content = _appsListPanel;
            Grid.SetRow(scroll, 2);
            grid.Children.Add(scroll);

            return grid;
        }

        private void RenderAppsList(List<AppItem> list)
        {
            _appsListPanel.Children.Clear();
            if (!list.Any())
            {
                var empty = UiHelpers.MakeDesc("没有找到匹配的已安装软件。");
                empty.HorizontalAlignment = HorizontalAlignment.Center;
                empty.Margin = new Thickness(0, 40, 0, 0);
                _appsListPanel.Children.Add(empty);
                return;
            }

            foreach (var item in list)
            {
                var row = new DockPanel();
                var actions = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

                var updBtn = UiHelpers.MakeBtn("更新", BtnKind.Primary, true, (s, ev) =>
                    ConfirmAndRun(new[] { "update", item.Name }, "更新软件 " + item.Name, "即将把 " + item.Name + " 更新到最新版本。"));
                updBtn.Margin = new Thickness(0, 0, 6, 0);
                actions.Children.Add(updBtn);

                var holdBtn = UiHelpers.MakeBtn(item.IsHeld ? "解锁" : "锁定", BtnKind.Default, true, (s, ev) =>
                {
                    if (item.IsHeld)
                        ConfirmAndRun(new[] { "unhold", item.Name }, "解锁软件 " + item.Name, "解锁后，批量更新时将恢复更新该软件。");
                    else
                        ConfirmAndRun(new[] { "hold", item.Name }, "锁定软件 " + item.Name, "锁定后，批量更新时将跳过该软件，保持当前版本不变。");
                });
                holdBtn.Margin = new Thickness(0, 0, 6, 0);
                actions.Children.Add(holdBtn);

                var uninstBtn = UiHelpers.MakeBtn("卸载", BtnKind.Danger, true, (s, ev) =>
                {
                    var dlg = new ConfirmDialog(
                        this,
                        "卸载软件 " + item.Name,
                        "即将从您的电脑中卸载 " + item.Name + "。",
                        new[] { "uninstall", item.Name },
                        "同时彻底删除该软件的个人配置文件（--purge）",
                        purge => purge ? new[] { "uninstall", item.Name, "--purge" } : new[] { "uninstall", item.Name }
                    );
                    if (dlg.ShowDialog() == true) ExecuteWithOutput("正在卸载 " + item.Name, dlg.FinalArgs);
                });
                uninstBtn.Margin = new Thickness(0, 0, 6, 0);
                actions.Children.Add(uninstBtn);

                var moreBtn = UiHelpers.MakeBtn("更多", BtnKind.Default, true, null, "\uE712");
                moreBtn.Click += (s, ev) =>
                {
                    var cm = UiHelpers.MakeModernContextMenu();
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE946", "软件详情 (info)", () => ConfirmAndRun(new[] { "info", item.Name }, "软件详情", "查看 " + item.Name + " 的简介、版本与官网信息。")));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE774", "打开官网 (home)", () => ConfirmAndRun(new[] { "home", item.Name }, "打开官网", "将在默认浏览器中打开 " + item.Name + " 的官方网站。")));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE74D", "清理旧版 (cleanup)", () => ConfirmAndRun(new[] { "cleanup", item.Name }, "清理旧版", "清理 " + item.Name + " 残留的旧版本文件。"), true, cm));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE777", "重置软件 (reset)", () => ConfirmAndRun(new[] { "reset", item.Name }, "重置软件", "重置 " + item.Name + " 的快捷命令与环境变量，解决冲突或切换版本。")));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE8A1", "查看依赖 (depends)", () => ConfirmAndRun(new[] { "depends", item.Name }, "查看依赖", "查看 " + item.Name + " 所依赖的其他软件。"), true, cm));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE8B7", "安装路径 (prefix)", () => ConfirmAndRun(new[] { "prefix", item.Name }, "安装路径", "显示 " + item.Name + " 在硬盘上的安装路径。")));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE8A5", "查看清单 (cat)", () => ConfirmAndRun(new[] { "cat", item.Name }, "查看软件清单", "查看 " + item.Name + " 的原始清单文件内容。")));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uEA18", "安全查毒 (virustotal)", () => ConfirmAndRun(new[] { "virustotal", item.Name }, "安全查毒", "使用 VirusTotal 检查 " + item.Name + " 安装包安全性。"), true, cm));
                    cm.Items.Add(UiHelpers.MakeMenuItem("\uE8AB", "切换来源仓库", () => { var t = SwitchAppBucketAsync(item); }, true, cm));
                    cm.PlacementTarget = moreBtn;
                    cm.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
                    cm.IsOpen = true;
                };
                actions.Children.Add(moreBtn);
                DockPanel.SetDock(actions, Dock.Right);
                row.Children.Add(actions);

                var leftStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
                var titleLine = new WrapPanel { VerticalAlignment = VerticalAlignment.Center };
                var nameTb = new TextBlock
                {
                    Text = item.Name,
                    FontSize = 14,
                    FontWeight = FontWeights.SemiBold,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 10, 0)
                };
                nameTb.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
                titleLine.Children.Add(nameTb);
                titleLine.Children.Add(UiHelpers.MakePill("v" + item.Version, "BgBrush", "MutedBrush"));
                titleLine.Children.Add(UiHelpers.MakePill(item.Source, "PrimarySoftBrush", "PrimaryBrush"));

                if (item.HasUpdate)
                    titleLine.Children.Add(UiHelpers.MakePill(item.StatusText, "WarningSoftBrush", "WarningBrush"));
                else if (item.IsHeld)
                    titleLine.Children.Add(UiHelpers.MakePill("已锁定", "WarningSoftBrush", "WarningBrush"));
                else
                    titleLine.Children.Add(UiHelpers.MakePill(item.StatusText, "SuccessSoftBrush", "SuccessBrush"));

                leftStack.Children.Add(titleLine);

                var metaTb = new TextBlock
                {
                    Text = "最近更新：" + item.Updated,
                    FontSize = 11.5,
                    Margin = new Thickness(0, 4, 0, 0)
                };
                metaTb.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
                leftStack.Children.Add(metaTb);

                row.Children.Add(leftStack);
                _appsListPanel.Children.Add(MakeRowCard(row));
            }
        }

        private async Task SwitchAppBucketAsync(AppItem item)
        {
            if (!_allBuckets.Any())
            {
                ShowNotice("提示", "当前没有可用的软件仓库，请先在“软件仓库”中添加仓库。");
                return;
            }
            var dlg = new SwitchBucketDialog(this, item.Name, item.Source, _allBuckets.Select(b => b.Name));
            if (dlg.ShowDialog() != true || string.IsNullOrEmpty(dlg.SelectedBucket) || dlg.SelectedBucket == item.Source)
                return;

            var res = await ScoopRunner.ExecAsync("prefix", item.Name);
            var prefix = (res.Stdout ?? "").Trim().Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
            if (string.IsNullOrEmpty(prefix) || !Directory.Exists(prefix))
            {
                ShowNotice("切换失败", "未找到 " + item.Name + " 的安装目录。", true);
                return;
            }
            var scoopInstallJson = Path.Combine(prefix, "scoop-install.json");
            var legacyInstallJson = Path.Combine(prefix, "install.json");
            var installJson = File.Exists(scoopInstallJson) ? scoopInstallJson : legacyInstallJson;
            if (!File.Exists(installJson))
            {
                ShowNotice("切换失败", "未找到安装记录文件（scoop-install.json / install.json）：\n" + prefix, true);
                return;
            }

            try
            {
                var content = File.ReadAllText(installJson, System.Text.Encoding.UTF8);
                var rx = new System.Text.RegularExpressions.Regex(@"(""bucket""\s*:\s*"")[^""]*("")");
                string updated;
                if (rx.IsMatch(content))
                {
                    updated = rx.Replace(content, "$1" + dlg.SelectedBucket + "$2", 1);
                }
                else
                {
                    var idx = content.LastIndexOf('}');
                    if (idx < 0) throw new Exception("install.json 格式异常");
                    var before = content.Substring(0, idx).TrimEnd();
                    var comma = before.EndsWith("{") ? "" : ",";
                    updated = before + comma + "\n  \"bucket\": \"" + dlg.SelectedBucket + "\"\n}";
                }
                File.WriteAllText(installJson, updated, new System.Text.UTF8Encoding(false));
                ShowNotice("切换成功", "已将 " + item.Name + " 的来源仓库无损切换为：" + dlg.SelectedBucket);
                await RefreshOverviewAsync();
            }
            catch (Exception ex)
            {
                ShowNotice("切换失败", "修改 install.json 出错：" + ex.Message, true);
            }
        }

        private void ApplyAppsFilter()
        {
            var kw = (_appFilterBox.Text ?? "").Trim().ToLowerInvariant();
            var filtered = _allApps.Where(a => string.IsNullOrEmpty(kw) ||
                a.Name.ToLowerInvariant().Contains(kw) ||
                a.Source.ToLowerInvariant().Contains(kw)).ToList();
            RenderAppsList(filtered);
        }

        /* ==================== TAB 2: 安装软件 ==================== */
        private UIElement BuildSearchPage()
        {
            var grid = new Grid();
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            var sStack = new StackPanel();
            sStack.Children.Add(UiHelpers.MakeTitle("搜索并安装开源软件", 15, "\uE721"));
            sStack.Children.Add(UiHelpers.MakeDesc("输入英文软件名或关键词（如 vscode、ffmpeg、python、7zip），即可从已添加的仓库中搜索。"));

            var bar = new DockPanel();
            var sBtn = UiHelpers.MakeBtn("搜索软件", BtnKind.Primary, false, async (s, e) => await DoSearchAsync(), "\uE721");
            DockPanel.SetDock(sBtn, Dock.Right);
            bar.Children.Add(sBtn);

            _searchModeCombo = UiHelpers.MakeCombo(145);
            _searchModeCombo.Items.Add("高速本地搜索");
            _searchModeCombo.Items.Add("原版完整搜索");
            _searchModeCombo.SelectedIndex = 0;
            _searchModeCombo.Margin = new Thickness(0, 0, 8, 0);
            _searchModeCombo.ToolTip = "高速本地搜索使用 scoop-search 秒级响应；若搜不到可切换为原版完整搜索";
            DockPanel.SetDock(_searchModeCombo, Dock.Right);
            bar.Children.Add(_searchModeCombo);

            _searchBox = UiHelpers.MakeInput("请输入要搜索的软件名（如 git、vlc、obs）...", 200);
            _searchBox.Margin = new Thickness(0, 0, 8, 0);
            _searchBox.KeyDown += async (s, e) => { if (e.Key == Key.Enter) await DoSearchAsync(); };
            bar.Children.Add(_searchBox);
            sStack.Children.Add(bar);

            _searchHint = new TextBlock { Text = "在上方输入关键词并点击“搜索软件”", FontSize = 12, Margin = new Thickness(0, 8, 0, 0) };
            _searchHint.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            sStack.Children.Add(_searchHint);

            var topCard = UiHelpers.MakeCard(sStack, new Thickness(0, 0, 0, 10));
            Grid.SetRow(topCard, 0);
            grid.Children.Add(topCard);

            // Middle host: Search results OR inline install log console
            var midHost = new Grid();
            _searchResultsScroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new Thickness(0, 0, 4, 0) };
            _searchListPanel = new StackPanel();
            _searchResultsScroll.Content = _searchListPanel;
            midHost.Children.Add(_searchResultsScroll);

            var logGrid = new Grid();
            logGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            logGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var logTop = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
            var backBtn = UiHelpers.MakeBtn("返回搜索结果", BtnKind.Default, true, (s, e) =>
            {
                _searchLogCard.Visibility = Visibility.Collapsed;
                _searchResultsScroll.Visibility = Visibility.Visible;
            }, "\uE72B");
            DockPanel.SetDock(backBtn, Dock.Right);
            logTop.Children.Add(backBtn);

            var logTitleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var logIc = UiHelpers.MakeIcon("\uE756", 14, "PrimaryBrush");
            logIc.Margin = new Thickness(0, 1, 8, 0);
            _searchLogTitle = new TextBlock { Text = "安装执行日志", FontSize = 14.5, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _searchLogTitle.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
            logTitleRow.Children.Add(logIc);
            logTitleRow.Children.Add(_searchLogTitle);
            logTop.Children.Add(logTitleRow);
            Grid.SetRow(logTop, 0);
            logGrid.Children.Add(logTop);

            var logBorder = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#171C22")),
                Padding = new Thickness(12)
            };
            _searchLogConsole = new TextBox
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
            logBorder.Child = _searchLogConsole;
            Grid.SetRow(logBorder, 1);
            logGrid.Children.Add(logBorder);

            _searchLogCard = UiHelpers.MakeCard(logGrid, new Thickness(0));
            _searchLogCard.Visibility = Visibility.Collapsed;
            midHost.Children.Add(_searchLogCard);

            Grid.SetRow(midHost, 1);
            grid.Children.Add(midHost);

            var directStack = new StackPanel();
            directStack.Children.Add(UiHelpers.MakeTitle("直接按名称或网址安装", 15, "\uE896"));
            directStack.Children.Add(UiHelpers.MakeDesc("如果您已知道准确名称（如 extras/obs-studio）或 .json 清单网址，可直接安装或仅下载到缓存。"));
            var dRow = new WrapPanel();
            _directNameBox = UiHelpers.MakeInput("例如：extras/obs-studio 或 软件名", 230);
            _directNameBox.VerticalAlignment = VerticalAlignment.Center;
            _directNameBox.Margin = new Thickness(0, 0, 12, 4);
            dRow.Children.Add(_directNameBox);

            _directGlobalChk = UiHelpers.MakeCheckBox("全局安装（所有用户可用）", false);
            _directGlobalChk.VerticalAlignment = VerticalAlignment.Center;
            _directGlobalChk.Margin = new Thickness(0, 0, 14, 4);
            dRow.Children.Add(_directGlobalChk);

            var instBtn = UiHelpers.MakeBtn("立即安装", BtnKind.Primary, false, (s, e) => DoDirectInstall(false), "\uE896");
            instBtn.VerticalAlignment = VerticalAlignment.Center;
            instBtn.Margin = new Thickness(0, 0, 8, 4);
            dRow.Children.Add(instBtn);

            var dlBtn = UiHelpers.MakeBtn("仅下载到缓存", BtnKind.Default, false, (s, e) => DoDirectInstall(true), "\uE74E");
            dlBtn.VerticalAlignment = VerticalAlignment.Center;
            dlBtn.Margin = new Thickness(0, 0, 0, 4);
            dRow.Children.Add(dlBtn);
            directStack.Children.Add(dRow);

            var botCard = UiHelpers.MakeCard(directStack, new Thickness(0, 8, 0, 0));
            Grid.SetRow(botCard, 2);
            grid.Children.Add(botCard);

            return grid;
        }

        private void ConfirmAndRunSearchInline(string[] args, string title, string desc, string logHeader)
        {
            var dlg = new ConfirmDialog(this, title, desc, args);
            if (dlg.ShowDialog() != true) return;

            _searchResultsScroll.Visibility = Visibility.Collapsed;
            _searchLogCard.Visibility = Visibility.Visible;
            _searchLogTitle.Text = logHeader + " — 正在执行...";
            _searchLogConsole.Text = "> " + ScoopRunner.FormatCommand(dlg.FinalArgs) + Environment.NewLine + Environment.NewLine;

            bool inlineDone = false;
            OutputDialog.RunWithProgress(
                Dispatcher,
                _searchLogConsole,
                dlg.FinalArgs,
                () => inlineDone,
                code =>
                {
                    inlineDone = true;
                    _searchLogTitle.Text = logHeader + (code == 0 ? "（执行完成）" : "（结束，状态码 " + code + "）");
                    var t = RefreshOverviewAsync();
                }
            );
        }

        private async Task DoSearchAsync()
        {
            var q = (_searchBox.Text ?? "").Trim();
            if (string.IsNullOrEmpty(q))
            {
                _searchHint.Text = "请先输入软件关键词。";
                return;
            }
            _searchLogCard.Visibility = Visibility.Collapsed;
            _searchResultsScroll.Visibility = Visibility.Visible;

            bool useFast = _searchModeCombo == null || _searchModeCombo.SelectedIndex == 0;
            _searchHint.Text = (useFast ? "正在高速搜索" : "正在使用原版完整搜索") + " “" + q + "”，请稍候...";
            _searchListPanel.Children.Clear();

            var res = await ScoopRunner.SearchAsync(q, useFast);
            var list = ScoopRunner.ParseSearch(res.Stdout);
            _searchHint.Text = list.Count > 0
                ? "共找到 " + list.Count + " 个匹配软件："
                : "没有找到与 “" + q + "” 相关的软件。" + (useFast ? "您可以尝试切换为“原版完整搜索”或去“软件仓库”添加更多仓库。" : "您可以去“软件仓库”添加更多仓库后再试。");

            foreach (var item in list)
            {
                var row = new DockPanel();
                var actions = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

                var b1 = UiHelpers.MakeBtn("安装", BtnKind.Primary, true, (s, ev) =>
                    ConfirmAndRunSearchInline(new[] { "install", item.FullName }, "安装软件 " + item.Name, "即将从 " + item.Bucket + " 仓库下载并安装 " + item.Name + "。", "安装 " + item.Name));
                b1.Margin = new Thickness(0, 0, 6, 0);
                actions.Children.Add(b1);

                var b2 = UiHelpers.MakeBtn("仅下载", BtnKind.Default, true, (s, ev) =>
                    ConfirmAndRunSearchInline(new[] { "download", item.FullName }, "仅下载安装包", "仅将 " + item.Name + " 安装包下载到缓存并校验，不执行安装。", "下载 " + item.Name));
                b2.Margin = new Thickness(0, 0, 6, 0);
                actions.Children.Add(b2);

                actions.Children.Add(UiHelpers.MakeBtn("详情", BtnKind.Default, true, (s, ev) =>
                    ConfirmAndRun(new[] { "info", item.FullName }, "软件详情", "查看 " + item.Name + " 的详细信息与官网。")));

                DockPanel.SetDock(actions, Dock.Right);
                row.Children.Add(actions);

                var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
                var line = new WrapPanel { VerticalAlignment = VerticalAlignment.Center };
                var nm = new TextBlock { Text = item.Name, FontSize = 14, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 10, 0), VerticalAlignment = VerticalAlignment.Center };
                nm.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
                line.Children.Add(nm);
                line.Children.Add(UiHelpers.MakePill("v" + item.Version, "BgBrush", "MutedBrush"));
                line.Children.Add(UiHelpers.MakePill(item.Bucket, "PrimarySoftBrush", "PrimaryBrush"));
                left.Children.Add(line);

                if (!string.IsNullOrEmpty(item.Info))
                {
                    var inf = new TextBlock { Text = item.Info, FontSize = 11.5, Margin = new Thickness(0, 4, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis, ToolTip = item.Info };
                    inf.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
                    left.Children.Add(inf);
                }
                row.Children.Add(left);
                _searchListPanel.Children.Add(MakeRowCard(row));
            }
        }

        private void DoDirectInstall(bool downloadOnly)
        {
            var name = (_directNameBox.Text ?? "").Trim();
            if (string.IsNullOrEmpty(name)) { ShowNotice("提示", "请先输入软件名称或清单地址！"); return; }
            var args = new List<string> { downloadOnly ? "download" : "install", name };
            if (!downloadOnly && _directGlobalChk.IsChecked == true) args.Add("--global");
            ConfirmAndRunSearchInline(
                args.ToArray(),
                downloadOnly ? "仅下载 " + name : "安装软件 " + name,
                downloadOnly ? "即将把 " + name + " 下载到 Scoop 缓存。" : "即将安装 " + name + "。",
                (downloadOnly ? "下载 " : "安装 ") + name
            );
        }

        /* ==================== TAB 3: 软件仓库 ==================== */
        private UIElement BuildBucketsPage()
        {
            var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new Thickness(0, 0, 4, 0) };
            var stack = new StackPanel();

            stack.Children.Add(UiHelpers.MakeTitle("已添加的软件仓库（Bucket）", 15, "\uE8F1"));
            stack.Children.Add(UiHelpers.MakeDesc("软件仓库就像“应用商店的分类频道”，添加更多仓库可以搜到更多软件。"));

            _bucketsListPanel = new StackPanel { Margin = new Thickness(0, 0, 0, 10) };
            stack.Children.Add(_bucketsListPanel);

            var twoCol = new Grid();
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(14) });
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            var knownStack = new StackPanel();
            knownStack.Children.Add(UiHelpers.MakeTitle("官方推荐仓库（一键添加）", 15, "\uE734"));
            knownStack.Children.Add(UiHelpers.MakeDesc("点击未添加的官方仓库即可一键加入。"));
            _knownBucketsPanel = new WrapPanel();
            knownStack.Children.Add(_knownBucketsPanel);
            var leftCard = UiHelpers.MakeCard(knownStack, new Thickness(0));
            Grid.SetColumn(leftCard, 0);
            twoCol.Children.Add(leftCard);

            var customStack = new StackPanel();
            customStack.Children.Add(UiHelpers.MakeTitle("添加第三方 / 自定义仓库", 15, "\uE710"));
            customStack.Children.Add(UiHelpers.MakeDesc("输入仓库英文名和 Git 网址即可添加。"));
            _customBucketName = UiHelpers.MakeInput("仓库英文名（如 mybucket）");
            _customBucketName.Margin = new Thickness(0, 0, 0, 8);
            _customBucketUrl = UiHelpers.MakeInput("Git 网址（https://github.com/...）");
            _customBucketUrl.Margin = new Thickness(0, 0, 0, 10);
            customStack.Children.Add(_customBucketName);
            customStack.Children.Add(_customBucketUrl);
            customStack.Children.Add(UiHelpers.MakeBtn("添加仓库", BtnKind.Primary, false, (s, e) =>
            {
                var n = (_customBucketName.Text ?? "").Trim();
                var u = (_customBucketUrl.Text ?? "").Trim();
                if (string.IsNullOrEmpty(n) || string.IsNullOrEmpty(u)) { ShowNotice("提示", "请填写仓库名称和网址！"); return; }
                ConfirmAndRun(new[] { "bucket", "add", n, u }, "添加自定义仓库 " + n, "即将从 " + u + " 添加软件仓库 " + n + "。");
            }, "\uE710"));
            var rightCard = UiHelpers.MakeCard(customStack, new Thickness(0));
            Grid.SetColumn(rightCard, 2);
            twoCol.Children.Add(rightCard);

            stack.Children.Add(twoCol);
            scroll.Content = stack;
            return scroll;
        }

        private void RenderBucketsList()
        {
            _bucketsListPanel.Children.Clear();
            foreach (var b in _allBuckets)
            {
                var row = new DockPanel();
                var rmBtn = UiHelpers.MakeBtn("移除", BtnKind.Danger, true, (s, e) =>
                    ConfirmAndRun(new[] { "bucket", "rm", b.Name }, "移除仓库 " + b.Name, "即将移除 " + b.Name + " 仓库（已安装的软件不会被卸载）。"));
                rmBtn.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(rmBtn, Dock.Right);
                row.Children.Add(rmBtn);

                var left = new StackPanel();
                var line = new WrapPanel { VerticalAlignment = VerticalAlignment.Center };
                var nm = new TextBlock { Text = b.Name, FontSize = 14, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 10, 0), VerticalAlignment = VerticalAlignment.Center };
                nm.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
                line.Children.Add(nm);
                if (!string.IsNullOrEmpty(b.Manifests))
                    line.Children.Add(UiHelpers.MakePill("收录 " + b.Manifests + " 个软件", "PrimarySoftBrush", "PrimaryBrush"));
                left.Children.Add(line);

                var meta = new TextBlock
                {
                    Text = b.Source + (string.IsNullOrEmpty(b.Updated) ? "" : "  ·  更新于 " + b.Updated),
                    FontSize = 11.5,
                    Margin = new Thickness(0, 4, 0, 0),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    ToolTip = b.Source
                };
                meta.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
                left.Children.Add(meta);

                row.Children.Add(left);
                _bucketsListPanel.Children.Add(MakeRowCard(row));
            }
        }

        private async Task LoadKnownBucketsAsync()
        {
            var res = await ScoopRunner.ExecAsync("bucket", "known");
            var existing = new HashSet<string>(_allBuckets.Select(b => b.Name), StringComparer.OrdinalIgnoreCase);
            _knownBucketsPanel.Children.Clear();
            foreach (var line in (res.Stdout ?? "").Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries))
            {
                var name = line.Trim();
                if (string.IsNullOrEmpty(name) || name.StartsWith("---")) continue;
                var chip = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(10, 6, 10, 6),
                    Margin = new Thickness(0, 0, 8, 8)
                };
                chip.SetResourceReference(Border.BackgroundProperty, "BgBrush");
                chip.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
                var sp = new StackPanel { Orientation = Orientation.Horizontal };
                var lbl = new TextBlock { Text = name, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
                lbl.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
                sp.Children.Add(lbl);
                if (existing.Contains(name))
                {
                    var ok = new TextBlock { Text = "已添加", FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
                    ok.SetResourceReference(TextBlock.ForegroundProperty, "SuccessBrush");
                    sp.Children.Add(ok);
                }
                else
                {
                    sp.Children.Add(UiHelpers.MakeBtn("添加", BtnKind.Primary, true, (s, e) =>
                        ConfirmAndRun(new[] { "bucket", "add", name }, "添加官方仓库 " + name, "即将添加 Scoop 官方仓库 " + name + "。"), "\uE710"));
                }
                chip.Child = sp;
                _knownBucketsPanel.Children.Add(chip);
            }
        }

        /* ==================== TAB 4: 清理与体检 ==================== */
        private UIElement BuildCleanupPage()
        {
            var grid = new Grid();
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var twoCol = new Grid { Margin = new Thickness(0, 0, 0, 14) };
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(14) });
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // Left Card: Checkup
            var chkStack = new StackPanel();
            chkStack.Children.Add(UiHelpers.MakeTitle("系统环境一键体检（checkup）", 15, "\uE9D9"));
            chkStack.Children.Add(UiHelpers.MakeDesc("检查电脑上是否有影响 Scoop 正常运行的环境问题，并给出解决建议。"));
            chkStack.Children.Add(UiHelpers.MakeBtn("开始体检", BtnKind.Primary, false, (s, e) =>
                ConfirmAndRunInline(new[] { "checkup" }, "运行系统体检", "即将检查 Scoop 运行环境，结果将直接显示在下方执行日志框中。", "系统环境体检日志（checkup）"), "\uE9D9"));
            var c1 = UiHelpers.MakeCard(chkStack, new Thickness(0));
            Grid.SetColumn(c1, 0);
            twoCol.Children.Add(c1);

            // Right Card: Separate Cleanup & Cache Clear (consistent button heights!)
            var clnStack = new StackPanel();
            clnStack.Children.Add(UiHelpers.MakeTitle("旧版本与缓存清理", 15, "\uE74D"));
            clnStack.Children.Add(UiHelpers.MakeDesc("清理软件更新后保留的旧版本文件，或清空下载安装包缓存，释放硬盘空间。"));
            var clnBtns = new WrapPanel();
            var cb1 = UiHelpers.MakeBtn("清理全部旧版本", BtnKind.Default, false, (s, e) =>
                ConfirmAndRunInline(new[] { "cleanup", "*" }, "清理全部旧版本", "即将删除所有软件的旧版本文件，保留当前版本。执行日志将显示在下方。", "旧版本清理日志（cleanup *）"), "\uE74D");
            cb1.Margin = new Thickness(0, 0, 8, 4);
            clnBtns.Children.Add(cb1);

            var cb2 = UiHelpers.MakeBtn("清空下载缓存", BtnKind.Danger, false, (s, e) =>
                ConfirmAndRunInline(new[] { "cache", "rm", "*" }, "清空下载缓存", "即将删除所有已下载的安装包缓存文件（已安装软件不受影响）。执行日志将显示在下方。", "缓存清理日志（cache rm *）"), "\uE74D");
            cb2.Margin = new Thickness(0, 0, 0, 4);
            clnBtns.Children.Add(cb2);

            clnStack.Children.Add(clnBtns);
            var c2 = UiHelpers.MakeCard(clnStack, new Thickness(0));
            Grid.SetColumn(c2, 2);
            twoCol.Children.Add(c2);

            Grid.SetRow(twoCol, 0);
            grid.Children.Add(twoCol);

            // Bottom Card: Cache List & Inline Command Output Console (only Refresh button on the right!)
            var cacheGrid = new Grid();
            cacheGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            cacheGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            cacheGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var cacheTop = new DockPanel();
            var refC = UiHelpers.MakeBtn("刷新", BtnKind.Default, true, async (s, e) => await LoadCacheAsync(), "\uE72C");
            DockPanel.SetDock(refC, Dock.Right);
            cacheTop.Children.Add(refC);

            var titlePanel = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var cIcon = UiHelpers.MakeIcon("\uE7B8", 15, "PrimaryBrush");
            cIcon.Margin = new Thickness(0, 1, 8, 0);
            _cacheTitleText = new TextBlock { Text = "下载安装包缓存管理（cache）", FontSize = 15, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _cacheTitleText.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
            titlePanel.Children.Add(cIcon);
            titlePanel.Children.Add(_cacheTitleText);
            cacheTop.Children.Add(titlePanel);

            Grid.SetRow(cacheTop, 0);
            cacheGrid.Children.Add(cacheTop);

            var cd = UiHelpers.MakeDesc("这里既显示当前缓存列表，也直接作为上方“体检 / 清理”命令的实时输出日志框。");
            Grid.SetRow(cd, 1);
            cacheGrid.Children.Add(cd);

            var consoleBorder = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = new SolidColorBrush((Color)ColorConverter.ConvertFromString("#171C22")),
                Padding = new Thickness(12)
            };
            _cacheConsole = new TextBox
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
            consoleBorder.Child = _cacheConsole;
            Grid.SetRow(consoleBorder, 2);
            cacheGrid.Children.Add(consoleBorder);

            var cacheCard = UiHelpers.MakeCard(cacheGrid, new Thickness(0));
            Grid.SetRow(cacheCard, 1);
            grid.Children.Add(cacheCard);

            return grid;
        }

        private void ConfirmAndRunInline(string[] args, string title, string desc, string consoleHeader)
        {
            var dlg = new ConfirmDialog(this, title, desc, args);
            if (dlg.ShowDialog() != true) return;

            _cacheTitleText.Text = consoleHeader + " — 正在执行...";
            _cacheConsole.Text = "> " + ScoopRunner.FormatCommand(dlg.FinalArgs) + Environment.NewLine + Environment.NewLine;

            ScoopRunner.RunStreamAsync(
                dlg.FinalArgs,
                (line, replaceLast) => Dispatcher.BeginInvoke(new Action(() =>
                {
                    OutputDialog.AppendConsoleLine(_cacheConsole, line, replaceLast);
                })),
                code => Dispatcher.BeginInvoke(new Action(() =>
                {
                    _cacheTitleText.Text = consoleHeader + (code == 0 ? "（执行完成）" : "（结束，状态码 " + code + "）");
                    var t = RefreshOverviewAsync();
                }))
            );
        }

        private async Task LoadCacheAsync()
        {
            _cacheTitleText.Text = "下载安装包缓存管理（cache）";
            _cacheConsole.Text = "正在读取缓存信息...";
            var res = await ScoopRunner.ExecAsync("cache", "show");
            var txt = (res.Stdout + "\n" + res.Stderr).Trim();
            _cacheConsole.Text = string.IsNullOrEmpty(txt) ? "当前没有任何下载缓存文件，非常干净！" : txt;
        }

        /* ==================== TAB 5: 备份与还原 ==================== */
        private UIElement BuildBackupPage()
        {
            var twoCol = new Grid { VerticalAlignment = VerticalAlignment.Top };
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(14) });
            twoCol.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            var expDock = new DockPanel();
            var expBtn = UiHelpers.MakeBtn("生成并保存清单文件", BtnKind.Primary, false, async (s, e) => await DoExportAsync(), "\uE74E");
            expBtn.HorizontalAlignment = HorizontalAlignment.Left;
            expBtn.Margin = new Thickness(0, 12, 0, 0);
            DockPanel.SetDock(expBtn, Dock.Bottom);
            expDock.Children.Add(expBtn);

            var expStack = new StackPanel();
            expStack.Children.Add(UiHelpers.MakeTitle("导出软件清单（export）", 15, "\uEDE1"));
            expStack.Children.Add(UiHelpers.MakeDesc("把当前已安装的软件和仓库打包成 .json 清单文件保存下来，重装系统或换电脑时方便一键恢复。"));
            _exportConfigChk = UiHelpers.MakeCheckBox("同时包含 Scoop 个人设置（如代理配置）", true);
            expStack.Children.Add(_exportConfigChk);
            expDock.Children.Add(expStack);

            var c1 = UiHelpers.MakeCard(expDock, new Thickness(0));
            Grid.SetColumn(c1, 0);
            twoCol.Children.Add(c1);

            var impDock = new DockPanel();
            var impBtn = UiHelpers.MakeBtn("选择清单文件并导入", BtnKind.Primary, false, (s, e) => DoImport(), "\uE8E5");
            impBtn.HorizontalAlignment = HorizontalAlignment.Left;
            impBtn.Margin = new Thickness(0, 12, 0, 0);
            DockPanel.SetDock(impBtn, Dock.Bottom);
            impDock.Children.Add(impBtn);

            var impStack = new StackPanel();
            impStack.Children.Add(UiHelpers.MakeTitle("从清单文件还原（import）", 15, "\uE8B5"));
            impStack.Children.Add(UiHelpers.MakeDesc("选择之前导出的 .json 清单文件，Scoop 会自动帮您把里面的软件仓库和软件全部装回来。"));
            impDock.Children.Add(impStack);

            var c2 = UiHelpers.MakeCard(impDock, new Thickness(0));
            Grid.SetColumn(c2, 2);
            twoCol.Children.Add(c2);

            return twoCol;
        }

        private async Task DoExportAsync()
        {
            var withCfg = _exportConfigChk.IsChecked == true;
            var args = withCfg ? new[] { "export", "--config" } : new[] { "export" };
            var dlg = new ConfirmDialog(this, "导出软件清单", "即将导出当前已安装的软件和仓库清单，并让您选择保存位置。", args);
            if (dlg.ShowDialog() != true) return;

            var sfd = new SaveFileDialog
            {
                Title = "保存 Scoop 软件清单",
                Filter = "JSON 文件 (*.json)|*.json",
                FileName = "scoop-backup-" + DateTime.Now.ToString("yyyy-MM-dd") + ".json"
            };
            if (sfd.ShowDialog() != true) return;

            var res = await ScoopRunner.ExecAsync(args);
            if (res.Code == 0 && !string.IsNullOrWhiteSpace(res.Stdout))
            {
                File.WriteAllText(sfd.FileName, res.Stdout, System.Text.Encoding.UTF8);
                ShowNotice("导出成功", "清单已成功保存到：\n" + sfd.FileName);
            }
            else
            {
                ShowNotice("导出失败", "导出失败：" + res.Stderr, true);
            }
        }

        private void DoImport()
        {
            var ofd = new OpenFileDialog
            {
                Title = "选择要还原的 Scoop 清单文件",
                Filter = "JSON 文件 (*.json)|*.json|所有文件 (*.*)|*.*"
            };
            if (ofd.ShowDialog() != true) return;
            ConfirmAndRun(
                new[] { "import", ofd.FileName },
                "从清单导入安装",
                "即将读取清单文件并自动安装里面记录的仓库和软件：\n" + Path.GetFileName(ofd.FileName)
            );
        }

        /* ==================== TAB 6: 高级工具箱 ==================== */
        private UIElement BuildToolsPage()
        {
            var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new Thickness(0, 0, 4, 0) };
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(14) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            // 1. Config
            var cfgDock = new DockPanel();
            var cfgKey = UiHelpers.MakeInput("设置项名（如 proxy）", 120); cfgKey.Margin = new Thickness(0, 0, 8, 4);
            var cfgVal = UiHelpers.MakeInput("设置值（如 127.0.0.1:7890）", 150); cfgVal.Margin = new Thickness(0, 0, 0, 4);
            var cfgBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            AddToolBtn(cfgBtns, "保存", BtnKind.Primary, () =>
            {
                if (string.IsNullOrWhiteSpace(cfgKey.Text) || string.IsNullOrWhiteSpace(cfgVal.Text)) { ShowNotice("提示", "请填写设置项名和值！"); return; }
                ConfirmAndRun(new[] { "config", cfgKey.Text.Trim(), cfgVal.Text.Trim() }, "修改设置", "即将设置 " + cfgKey.Text.Trim() + " = " + cfgVal.Text.Trim());
            }, "\uE74E");
            AddToolBtn(cfgBtns, "删除项", BtnKind.Danger, () =>
            {
                if (string.IsNullOrWhiteSpace(cfgKey.Text)) { ShowNotice("提示", "请填写设置项名！"); return; }
                ConfirmAndRun(new[] { "config", "rm", cfgKey.Text.Trim() }, "删除设置项", "即将移除配置项 " + cfgKey.Text.Trim());
            }, "\uE74D");
            AddToolBtn(cfgBtns, "查看全部", BtnKind.Default, () =>
                ConfirmAndRun(new[] { "config" }, "查看全部设置", "即将列出 Scoop 当前所有配置。"), "\uE8FD");
            DockPanel.SetDock(cfgBtns, Dock.Bottom);
            cfgDock.Children.Add(cfgBtns);

            var cfgStack = new StackPanel();
            cfgStack.Children.Add(UiHelpers.MakeTitle("Scoop 基础设置（config）", 15, "\uE713"));
            cfgStack.Children.Add(UiHelpers.MakeDesc("查看或修改配置，如 proxy（代理）、aria2-enabled（多线程）。"));
            var cfgInputs = new WrapPanel(); cfgInputs.Children.Add(cfgKey); cfgInputs.Children.Add(cfgVal);
            cfgStack.Children.Add(cfgInputs);
            cfgDock.Children.Add(cfgStack);
            var card1 = UiHelpers.MakeCard(cfgDock);
            Grid.SetRow(card1, 0); Grid.SetColumn(card1, 0);
            grid.Children.Add(card1);

            // 2. Which
            var whDock = new DockPanel();
            var whInput = UiHelpers.MakeInput("输入命令名（如 git）"); whInput.Margin = new Thickness(0, 0, 0, 4);
            var whBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            AddToolBtn(whBtns, "查找路径", BtnKind.Primary, () =>
            {
                if (string.IsNullOrWhiteSpace(whInput.Text)) { ShowNotice("提示", "请先输入命令名！"); return; }
                ConfirmAndRun(new[] { "which", whInput.Text.Trim() }, "查找命令位置", "即将查找 " + whInput.Text.Trim() + " 对应的可执行文件路径。");
            }, "\uE721");
            DockPanel.SetDock(whBtns, Dock.Bottom);
            whDock.Children.Add(whBtns);

            var whStack = new StackPanel();
            whStack.Children.Add(UiHelpers.MakeTitle("查找命令位置（which）", 15, "\uE721"));
            whStack.Children.Add(UiHelpers.MakeDesc("输入命令名（如 git、python），查看它对应电脑上哪个程序文件。"));
            whStack.Children.Add(whInput);
            whDock.Children.Add(whStack);
            var card2 = UiHelpers.MakeCard(whDock);
            Grid.SetRow(card2, 0); Grid.SetColumn(card2, 2);
            grid.Children.Add(card2);

            // 3. Shim
            var shDock = new DockPanel();
            var shName = UiHelpers.MakeInput("命令名", 110); shName.Margin = new Thickness(0, 0, 8, 4);
            var shPath = UiHelpers.MakeInput("程序路径（添加时填）", 140); shPath.Margin = new Thickness(0, 0, 0, 4);
            var shBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            AddToolBtn(shBtns, "列出", BtnKind.Default, () => ConfirmAndRun(new[] { "shim", "list" }, "列出全部垫片", "即将列出所有 Scoop 快捷命令垫片。"), "\uE8FD");
            AddToolBtn(shBtns, "详情", BtnKind.Default, () => { if (string.IsNullOrWhiteSpace(shName.Text)) { ShowNotice("提示", "请先填写命令名！"); return; } ConfirmAndRun(new[] { "shim", "info", shName.Text.Trim() }, "垫片详情", "查看垫片详情。"); });
            AddToolBtn(shBtns, "添加", BtnKind.Primary, () => { if (string.IsNullOrWhiteSpace(shName.Text) || string.IsNullOrWhiteSpace(shPath.Text)) { ShowNotice("提示", "添加垫片请填写命令名和程序路径！"); return; } ConfirmAndRun(new[] { "shim", "add", shName.Text.Trim(), shPath.Text.Trim() }, "添加垫片", "为指定程序创建快捷命令垫片。"); });
            AddToolBtn(shBtns, "切换", BtnKind.Default, () => { if (string.IsNullOrWhiteSpace(shName.Text)) { ShowNotice("提示", "请先填写命令名！"); return; } ConfirmAndRun(new[] { "shim", "alter", shName.Text.Trim() }, "切换垫片目标", "切换该快捷命令指向的软件版本。"); });
            AddToolBtn(shBtns, "删除", BtnKind.Danger, () => { if (string.IsNullOrWhiteSpace(shName.Text)) { ShowNotice("提示", "请先填写命令名！"); return; } ConfirmAndRun(new[] { "shim", "rm", shName.Text.Trim() }, "删除垫片", "移除该快捷命令垫片。"); });
            DockPanel.SetDock(shBtns, Dock.Bottom);
            shDock.Children.Add(shBtns);

            var shStack = new StackPanel();
            shStack.Children.Add(UiHelpers.MakeTitle("快捷命令垫片管理（shim）", 15, "\uE71B"));
            shStack.Children.Add(UiHelpers.MakeDesc("管理 Scoop 自动生成的命令行快捷方式（垫片）。"));
            var shInputs = new WrapPanel(); shInputs.Children.Add(shName); shInputs.Children.Add(shPath);
            shStack.Children.Add(shInputs);
            shDock.Children.Add(shStack);
            var card3 = UiHelpers.MakeCard(shDock);
            Grid.SetRow(card3, 1); Grid.SetColumn(card3, 0);
            grid.Children.Add(card3);

            // 4. Alias
            var alDock = new DockPanel();
            var alName = UiHelpers.MakeInput("别名（如 up）", 100); alName.Margin = new Thickness(0, 0, 8, 4);
            var alCmd = UiHelpers.MakeInput("对应命令（如 update *）", 150); alCmd.Margin = new Thickness(0, 0, 0, 4);
            var alBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            AddToolBtn(alBtns, "列出别名", BtnKind.Default, () => ConfirmAndRun(new[] { "alias", "list" }, "查看全部别名", "即将列出所有命令别名。"), "\uE8FD");
            AddToolBtn(alBtns, "添加别名", BtnKind.Primary, () => { if (string.IsNullOrWhiteSpace(alName.Text) || string.IsNullOrWhiteSpace(alCmd.Text)) { ShowNotice("提示", "添加别名请填写别名和对应命令！"); return; } ConfirmAndRun(new[] { "alias", "add", alName.Text.Trim(), alCmd.Text.Trim(), "自定义别名" }, "添加别名", "添加快捷命令别名。"); });
            AddToolBtn(alBtns, "删除别名", BtnKind.Danger, () => { if (string.IsNullOrWhiteSpace(alName.Text)) { ShowNotice("提示", "请先填写要删除的别名！"); return; } ConfirmAndRun(new[] { "alias", "rm", alName.Text.Trim() }, "删除别名", "删除指定命令别名。"); });
            DockPanel.SetDock(alBtns, Dock.Bottom);
            alDock.Children.Add(alBtns);

            var alStack = new StackPanel();
            alStack.Children.Add(UiHelpers.MakeTitle("命令别名管理（alias）", 15, "\uE945"));
            alStack.Children.Add(UiHelpers.MakeDesc("为常用的长命令起一个简短的别名。"));
            var alInputs = new WrapPanel(); alInputs.Children.Add(alName); alInputs.Children.Add(alCmd);
            alStack.Children.Add(alInputs);
            alDock.Children.Add(alStack);
            var card4 = UiHelpers.MakeCard(alDock);
            Grid.SetRow(card4, 1); Grid.SetColumn(card4, 2);
            grid.Children.Add(card4);

            // 5. Create
            var crDock = new DockPanel();
            var crInput = UiHelpers.MakeInput("安装包下载链接（https://...）"); crInput.Margin = new Thickness(0, 0, 0, 4);
            var crBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            AddToolBtn(crBtns, "生成清单模板", BtnKind.Primary, () =>
            {
                if (string.IsNullOrWhiteSpace(crInput.Text)) { ShowNotice("提示", "请填写下载链接！"); return; }
                ConfirmAndRun(new[] { "create", crInput.Text.Trim() }, "生成自定义清单", "即将根据下载链接生成 Scoop 清单文件模板。");
            }, "\uE943");
            DockPanel.SetDock(crBtns, Dock.Bottom);
            crDock.Children.Add(crBtns);

            var crStack = new StackPanel();
            crStack.Children.Add(UiHelpers.MakeTitle("制作自定义软件清单（create）", 15, "\uE943"));
            crStack.Children.Add(UiHelpers.MakeDesc("填入软件安装包下载链接，自动生成 Scoop 清单模板。"));
            crStack.Children.Add(crInput);
            crDock.Children.Add(crStack);
            var card5 = UiHelpers.MakeCard(crDock, new Thickness(0));
            Grid.SetRow(card5, 2); Grid.SetColumn(card5, 0);
            grid.Children.Add(card5);

            // 6. Help
            var hpDock = new DockPanel();
            var hpCombo = UiHelpers.MakeCombo(180);
            hpCombo.HorizontalAlignment = HorizontalAlignment.Left;
            hpCombo.Margin = new Thickness(0, 0, 0, 4);
            foreach (var c in new[] { "install", "uninstall", "update", "list", "search", "status", "bucket", "cleanup", "cache", "hold", "unhold", "reset", "info", "home", "depends", "download", "prefix", "cat", "checkup", "config", "export", "import", "shim", "alias", "which", "virustotal", "create" })
                hpCombo.Items.Add(c);
            hpCombo.SelectedIndex = 0;

            var hpBtns = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            AddToolBtn(hpBtns, "查看说明文档", BtnKind.Primary, () =>
                ConfirmAndRun(new[] { "help", hpCombo.SelectedItem.ToString() }, "命令说明书：" + hpCombo.SelectedItem, "即将显示该命令的官方帮助文档。"), "\uE8F3");
            DockPanel.SetDock(hpBtns, Dock.Bottom);
            hpDock.Children.Add(hpBtns);

            var hpStack = new StackPanel();
            hpStack.Children.Add(UiHelpers.MakeTitle("命令说明书（help）", 15, "\uE8F3"));
            hpStack.Children.Add(UiHelpers.MakeDesc("选择任意 Scoop 原始命令查看官方详细说明。"));
            hpStack.Children.Add(hpCombo);
            hpDock.Children.Add(hpStack);
            var card6 = UiHelpers.MakeCard(hpDock, new Thickness(0));
            Grid.SetRow(card6, 2); Grid.SetColumn(card6, 2);
            grid.Children.Add(card6);

            scroll.Content = grid;
            return scroll;
        }

        private void AddToolBtn(WrapPanel panel, string text, BtnKind kind, Action onClick, string glyph = null)
        {
            var b = UiHelpers.MakeBtn(text, kind, true, (s, e) => onClick(), glyph);
            b.Margin = new Thickness(0, 0, 6, 4);
            panel.Children.Add(b);
        }

        /* ==================== Core Execution & Refresh ==================== */
        private void ShowNotice(string title, string message, bool isError = false)
        {
            var dlg = new NoticeDialog(this, title, message, isError);
            dlg.ShowDialog();
        }

        private void ConfirmAndRun(string[] args, string title, string desc)
        {
            var dlg = new ConfirmDialog(this, title, desc, args);
            if (dlg.ShowDialog() == true)
                ExecuteWithOutput(title, dlg.FinalArgs);
        }

        private void ExecuteWithOutput(string title, string[] args)
        {
            var outDlg = new OutputDialog(this, title, args);
            outDlg.ShowDialog();
            var t = RefreshOverviewAsync();
        }

        private async Task RefreshOverviewAsync()
        {
            _statsText.Text = "正在读取本机 Scoop...";
            var tList = ScoopRunner.ExecAsync("list");
            var tBucket = ScoopRunner.ExecAsync("bucket", "list");
            var tVer = ScoopRunner.ExecAsync("--version");
            await Task.WhenAll(tList, tBucket, tVer);

            _allApps.Clear();
            _allApps.AddRange(ScoopRunner.ParseApps(tList.Result.Stdout));
            int remainingUpdates = 0;
            foreach (var app in _allApps)
            {
                StatusItem st;
                if (_statusMap.TryGetValue(app.Name, out st) && !string.IsNullOrEmpty(st.Latest))
                {
                    if (st.Latest != app.Version)
                    {
                        app.HasUpdate = true;
                        app.LatestVersion = st.Latest;
                        app.StatusText = "可更新 → " + st.Latest;
                        remainingUpdates++;
                    }
                    else
                    {
                        _statusMap.Remove(app.Name);
                    }
                }
            }
            if (_statusBanner.Visibility == Visibility.Visible)
            {
                if (remainingUpdates > 0)
                {
                    _statusBanner.SetResourceReference(Border.BackgroundProperty, "WarningSoftBrush");
                    _statusBannerText.SetResourceReference(TextBlock.ForegroundProperty, "WarningBrush");
                    _statusBannerText.Text = "检查完成：发现 " + remainingUpdates + " 个软件有新版本可更新！";
                }
                else if (_statusMap.Count == 0)
                {
                    _statusBanner.SetResourceReference(Border.BackgroundProperty, "SuccessSoftBrush");
                    _statusBannerText.SetResourceReference(TextBlock.ForegroundProperty, "SuccessBrush");
                    _statusBannerText.Text = "检查完成：您当前所有软件均已是最新版本！";
                }
            }

            _allBuckets.Clear();
            _allBuckets.AddRange(ScoopRunner.ParseBuckets(tBucket.Result.Stdout));

            var verLine = (tVer.Result.Stdout ?? "")
                .Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries)
                .FirstOrDefault(l => l.Trim().StartsWith("v", StringComparison.OrdinalIgnoreCase)) ?? "已安装";

            _statsText.Text = "Scoop：" + verLine.Trim().Split(' ')[0] +
                              "\n已装软件：" + _allApps.Count + " 个\n软件仓库：" + _allBuckets.Count + " 个";

            ApplyAppsFilter();
            if (_bucketsListPanel != null) RenderBucketsList();
            if (_currentTab == "buckets") { var t = LoadKnownBucketsAsync(); }
            TrimWorkingSet();
        }

        private async Task CheckUpdatesAsync()
        {
            _statusBanner.Visibility = Visibility.Visible;
            _statusBannerText.Text = "正在检查所有软件是否有新版本，请稍候...";
            var res = await ScoopRunner.ExecAsync("status");
            var items = ScoopRunner.ParseStatus(res.Stdout);
            _statusMap.Clear();
            foreach (var it in items) _statusMap[it.Name] = it;

            int updatable = items.Count(i => !string.IsNullOrEmpty(i.Latest) && i.Latest != i.Installed);
            if (updatable > 0)
            {
                _statusBanner.SetResourceReference(Border.BackgroundProperty, "WarningSoftBrush");
                _statusBannerText.SetResourceReference(TextBlock.ForegroundProperty, "WarningBrush");
                _statusBannerText.Text = "检查完成：发现 " + updatable + " 个软件有新版本可更新！";
            }
            else
            {
                _statusBanner.SetResourceReference(Border.BackgroundProperty, "SuccessSoftBrush");
                _statusBannerText.SetResourceReference(TextBlock.ForegroundProperty, "SuccessBrush");
                _statusBannerText.Text = "检查完成：您当前所有软件均已是最新版本！";
            }
            await RefreshOverviewAsync();
        }
    }
}
