using System;
using Newtonsoft.Json.Linq;

namespace MinePractice.Models
{
    /// <summary>
    /// A Minecraft version as listed by the backend's "versions.list".
    /// </summary>
    public sealed class VersionInfo
    {
        public VersionInfo(string id, string type, DateTime releaseTime, bool isLatest)
        {
            Id = id;
            Type = type;
            ReleaseTime = releaseTime;
            IsLatest = isLatest;
        }

        public string Id { get; }

        /// <summary>"release", "snapshot", "old_beta" or "old_alpha".</summary>
        public string Type { get; }

        public DateTime ReleaseTime { get; }

        /// <summary>Whether this is the latest release or the latest snapshot.</summary>
        public bool IsLatest { get; }

        public static VersionInfo FromJson(JToken version, JToken latest)
        {
            var id = (string)version["id"]!;
            return new VersionInfo(
                id,
                (string)version["type"]!,
                ((DateTime)version["release_time"]!).ToUniversalTime(),
                id == (string?)latest["release"] || id == (string?)latest["snapshot"]);
        }
    }
}
