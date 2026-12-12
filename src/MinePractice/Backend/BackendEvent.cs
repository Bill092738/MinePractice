using Newtonsoft.Json.Linq;

namespace MinePractice.Backend
{
    /// <summary>
    /// An event the backend sent about a request, such as "progress" or "log".
    /// See docs/PROTOCOL.md.
    /// </summary>
    public sealed class BackendEvent
    {
        public BackendEvent(string name, JObject data)
        {
            Name = name;
            Data = data;
        }

        public string Name { get; }

        public JObject Data { get; }
    }
}
