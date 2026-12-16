using System;
using System.Windows;

namespace ScoopHelper
{
    public static class Program
    {
        [STAThread]
        public static void Main()
        {
            var app = new Application();
            ThemeManager.ApplyTheme(ThemeManager.LoadSavedThemeName());
            UiHelpers.ApplyGlobalScrollBarStyle();
            var win = new MainWindow();
            app.Run(win);
        }
    }
}
