using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace ScoopHelper
{
    public enum BtnKind { Default, Primary, Success, Warning, Danger }

    public static class UiHelpers
    {
        private static readonly FontFamily IconFont = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets");
        private static readonly FontFamily TextFont = new FontFamily("Microsoft YaHei UI");
        private static readonly System.Collections.Generic.Dictionary<BtnKind, Style> _btnStyleCache = new System.Collections.Generic.Dictionary<BtnKind, Style>();
        private static ControlTemplate _inputTplCache;
        private static ControlTemplate _checkBoxTplCache;
        private static ControlTemplate _comboTplCache;

        public static void ApplyGlobalScrollBarStyle()
        {
            const string xaml = @"
<Style xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
       xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
       TargetType=""{x:Type ScrollBar}"">
  <Setter Property=""Width"" Value=""7""/>
  <Setter Property=""MinWidth"" Value=""7""/>
  <Setter Property=""Background"" Value=""Transparent""/>
  <Setter Property=""Template"">
    <Setter.Value>
      <ControlTemplate TargetType=""{x:Type ScrollBar}"">
        <Track x:Name=""PART_Track"" IsDirectionReversed=""True"">
          <Track.DecreaseRepeatButton>
            <RepeatButton Command=""ScrollBar.PageUpCommand"" Opacity=""0"" Focusable=""False""/>
          </Track.DecreaseRepeatButton>
          <Track.Thumb>
            <Thumb>
              <Thumb.Template>
                <ControlTemplate TargetType=""{x:Type Thumb}"">
                  <Border x:Name=""tb"" CornerRadius=""3.5"" Background=""{DynamicResource BorderBrush}"" Opacity=""0.9""/>
                  <ControlTemplate.Triggers>
                    <Trigger Property=""IsMouseOver"" Value=""True"">
                      <Setter TargetName=""tb"" Property=""Background"" Value=""{DynamicResource MutedBrush}""/>
                      <Setter TargetName=""tb"" Property=""Opacity"" Value=""0.7""/>
                    </Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Thumb.Template>
            </Thumb>
          </Track.Thumb>
          <Track.IncreaseRepeatButton>
            <RepeatButton Command=""ScrollBar.PageDownCommand"" Opacity=""0"" Focusable=""False""/>
          </Track.IncreaseRepeatButton>
        </Track>
        <ControlTemplate.Triggers>
          <Trigger Property=""Orientation"" Value=""Horizontal"">
            <Setter Property=""Width"" Value=""Auto""/>
            <Setter Property=""MinWidth"" Value=""0""/>
            <Setter Property=""Height"" Value=""7""/>
            <Setter Property=""MinHeight"" Value=""7""/>
            <Setter TargetName=""PART_Track"" Property=""IsDirectionReversed"" Value=""False""/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>";
            Application.Current.Resources[typeof(ScrollBar)] = (Style)System.Windows.Markup.XamlReader.Parse(xaml);
        }

        public static TextBlock MakeIcon(string glyph, double size = 14, string fgKey = null)
        {
            var tb = new TextBlock
            {
                Text = glyph,
                FontFamily = IconFont,
                FontSize = size,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center
            };
            if (!string.IsNullOrEmpty(fgKey))
                tb.SetResourceReference(TextBlock.ForegroundProperty, fgKey);
            return tb;
        }

        public static StackPanel MakeIconText(string glyph, string text, double iconSize = 13.5, string fgKey = null)
        {
            var sp = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (!string.IsNullOrEmpty(glyph))
            {
                var ic = MakeIcon(glyph, iconSize, fgKey);
                ic.Margin = new Thickness(0, 1, 7, 0);
                sp.Children.Add(ic);
            }
            var tb = new TextBlock { Text = text, VerticalAlignment = VerticalAlignment.Center };
            if (!string.IsNullOrEmpty(fgKey))
                tb.SetResourceReference(TextBlock.ForegroundProperty, fgKey);
            sp.Children.Add(tb);
            return sp;
        }

        public static Style MakeButtonStyle(BtnKind kind)
        {
            Style cached;
            if (_btnStyleCache.TryGetValue(kind, out cached)) return cached;

            var style = new Style(typeof(Button));
            style.Setters.Add(new Setter(FrameworkElement.FocusVisualStyleProperty, null));
            style.Setters.Add(new Setter(Control.FontFamilyProperty, TextFont));
            style.Setters.Add(new Setter(Control.FontSizeProperty, 13.0));
            style.Setters.Add(new Setter(Control.CursorProperty, System.Windows.Input.Cursors.Hand));
            style.Setters.Add(new Setter(Control.VerticalContentAlignmentProperty, VerticalAlignment.Center));
            style.Setters.Add(new Setter(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Center));
            style.Setters.Add(new Setter(FrameworkElement.SnapsToDevicePixelsProperty, true));

            string bgKey = "CardBrush", fgKey = "TextBrush", bdKey = "BorderBrush";
            if (kind == BtnKind.Primary) { bgKey = "PrimaryBrush"; fgKey = null; bdKey = "PrimaryBrush"; }
            else if (kind == BtnKind.Success) { bgKey = "SuccessBrush"; fgKey = null; bdKey = "SuccessBrush"; }
            else if (kind == BtnKind.Warning) { bgKey = "WarningSoftBrush"; fgKey = "WarningBrush"; bdKey = "BorderBrush"; }
            else if (kind == BtnKind.Danger) { bgKey = "DangerSoftBrush"; fgKey = "DangerBrush"; bdKey = "BorderBrush"; }

            var tpl = new ControlTemplate(typeof(Button));
            var borderFactory = new FrameworkElementFactory(typeof(Border));
            borderFactory.Name = "bd";
            borderFactory.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            borderFactory.SetValue(Border.BorderThicknessProperty, new Thickness(1));
            borderFactory.SetResourceReference(Border.BackgroundProperty, bgKey);
            borderFactory.SetResourceReference(Border.BorderBrushProperty, bdKey);
            borderFactory.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));

            var cpFactory = new FrameworkElementFactory(typeof(ContentPresenter));
            cpFactory.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            cpFactory.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            borderFactory.AppendChild(cpFactory);
            tpl.VisualTree = borderFactory;

            var hoverTrig = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            if (kind == BtnKind.Primary)
                hoverTrig.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("PrimaryHoverBrush"), "bd"));
            else if (kind == BtnKind.Default)
                hoverTrig.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("BgBrush"), "bd"));
            else
                hoverTrig.Setters.Add(new Setter(UIElement.OpacityProperty, 0.86));
            tpl.Triggers.Add(hoverTrig);

            var disTrig = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
            disTrig.Setters.Add(new Setter(UIElement.OpacityProperty, 0.45));
            tpl.Triggers.Add(disTrig);

            style.Setters.Add(new Setter(Control.TemplateProperty, tpl));
            if (fgKey == null)
                style.Setters.Add(new Setter(Control.ForegroundProperty, Brushes.White));
            else
                style.Setters.Add(new Setter(Control.ForegroundProperty, new DynamicResourceExtension(fgKey)));

            _btnStyleCache[kind] = style;
            return style;
        }

        public static Button MakeBtn(string text, BtnKind kind = BtnKind.Default, bool small = false, RoutedEventHandler onClick = null, string glyph = null)
        {
            object content = string.IsNullOrEmpty(glyph)
                ? (object)text
                : MakeIconText(glyph, text, small ? 12.0 : 13.0);

            var btn = new Button
            {
                Content = content,
                Style = MakeButtonStyle(kind),
                FocusVisualStyle = null,
                Padding = small ? new Thickness(10, 4, 10, 4) : new Thickness(14, 7, 14, 7),
                FontSize = small ? 12.0 : 13.0,
                FontWeight = kind == BtnKind.Primary ? FontWeights.SemiBold : FontWeights.Normal
            };
            if (onClick != null) btn.Click += onClick;
            return btn;
        }

        public static CheckBox MakeCheckBox(string text, bool isChecked = false)
        {
            var chk = new CheckBox
            {
                Content = text,
                IsChecked = isChecked,
                FontFamily = TextFont,
                FontSize = 12.5,
                FocusVisualStyle = null,
                Cursor = System.Windows.Input.Cursors.Hand,
                VerticalContentAlignment = VerticalAlignment.Center
            };
            chk.SetResourceReference(Control.ForegroundProperty, "TextBrush");

            if (_checkBoxTplCache == null)
            {
                var tpl = new ControlTemplate(typeof(CheckBox));
            var sp = new FrameworkElementFactory(typeof(StackPanel));
            sp.SetValue(StackPanel.OrientationProperty, Orientation.Horizontal);
            sp.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);

            var box = new FrameworkElementFactory(typeof(Border));
            box.Name = "box";
            box.SetValue(FrameworkElement.WidthProperty, 17.0);
            box.SetValue(FrameworkElement.HeightProperty, 17.0);
            box.SetValue(Border.CornerRadiusProperty, new CornerRadius(4));
            box.SetValue(Border.BorderThicknessProperty, new Thickness(1.2));
            box.SetValue(FrameworkElement.MarginProperty, new Thickness(0, 0, 8, 0));
            box.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            box.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            box.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");

            var mark = new FrameworkElementFactory(typeof(TextBlock));
            mark.Name = "mark";
            mark.SetValue(TextBlock.TextProperty, "\uE73E");
            mark.SetValue(TextBlock.FontFamilyProperty, IconFont);
            mark.SetValue(TextBlock.FontSizeProperty, 10.5);
            mark.SetValue(TextBlock.FontWeightProperty, FontWeights.Bold);
            mark.SetValue(TextBlock.ForegroundProperty, Brushes.White);
            mark.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            mark.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            mark.SetValue(UIElement.VisibilityProperty, Visibility.Collapsed);
            box.AppendChild(mark);

            var cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);

            sp.AppendChild(box);
            sp.AppendChild(cp);
            tpl.VisualTree = sp;

            var chkTrig = new Trigger { Property = ToggleButton.IsCheckedProperty, Value = true };
            chkTrig.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("PrimaryBrush"), "box"));
            chkTrig.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("PrimaryBrush"), "box"));
            chkTrig.Setters.Add(new Setter(UIElement.VisibilityProperty, Visibility.Visible, "mark"));
            tpl.Triggers.Add(chkTrig);

            var hoverTrig = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            hoverTrig.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("PrimaryBrush"), "box"));
            tpl.Triggers.Add(hoverTrig);

                chk.Template = tpl;
                _checkBoxTplCache = tpl;
            }
            chk.Template = _checkBoxTplCache;
            return chk;
        }

        public static ContextMenu MakeModernContextMenu()
        {
            var cm = new ContextMenu
            {
                HasDropShadow = false,
                SnapsToDevicePixels = true
            };
            var tpl = new ControlTemplate(typeof(ContextMenu));
            var bd = new FrameworkElementFactory(typeof(Border));
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(10));
            bd.SetValue(Border.BorderThicknessProperty, new Thickness(1));
            bd.SetValue(Border.PaddingProperty, new Thickness(5));
            bd.SetValue(Border.MarginProperty, new Thickness(6));
            bd.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            bd.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            bd.SetValue(UIElement.EffectProperty, new DropShadowEffect
            {
                BlurRadius = 14,
                ShadowDepth = 3,
                Opacity = 0.14,
                Color = Colors.Black
            });

            var ip = new FrameworkElementFactory(typeof(ItemsPresenter));
            bd.AppendChild(ip);
            tpl.VisualTree = bd;
            cm.Template = tpl;
            return cm;
        }

        public static MenuItem MakeMenuItem(string glyph, string text, Action onClick, bool addSeparatorBefore = false, ContextMenu owner = null)
        {
            if (addSeparatorBefore && owner != null)
            {
                var sep = new Separator { Margin = new Thickness(6, 3, 6, 3), Height = 1 };
                sep.SetResourceReference(Control.BackgroundProperty, "BorderBrush");
                owner.Items.Add(sep);
            }

            var mi = new MenuItem
            {
                Header = MakeIconText(glyph, text, 13, "MutedBrush"),
                FontFamily = TextFont,
                FontSize = 12.5,
                Cursor = System.Windows.Input.Cursors.Hand,
                Padding = new Thickness(10, 7, 14, 7)
            };
            mi.SetResourceReference(Control.ForegroundProperty, "TextBrush");

            var tpl = new ControlTemplate(typeof(MenuItem));
            var bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(6));
            bd.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            bd.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));

            var cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.ContentSourceProperty, "Header");
            cp.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            var hov = new Trigger { Property = MenuItem.IsHighlightedProperty, Value = true };
            hov.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("PrimarySoftBrush"), "bd"));
            tpl.Triggers.Add(hov);

            mi.Template = tpl;
            mi.Click += (s, e) => onClick();
            return mi;
        }

        public static Border MakeCard(UIElement child, Thickness? margin = null, Thickness? padding = null)
        {
            var card = new Border
            {
                CornerRadius = new CornerRadius(10),
                BorderThickness = new Thickness(1),
                Padding = padding ?? new Thickness(16),
                Margin = margin ?? new Thickness(0, 0, 0, 14),
                Child = child
            };
            card.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            card.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            return card;
        }

        public static Border MakePill(string text, string bgKey, string fgKey)
        {
            var tb = new TextBlock
            {
                Text = text,
                FontSize = 11.5,
                FontWeight = FontWeights.Medium,
                VerticalAlignment = VerticalAlignment.Center
            };
            tb.SetResourceReference(TextBlock.ForegroundProperty, fgKey);
            var b = new Border
            {
                CornerRadius = new CornerRadius(10),
                Padding = new Thickness(8, 2, 8, 2),
                Margin = new Thickness(0, 0, 6, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Child = tb
            };
            b.SetResourceReference(Border.BackgroundProperty, bgKey);
            return b;
        }

        public static UIElement MakeTitle(string text, double size = 15, string glyph = null)
        {
            if (string.IsNullOrEmpty(glyph))
            {
                var tb = new TextBlock
                {
                    Text = text,
                    FontSize = size,
                    FontWeight = FontWeights.SemiBold,
                    TextWrapping = TextWrapping.Wrap
                };
                tb.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
                return tb;
            }
            var sp = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var ic = MakeIcon(glyph, size, "PrimaryBrush");
            ic.Margin = new Thickness(0, 1, 8, 0);
            sp.Children.Add(ic);
            var t = new TextBlock
            {
                Text = text,
                FontSize = size,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center
            };
            t.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
            sp.Children.Add(t);
            return sp;
        }

        public static TextBlock MakeDesc(string text)
        {
            var tb = new TextBlock
            {
                Text = text,
                FontSize = 12.5,
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 10),
                LineHeight = 19
            };
            tb.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            return tb;
        }

        public static TextBox MakeInput(string placeholder = "", double minWidth = 180)
        {
            var tb = new TextBox
            {
                MinWidth = minWidth,
                Padding = new Thickness(10, 6, 10, 6),
                FontSize = 13,
                VerticalContentAlignment = VerticalAlignment.Center,
                BorderThickness = new Thickness(1),
                FocusVisualStyle = null,
                Tag = placeholder
            };
            tb.SetResourceReference(Control.BackgroundProperty, "CardBrush");
            tb.SetResourceReference(Control.ForegroundProperty, "TextBrush");
            tb.SetResourceReference(Control.BorderBrushProperty, "BorderBrush");

            if (_inputTplCache == null)
            {
                var tpl = new ControlTemplate(typeof(TextBox));
            var border = new FrameworkElementFactory(typeof(Border));
            border.Name = "bd";
            border.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            border.SetValue(Border.BorderThicknessProperty, new TemplateBindingExtension(Control.BorderThicknessProperty));
            border.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
            border.SetValue(Border.BorderBrushProperty, new TemplateBindingExtension(Control.BorderBrushProperty));

            var grid = new FrameworkElementFactory(typeof(Grid));
            var scroll = new FrameworkElementFactory(typeof(ScrollViewer));
            scroll.Name = "PART_ContentHost";
            scroll.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Stretch);
            scroll.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            grid.AppendChild(scroll);

            var ph = new FrameworkElementFactory(typeof(TextBlock));
            ph.Name = "ph";
            ph.SetValue(TextBlock.TextProperty, new TemplateBindingExtension(FrameworkElement.TagProperty));
            ph.SetValue(TextBlock.FontSizeProperty, 13.0);
            ph.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Left);
            ph.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            ph.SetValue(FrameworkElement.MarginProperty, new Thickness(12, 6, 10, 6));
            ph.SetValue(UIElement.IsHitTestVisibleProperty, false);
            ph.SetValue(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis);
            ph.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            ph.SetValue(UIElement.OpacityProperty, 0.72);
            ph.SetValue(UIElement.VisibilityProperty, Visibility.Collapsed);
            grid.AppendChild(ph);

            border.AppendChild(grid);
            tpl.VisualTree = border;

            var emptyTrig = new Trigger { Property = TextBox.TextProperty, Value = "" };
            emptyTrig.Setters.Add(new Setter(UIElement.VisibilityProperty, Visibility.Visible, "ph"));
            tpl.Triggers.Add(emptyTrig);

            var focusTrig = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
            focusTrig.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("PrimaryBrush"), "bd"));
            tpl.Triggers.Add(focusTrig);

                _inputTplCache = tpl;
            }
            tb.Template = _inputTplCache;
            return tb;
        }

        public static ComboBox MakeCombo(double minWidth = 140)
        {
            var cb = new ComboBox
            {
                MinWidth = minWidth,
                Padding = new Thickness(10, 6, 8, 6),
                FontSize = 13,
                Cursor = System.Windows.Input.Cursors.Hand,
                FocusVisualStyle = null,
                VerticalContentAlignment = VerticalAlignment.Center
            };
            cb.SetResourceReference(Control.BackgroundProperty, "CardBrush");
            cb.SetResourceReference(Control.ForegroundProperty, "TextBrush");
            cb.SetResourceReference(Control.BorderBrushProperty, "BorderBrush");

            if (_comboTplCache == null)
            {
                var tpl = new ControlTemplate(typeof(ComboBox));
            var grid = new FrameworkElementFactory(typeof(Grid));

            var toggle = new FrameworkElementFactory(typeof(ToggleButton));
            toggle.Name = "ToggleButton";
            toggle.SetValue(FrameworkElement.FocusableProperty, false);
            toggle.SetValue(ToggleButton.ClickModeProperty, ClickMode.Press);
            toggle.SetValue(ToggleButton.IsCheckedProperty, new System.Windows.Data.Binding("IsDropDownOpen")
            {
                Mode = System.Windows.Data.BindingMode.TwoWay,
                RelativeSource = new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.TemplatedParent)
            });

            var tTpl = new ControlTemplate(typeof(ToggleButton));
            var tBd = new FrameworkElementFactory(typeof(Border));
            tBd.Name = "cbd";
            tBd.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            tBd.SetValue(Border.BorderThicknessProperty, new Thickness(1));
            tBd.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            tBd.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            var tGrid = new FrameworkElementFactory(typeof(Grid));
            var c1 = new FrameworkElementFactory(typeof(ColumnDefinition));
            c1.SetValue(ColumnDefinition.WidthProperty, new GridLength(1, GridUnitType.Star));
            var c2 = new FrameworkElementFactory(typeof(ColumnDefinition));
            c2.SetValue(ColumnDefinition.WidthProperty, new GridLength(24));
            tGrid.AppendChild(c1);
            tGrid.AppendChild(c2);

            var arrow = new FrameworkElementFactory(typeof(TextBlock));
            arrow.SetValue(TextBlock.TextProperty, "\uE70D");
            arrow.SetValue(TextBlock.FontFamilyProperty, IconFont);
            arrow.SetValue(TextBlock.FontSizeProperty, 10.0);
            arrow.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            arrow.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            arrow.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            arrow.SetValue(Grid.ColumnProperty, 1);
            tGrid.AppendChild(arrow);
            tBd.AppendChild(tGrid);
            tTpl.VisualTree = tBd;

            var tHover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            tHover.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("BgBrush"), "cbd"));
            tTpl.Triggers.Add(tHover);
            toggle.SetValue(Control.TemplateProperty, tTpl);
            grid.AppendChild(toggle);

            var cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.Name = "ContentSite";
            cp.SetValue(UIElement.IsHitTestVisibleProperty, false);
            cp.SetValue(ContentPresenter.ContentProperty, new TemplateBindingExtension(ComboBox.SelectionBoxItemProperty));
            cp.SetValue(ContentPresenter.ContentTemplateProperty, new TemplateBindingExtension(ComboBox.SelectionBoxItemTemplateProperty));
            cp.SetValue(FrameworkElement.MarginProperty, new Thickness(10, 6, 26, 6));
            cp.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
            cp.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Left);
            grid.AppendChild(cp);

            var popup = new FrameworkElementFactory(typeof(Popup));
            popup.Name = "Popup";
            popup.SetValue(Popup.PlacementProperty, PlacementMode.Bottom);
            popup.SetValue(Popup.IsOpenProperty, new TemplateBindingExtension(ComboBox.IsDropDownOpenProperty));
            popup.SetValue(Popup.AllowsTransparencyProperty, true);
            popup.SetValue(FrameworkElement.FocusableProperty, false);
            popup.SetValue(Popup.PopupAnimationProperty, PopupAnimation.Slide);

            var pBorder = new FrameworkElementFactory(typeof(Border));
            pBorder.SetValue(Border.CornerRadiusProperty, new CornerRadius(8));
            pBorder.SetValue(Border.BorderThicknessProperty, new Thickness(1));
            pBorder.SetValue(Border.PaddingProperty, new Thickness(4));
            pBorder.SetValue(Border.MarginProperty, new Thickness(0, 4, 0, 0));
            pBorder.SetResourceReference(Border.BackgroundProperty, "CardBrush");
            pBorder.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            pBorder.SetValue(FrameworkElement.MinWidthProperty, new TemplateBindingExtension(FrameworkElement.ActualWidthProperty));
            var pScroll = new FrameworkElementFactory(typeof(ScrollViewer));
            pScroll.SetValue(FrameworkElement.MaxHeightProperty, 240.0);
            var itemsHost = new FrameworkElementFactory(typeof(ItemsPresenter));
            pScroll.AppendChild(itemsHost);
            pBorder.AppendChild(pScroll);
            popup.AppendChild(pBorder);
            grid.AppendChild(popup);

            tpl.VisualTree = grid;
                _comboTplCache = tpl;
            }
            cb.Template = _comboTplCache;
            return cb;
        }
    }
}
