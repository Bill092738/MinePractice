using Newtonsoft.Json.Linq;

namespace MinePractice.Models
{
    /// <summary>
    /// An instance as listed by the backend's "instances.list": a name, a
    /// Minecraft version and the game folder it plays in.
    /// </summary>
    public sealed class InstanceInfo
    {
        private InstanceInfo(JToken data)
        {
            Id = (string)data["id"]!;
            Name = (string)data["name"]!;
            Version = (string)data["version"]!;
            Folder = (string?)data["folder"] ?? "shared";
            CustomFolder = (string?)data["custom_folder"];
            JavaPath = (string?)data["java_path"];
            GameDir = (string?)data["game_dir"] ?? string.Empty;
            IsInstalled = (bool?)data["installed"] ?? false;
            HasOwnFolder = (bool?)data["has_own_folder"] ?? false;
        }

        public string Id { get; }

        public string Name { get; }

        public string Version { get; }

        /// <summary>"shared" (the default), "own" or "custom".</summary>
        public string Folder { get; }

        public string? CustomFolder { get; }

        /// <summary>A Java chosen by the player, or null for the one Mojang picks.</summary>
        public string? JavaPath { get; }

        /// <summary>The folder the game plays in.</summary>
        public string GameDir { get; }

        /// <summary>Whether the version has been downloaded.</summary>
        public bool IsInstalled { get; }

        /// <summary>Whether a folder of its own exists (which deleting the instance removes).</summary>
        public bool HasOwnFolder { get; }

        public static InstanceInfo FromJson(JToken data) => new InstanceInfo(data);
    }
}
