using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace MinePractice.Backend
{
    /// <summary>
    /// Runs the backend as a child process and talks to it with the JSON-lines
    /// protocol in docs/PROTOCOL.md. Thread-safe; knows nothing about the UI.
    /// </summary>
    public sealed class BackendClient : IDisposable
    {
        private readonly Process _process;
        private readonly StreamWriter _stdin;
        private readonly object _writeLock = new object();
        private readonly ConcurrentDictionary<long, Pending> _pending = new ConcurrentDictionary<long, Pending>();
        private readonly TaskCompletionSource<JObject> _ready =
            new TaskCompletionSource<JObject>(TaskCreationOptions.RunContinuationsAsynchronously);
        private long _nextId;
        private volatile bool _exited;

        private BackendClient(Process process)
        {
            _process = process;
            _stdin = new StreamWriter(process.StandardInput.BaseStream, new UTF8Encoding(false))
            {
                AutoFlush = true,
                NewLine = "\n",
            };
            StartReader("backend-stdout", process.StandardOutput, HandleLine, OnExited);
            StartReader("backend-stderr", process.StandardError, line => Log?.Invoke(line), () => { });
        }

        /// <summary>
        /// Raised for each line the backend writes to stderr. Called on a background thread.
        /// </summary>
        public event Action<string>? Log;

        /// <summary>
        /// Completes with the "ready" event's data once the backend is up.
        /// </summary>
        public Task<JObject> Ready => _ready.Task;

        public static BackendClient Start(BackendCommand command)
        {
            var info = new ProcessStartInfo(command.FileName, command.Arguments)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8,
            };

            try
            {
                return new BackendClient(Process.Start(info)!);
            }
            catch (Exception e)
            {
                throw new BackendException(
                    BackendException.NotRunning, $"Could not start the backend ({command.Description}): {e.Message}", e);
            }
        }

        /// <summary>
        /// Sends a request and completes with its result, or fails with a
        /// <see cref="BackendException"/>. The request's events (progress, log
        /// lines, ...) go to <paramref name="events"/>.
        /// </summary>
        public Task<JToken> RequestAsync(string method, object? parameters = null, IProgress<BackendEvent>? events = null)
        {
            var id = Interlocked.Increment(ref _nextId);
            var pending = new Pending(events);
            _pending[id] = pending;

            var request = new JObject
            {
                ["id"] = id,
                ["method"] = method,
                ["params"] = parameters == null ? new JObject() : JObject.FromObject(parameters),
            };

            try
            {
                if (_exited)
                {
                    throw new IOException("the backend has exited");
                }

                lock (_writeLock)
                {
                    _stdin.WriteLine(request.ToString(Formatting.None));
                }
            }
            catch (IOException e)
            {
                _pending.TryRemove(id, out _);
                pending.Result.TrySetException(
                    new BackendException(BackendException.NotRunning, "The backend is not running.", e));
            }

            return pending.Result.Task;
        }

        /// <summary>
        /// Closes the backend's stdin, which asks it to exit, and kills it if it doesn't.
        /// </summary>
        public void Dispose()
        {
            try
            {
                _stdin.Dispose();
                if (!_process.WaitForExit(3000))
                {
                    _process.Kill();
                }
            }
            catch (Exception)
            {
                // Already gone.
            }

            _process.Dispose();
        }

        private static void StartReader(string name, StreamReader reader, Action<string> onLine, Action onEnd)
        {
            var thread = new Thread(() =>
            {
                string? line;
                while ((line = reader.ReadLine()) != null)
                {
                    onLine(line);
                }

                onEnd();
            })
            {
                IsBackground = true,
                Name = name,
            };
            thread.Start();
        }

        private void HandleLine(string line)
        {
            JObject message;
            try
            {
                message = JObject.Parse(line);
            }
            catch (JsonException)
            {
                Log?.Invoke("not a protocol message: " + line);
                return;
            }

            var id = message["id"];
            var eventName = (string?)message["event"];

            if (id == null || id.Type == JTokenType.Null)
            {
                if (eventName == "ready")
                {
                    _ready.TrySetResult((JObject?)message["data"] ?? new JObject());
                }
                else if (message["error"] is JObject error)
                {
                    Log?.Invoke($"backend error without a request: {error["code"]}: {error["message"]}");
                }

                return;
            }

            var key = (long)id;
            if (eventName != null)
            {
                if (_pending.TryGetValue(key, out var listener))
                {
                    listener.Events?.Report(new BackendEvent(eventName, (JObject?)message["data"] ?? new JObject()));
                }

                return;
            }

            if (!_pending.TryRemove(key, out var pending))
            {
                return;
            }

            if (message["error"] is JObject failure)
            {
                pending.Result.TrySetException(new BackendException(
                    (string?)failure["code"] ?? "internal_error", (string?)failure["message"] ?? "unknown error"));
            }
            else
            {
                pending.Result.TrySetResult(message["result"] ?? JValue.CreateNull());
            }
        }

        private void OnExited()
        {
            if (_exited)
            {
                return;
            }

            _exited = true;
            var error = new BackendException(BackendException.NotRunning, "The backend exited.");
            _ready.TrySetException(error);
            foreach (var id in _pending.Keys)
            {
                if (_pending.TryRemove(id, out var pending))
                {
                    pending.Result.TrySetException(error);
                }
            }
        }

        private sealed class Pending
        {
            public Pending(IProgress<BackendEvent>? events)
            {
                Events = events;
            }

            public TaskCompletionSource<JToken> Result { get; } =
                new TaskCompletionSource<JToken>(TaskCreationOptions.RunContinuationsAsynchronously);

            public IProgress<BackendEvent>? Events { get; }
        }
    }
}
