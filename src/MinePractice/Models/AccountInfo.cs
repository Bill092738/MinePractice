using Newtonsoft.Json.Linq;

namespace MinePractice.Models
{
    /// <summary>
    /// A Microsoft or skin-server account as listed by the backend's "accounts.list": one
    /// player on one server (Microsoft, LittleSkin or another Yggdrasil server).
    /// </summary>
    public sealed class AccountInfo
    {
        private AccountInfo(JToken data)
        {
            Id = (string)data["id"]!;
            Name = (string?)data["name"] ?? string.Empty;
            ServerName = (string?)data["server_name"] ?? string.Empty;
            Server = (string?)data["server"] ?? string.Empty;
            Method = (string?)data["method"] ?? "password";
            Username = (string?)data["username"];
            IsSelected = (bool?)data["selected"] ?? false;
            Avatar = (string?)data["avatar"];
        }

        public string Id { get; }

        /// <summary>The player's name in the game.</summary>
        public string Name { get; }

        public string ServerName { get; }

        /// <summary>The server's API address.</summary>
        public string Server { get; }

        /// <summary>"password", "browser" or "microsoft": how the player signed in.</summary>
        public string Method { get; }

        /// <summary>What the player signed in with (an email or a name); null for the browser.</summary>
        public string? Username { get; }

        /// <summary>Whether Play uses this account.</summary>
        public bool IsSelected { get; }

        /// <summary>The picture of the face made last time, or null.</summary>
        public string? Avatar { get; }

        public static AccountInfo FromJson(JToken data) => new AccountInfo(data);
    }
}
