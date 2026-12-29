using System;
using Newtonsoft.Json.Linq;

namespace MinePractice
{
    /// <summary>
    /// What a "progress" event from the backend means for the player: a
    /// message, and for downloads and copies how far along it is. Shared by
    /// the main window and the dialogs that install or copy.
    /// </summary>
    internal static class ProgressMessages
    {
        private const double MB = 1024 * 1024;

        /// <summary>
        /// The message for <paramref name="data"/>, or null for a stage the UI
        /// doesn't know (new stages are allowed). <paramref name="fraction"/>
        /// is 0 to 1 for downloads and copies, otherwise null.
        /// </summary>
        public static Func<Strings, string>? Describe(JObject data, out double? fraction)
        {
            fraction = null;
            var stage = (string?)data["stage"];
            if (stage == "downloading" || stage == "copying")
            {
                var bytesTotal = (double?)data["bytes_total"] ?? 0;
                var bytesDone = (double?)data["bytes_done"] ?? 0;
                var filesDone = data["files_done"]?.ToString() ?? "0";
                var filesTotal = data["files_total"]?.ToString() ?? "0";
                fraction = bytesTotal > 0 ? Math.Min(1, bytesDone / bytesTotal) : 1;
                if (stage == "copying")
                {
                    return s => s.CopyingWorldsProgress(filesDone, filesTotal, bytesDone / MB, bytesTotal / MB);
                }

                return bytesTotal > 0
                    ? (Func<Strings, string>)(s => s.Downloading(filesDone, filesTotal, bytesDone / MB, bytesTotal / MB))
                    : s => s.CheckingFiles;
            }

            return stage switch
            {
                "version" => s => s.CheckingVersion,
                "loader" => s => s.CheckingLoader,
                "shader" => s => s.CheckingShader,
                "overrides" => s => s.UnpackingModpack,
                "java" => s => s.CheckingJava,
                "assets" => s => s.CheckingAssets,
                "natives" => s => s.PreparingNatives,
                "account" => s => s.CheckingAccount,
                "authlib_injector" => s => s.GettingAuthlibInjector,
                "starting" => s => s.StartingMinecraft,
                _ => null,
            };
        }
    }
}
