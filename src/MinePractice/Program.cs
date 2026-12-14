using System;
using MinePractice.Backend;

namespace MinePractice
{
    internal static class Program
    {
        private static void Main()
        {
            var app = new App();

            BackendClient? backend = null;
            string? startupError = null;
            try
            {
                backend = BackendClient.Start(BackendLocator.Locate(AppDomain.CurrentDomain.BaseDirectory));
                backend.Log += line => Console.Error.WriteLine("[backend] " + line);
                Strings.Current = SavedLanguage(backend);
            }
            catch (BackendException e)
            {
                startupError = e.Message;
            }

            var window = new MainWindow(backend, startupError);
            window.Show();
            app.Run(window);

            backend?.Dispose();
        }

        // Read before the window is built, so it doesn't flash in English first.
        // The backend answers in well under a second; if it doesn't, use English.
        private static Strings SavedLanguage(BackendClient backend)
        {
            try
            {
                var settings = backend.RequestAsync("settings.get");
                return settings.Wait(TimeSpan.FromSeconds(5))
                    ? Strings.ForCode((string?)settings.Result["language"])
                    : Strings.English;
            }
            catch (AggregateException)
            {
                return Strings.English;
            }
        }
    }
}
