using System;
using System.IO;

namespace MinePractice.Backend
{
    /// <summary>
    /// How to start the backend: a program and its arguments.
    /// </summary>
    public sealed class BackendCommand
    {
        public BackendCommand(string fileName, string arguments, string description)
        {
            FileName = fileName;
            Arguments = arguments;
            Description = description;
        }

        public string FileName { get; }

        public string Arguments { get; }

        /// <summary>Where the backend was found, for error messages.</summary>
        public string Description { get; }
    }

    /// <summary>
    /// Finds the backend, in this order:
    /// <list type="number">
    /// <item>MINEPRACTICE_BACKEND: a packaged executable, or a script (a file starting
    /// with "#!", such as backend/bin/mp) to run with Ruby.</item>
    /// <item>A packaged executable next to the app: backend/mp.exe or backend/mp.</item>
    /// <item>A packaged Ruby next to the app: backend/ruby/bin/ruby(.exe) running
    /// backend/bin/mp. This is how the AppImage and the MSI ship the backend.</item>
    /// <item>The source tree, for development: the first backend/bin/mp found walking up
    /// from the app's folder, run with Ruby.</item>
    /// </list>
    /// Ruby is MINEPRACTICE_RUBY if set, otherwise "ruby" from PATH.
    /// </summary>
    public static class BackendLocator
    {
        private const string ServeArgument = "serve";

        public static BackendCommand Locate(string appDirectory)
        {
            var ruby = Environment.GetEnvironmentVariable("MINEPRACTICE_RUBY");
            if (string.IsNullOrEmpty(ruby))
            {
                ruby = "ruby";
            }

            var overridePath = Environment.GetEnvironmentVariable("MINEPRACTICE_BACKEND");
            if (!string.IsNullOrEmpty(overridePath))
            {
                return IsScript(overridePath!)
                    ? RubyScript(ruby!, overridePath!, "MINEPRACTICE_BACKEND")
                    : new BackendCommand(overridePath!, ServeArgument, $"{overridePath} (MINEPRACTICE_BACKEND)");
            }

            foreach (var name in new[] { "mp.exe", "mp" })
            {
                var packaged = Path.Combine(appDirectory, "backend", name);
                if (File.Exists(packaged))
                {
                    return new BackendCommand(packaged, ServeArgument, packaged);
                }
            }

            var bundledScript = Path.Combine(appDirectory, "backend", "bin", "mp");
            foreach (var name in new[] { "ruby.exe", "ruby" })
            {
                var bundledRuby = Path.Combine(appDirectory, "backend", "ruby", "bin", name);
                if (File.Exists(bundledRuby) && File.Exists(bundledScript))
                {
                    return RubyScript(bundledRuby, bundledScript, "bundled Ruby");
                }
            }

            for (var dir = new DirectoryInfo(appDirectory); dir != null; dir = dir.Parent)
            {
                var script = Path.Combine(dir.FullName, "backend", "bin", "mp");
                if (File.Exists(script))
                {
                    return RubyScript(ruby!, script, "source tree");
                }
            }

            throw new BackendException(
                BackendException.NotRunning,
                $"Could not find the backend: no backend/mp next to {appDirectory}, no backend/bin/mp above it, and MINEPRACTICE_BACKEND is not set.");
        }

        private static bool IsScript(string path)
        {
            var start = new byte[2];
            using (var file = File.OpenRead(path))
            {
                return file.Read(start, 0, 2) == 2 && start[0] == '#' && start[1] == '!';
            }
        }

        private static BackendCommand RubyScript(string ruby, string script, string source) =>
            new BackendCommand(ruby, $"{Quote(script)} {ServeArgument}", $"{ruby} {script} ({source})");

        private static string Quote(string argument) =>
            argument.IndexOfAny(new[] { ' ', '\t', '"' }) < 0
                ? argument
                : "\"" + argument.Replace("\"", "\\\"") + "\"";
    }
}
