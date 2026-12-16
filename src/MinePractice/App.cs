using System;
using System.Linq;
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
            SetWindowIcon();
        }

        // On Windows, Perspex gives windows the icon built into the exe. GTK
        // has to be given the pictures; the desktop picks the size it needs.
        private static void SetWindowIcon()
        {
#if PERSPEX_GTK
            try
            {
                Gtk.Window.DefaultIconList = new[] { 16, 24, 32, 48, 256 }
                    .Select(size => new Gdk.Pixbuf(Ui.LogoFile(size)))
                    .ToArray();
            }
            catch (Exception e)
            {
                // The launcher works without its icon.
                Console.Error.WriteLine($"No window icon: {e.Message}");
            }
#endif
        }
    }
}
