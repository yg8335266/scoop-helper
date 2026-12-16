using System;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Media;

namespace ScoopHelper
{
    public class ThemePalette
    {
        public string Name { get; set; }
        public string Bg { get; set; }
        public string Sidebar { get; set; }
        public string Card { get; set; }
        public string Border { get; set; }
        public string Text { get; set; }
        public string Muted { get; set; }
        public string Primary { get; set; }
        public string PrimaryHover { get; set; }
        public string PrimarySoft { get; set; }
        public string Success { get; set; }
        public string SuccessSoft { get; set; }
        public string Warning { get; set; }
        public string WarningSoft { get; set; }
        public string Danger { get; set; }
        public string DangerSoft { get; set; }
    }

    public static class ThemeManager
    {
        public static readonly List<ThemePalette> Palettes = new List<ThemePalette>
        {
            new ThemePalette {
                Name = "国风 · 青瓷竹韵",
                Bg = "#F4F6F4", Sidebar = "#EBF0EC", Card = "#FFFFFF", Border = "#DCE3DD",
                Text = "#1F2A24", Muted = "#5D6B63",
                Primary = "#2E6F64", PrimaryHover = "#255B52", PrimarySoft = "#E4F0ED",
                Success = "#3A7D5C", SuccessSoft = "#E8F4EE",
                Warning = "#B87A1E", WarningSoft = "#FDF5E6",
                Danger = "#C24D45", DangerSoft = "#FCECEB"
            },
            new ThemePalette {
                Name = "莫奈 · 睡莲鸢尾",
                Bg = "#F6F5F8", Sidebar = "#EEEBF3", Card = "#FFFFFF", Border = "#E1DCE9",
                Text = "#252130", Muted = "#686278",
                Primary = "#6B5B95", PrimaryHover = "#57497C", PrimarySoft = "#ECE9F5",
                Success = "#5B8A72", SuccessSoft = "#EAF3EE",
                Warning = "#B86B7E", WarningSoft = "#FAEEF1",
                Danger = "#B84A5A", DangerSoft = "#FCECEF"
            },
            new ThemePalette {
                Name = "北欧 · 深海松石",
                Bg = "#F3F7F7", Sidebar = "#E8F0F1", Card = "#FFFFFF", Border = "#D8E4E6",
                Text = "#1B292C", Muted = "#5B6D71",
                Primary = "#1F7A8C", PrimaryHover = "#186271", PrimarySoft = "#E3F2F5",
                Success = "#3D8B68", SuccessSoft = "#E8F5EE",
                Warning = "#C86446", WarningSoft = "#FCEEE9",
                Danger = "#C04848", DangerSoft = "#FCECEC"
            },
            new ThemePalette {
                Name = "国风 · 朱砂檀香",
                Bg = "#F8F5F0", Sidebar = "#F1EBE1", Card = "#FFFFFF", Border = "#E5DDD0",
                Text = "#2C221E", Muted = "#72645B",
                Primary = "#B54434", PrimaryHover = "#973628", PrimarySoft = "#F8EAE7",
                Success = "#4A6B5D", SuccessSoft = "#EAF1EE",
                Warning = "#B87A20", WarningSoft = "#FCF4E6",
                Danger = "#B54434", DangerSoft = "#FBECE9"
            },
            new ThemePalette {
                Name = "国风 · 胭脂海棠",
                Bg = "#F9F4F3", Sidebar = "#F2E9E7", Card = "#FFFFFF", Border = "#E7DAD8",
                Text = "#2C2122", Muted = "#756365",
                Primary = "#A85358", PrimaryHover = "#8C4247", PrimarySoft = "#F6E9EA",
                Success = "#527360", SuccessSoft = "#ECF2EE",
                Warning = "#B67B2A", WarningSoft = "#FCF3E6",
                Danger = "#B34242", DangerSoft = "#FBEAEA"
            }
        };

        private static string ConfigPath
        {
            get { return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "theme.txt"); }
        }

        public static string LoadSavedThemeName()
        {
            try
            {
                if (File.Exists(ConfigPath))
                {
                    var name = File.ReadAllText(ConfigPath).Trim();
                    if (Palettes.Exists(p => p.Name == name)) return name;
                }
            }
            catch { }
            return Palettes[0].Name;
        }

        public static void ApplyTheme(string themeName)
        {
            var p = Palettes.Find(x => x.Name == themeName) ?? Palettes[0];
            // Fix DangerSoft typo for Monet if any
            if (p.DangerSoft == "#FBECAF") p.DangerSoft = "#FCECEF";

            var res = Application.Current.Resources;
            SetBrush(res, "BgBrush", p.Bg);
            SetBrush(res, "SidebarBrush", p.Sidebar);
            SetBrush(res, "CardBrush", p.Card);
            SetBrush(res, "BorderBrush", p.Border);
            SetBrush(res, "TextBrush", p.Text);
            SetBrush(res, "MutedBrush", p.Muted);
            SetBrush(res, "PrimaryBrush", p.Primary);
            SetBrush(res, "PrimaryHoverBrush", p.PrimaryHover);
            SetBrush(res, "PrimarySoftBrush", p.PrimarySoft);
            SetBrush(res, "SuccessBrush", p.Success);
            SetBrush(res, "SuccessSoftBrush", p.SuccessSoft);
            SetBrush(res, "WarningBrush", p.Warning);
            SetBrush(res, "WarningSoftBrush", p.WarningSoft);
            SetBrush(res, "DangerBrush", p.Danger);
            SetBrush(res, "DangerSoftBrush", p.DangerSoft);

            try { File.WriteAllText(ConfigPath, p.Name); } catch { }
        }

        private static void SetBrush(ResourceDictionary res, string key, string hex)
        {
            var color = (Color)ColorConverter.ConvertFromString(hex);
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            res[key] = brush;
        }
    }
}
