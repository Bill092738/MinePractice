using System;
using Perspex;
using Perspex.Themes.Default;

namespace MinePractice
{
    public sealed class App : Application
    {
        public App()
        {
            RegisterServices();
            InitializeSubsystems((int)Environment.OSVersion.Platform);
            Styles = new DefaultTheme();
            Styles.Add(Ui.Styles());
        }
    }
}
