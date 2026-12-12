using System;

namespace MinePractice.Backend
{
    /// <summary>
    /// An error reported by the backend, or a failure to talk to it.
    /// </summary>
    public sealed class BackendException : Exception
    {
        /// <summary>The backend is not running (it exited, or never started).</summary>
        public const string NotRunning = "backend_not_running";

        public BackendException(string code, string message, Exception? inner = null)
            : base(message, inner)
        {
            Code = code;
        }

        /// <summary>
        /// A stable error code such as "http_error"; see docs/PROTOCOL.md.
        /// </summary>
        public string Code { get; }
    }
}
