using Newtonsoft.Json.Linq;

namespace MinePractice.Models
{
    /// <summary>
    /// An instance as listed by the backend's "instances.list": a name, a
    /// Minecraft version, the game folder it plays in and, once prepared for
    /// mods, its mod loader.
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
            PlayedWithMods = (bool?)data["played_with_mods"] ?? false;
            var loader = data["loader"];
            if (loader != null && loader.Type == JTokenType.Object)
            {
                Loader = new LoaderInfo(
                    (string?)loader["type"] ?? string.Empty,
                    (string?)loader["version"] ?? string.Empty,
                    (string?)loader["name"] ?? string.Empty);
            }
            var shader = data["shader"];
            if (shader != null && shader.Type == JTokenType.Object)
            {
                Shader = new ShaderInfo(
                    (string?)shader["type"] ?? string.Empty,
                    (string?)shader["version"] ?? string.Empty,
                    (string?)shader["name"] ?? string.Empty);
            }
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

        /// <summary>Its mod loader, or null if it isn't prepared for mods.</summary>
        public LoaderInfo? Loader { get; }

        /// <summary>Its shader loader, or null if it isn't prepared for shaders.</summary>
        public ShaderInfo? Shader { get; }

        /// <summary>Whether it has ever played with a mod loader (its worlds may need mods).</summary>
        public bool PlayedWithMods { get; }

        public static InstanceInfo FromJson(JToken data) => new InstanceInfo(data);
    }

    /// <summary>An instance's mod loader: "fabric" or "quilt", its version, and a name to show.</summary>
    public sealed class LoaderInfo
    {
        public LoaderInfo(string type, string version, string name)
        {
            Type = type;
            Version = version;
            Name = name;
        }

        public string Type { get; }

        public string Version { get; }

        /// <summary>For example "Fabric 0.20.1".</summary>
        public string Name { get; }
    }

    /// <summary>An instance's shader loader: "iris" or "optifine", its version, and a name to show.</summary>
    public sealed class ShaderInfo
    {
        public ShaderInfo(string type, string version, string name)
        {
            Type = type;
            Version = version;
            Name = name;
        }

        public string Type { get; }

        public string Version { get; }

        /// <summary>For example "Iris 1.8.8+1.21.4-fabric".</summary>
        public string Name { get; }
    }
}
