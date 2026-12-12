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
    }
}
