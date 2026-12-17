using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// The one popup for every change of an instance's game folder that
    /// copies worlds (preparing for mods, going back to the shared folder).
    /// It takes the backend's plan ("instances.folder_plan") and asks every
    /// question before anything is copied: first the warning about worlds
    /// played with mods, then what to do with each world whose name is taken.
    /// Then it sends the request; for a large copy it shows a progress window
    /// with Cancel, modelled on Windows 8's file copy. Afterwards it says where
    /// replaced worlds went.
    /// </summary>
    /// <remarks>
    /// Each flow only supplies what to send: <c>send</c> gets the answers
    /// ("resolutions"), an operation name for "operations.cancel" and the
    /// request's events.
    /// </remarks>
    public static class FolderCopyDialog
    {
        private const double TextWidth = 460;

        /// <summary>
        /// Asks the questions <paramref name="plan"/> raises, then runs
        /// <paramref name="send"/>. Completes with the request's result, or
        /// null if the player backed out before anything happened. A failed
        /// or cancelled request throws its <see cref="BackendException"/>.
        /// Events other than the copy's progress window go to
        /// <paramref name="progress"/>.
        /// </summary>
        /// <param name="toShared">
        /// Whether the worlds go to the shared folder, which other instances
        /// play in: worlds played with mods get a warning then.
        /// </param>
        public static async Task<JToken?> Run(
            BackendClient backend,
            InstanceInfo instance,
            JToken plan,
            bool toShared,
            Func<JObject, string, IProgress<BackendEvent>, Task<JToken>> send,
            IProgress<BackendEvent>? progress)
        {
            var s = Strings.Current;
            var worlds = (plan["worlds"] ?? new JArray()).ToList();
            var modded = worlds.Where(w => (bool?)w["played_with_mods"] == true).Select(w => (string)w["name"]!).ToList();
            if (toShared && modded.Count > 0)
            {
                var message = s.ModdedWorldWarning + "\n\n" + string.Join("\n", modded);
                if (!await ConfirmDialog.Ask(s.ModdedWorldWarningTitle, message, s.Continue))
                {
                    return null;
                }
            }

            var resolutions = new JObject();
            var conflicts = worlds.Where(w => (bool?)w["conflict"] == true).Select(w => (string)w["name"]!).ToList();
            if (conflicts.Count > 0)
            {
                var answers = await new ConflictWindow(conflicts).ShowDialog<Dictionary<string, string>?>();
                if (answers == null)
                {
                    return null;
                }

                foreach (var answer in answers)
                {
                    resolutions[answer.Key] = answer.Value;
                }
            }

            var operation = Guid.NewGuid().ToString("N");
            // "Large" comes from the plan, so the window opens before the request.
            // (A window opened from a progress callback isn't drawn until it ends.)
            ProgressWindow? window = null;
            Task? windowShown = null;
            if ((bool?)plan["large"] == true)
            {
                window = new ProgressWindow(backend, operation, instance.Name);
                windowShown = window.ShowDialog<object?>();
            }

            var events = new Progress<BackendEvent>(e =>
            {
                if (window != null && e.Name == "progress")
                {
                    window.Show(e.Data);
                }

                progress?.Report(e);
            });

            JToken result;
            try
            {
                result = await send(resolutions, operation, events);
            }
            finally
            {
                if (window != null)
                {
                    window.Finish();
                    await windowShown!;
                }
            }

            var backups = (result["backups"] ?? new JArray()).ToList();
            if (backups.Count > 0)
            {
                await new BackupsWindow(backend, instance, backups).ShowDialog<object?>();
            }

            return result;
        }

        /// <summary>One row per world whose name is taken: keep both, replace or skip.</summary>
        private sealed class ConflictWindow : Window
        {
            private readonly Dictionary<string, RadioButton[]> _choices = new Dictionary<string, RadioButton[]>();

            public ConflictWindow(IReadOnlyList<string> worlds)
            {
                var s = Strings.Current;
                Title = s.WorldsAlreadyThere;
                FontFamily = s.FontFamily;
                SetValue(ClientSizeProperty, new Size(TextWidth + 160, 300));
                SizeToContent = SizeToContent.Height;

                var rows = new StackPanel { Gap = 8, Margin = new Thickness(0, 12, 0, 0) };
                foreach (var world in worlds)
                {
                    var keep = new RadioButton { Content = s.KeepBoth, IsChecked = true };
                    var replace = new RadioButton { Content = s.Replace };
                    var skip = new RadioButton { Content = s.Skip };
                    _choices[world] = new[] { keep, replace, skip };
                    rows.Children.Add(new StackPanel
                    {
                        Children = new Controls
                        {
                            new TextBlock { Text = world, FontSize = 15 },
                            // Radio buttons in one panel are one group.
                            new StackPanel { Orientation = Orientation.Horizontal, Gap = 16, Children = new Controls { keep, replace, skip } },
                        },
                    });
                }

                var forAll = new StackPanel { Orientation = Orientation.Horizontal, Gap = 8, Margin = new Thickness(0, 16, 0, 0) };
                forAll.Children.Add(new TextBlock { Text = s.ApplyToAll, VerticalAlignment = VerticalAlignment.Center });
                for (var i = 0; i < 3; i++)
                {
                    var choice = i;
                    var all = Ui.Button(new[] { s.KeepBoth, s.Replace, s.Skip }[i]);
                    all.Click += (sender, e) =>
                    {
                        foreach (var buttons in _choices.Values)
                        {
                            buttons[choice].IsChecked = true;
                        }
                    };
                    forAll.Children.Add(all);
                }

                var go = Ui.Button(s.Continue, "accent");
                go.Click += (sender, e) => Close(Answers());
                var cancel = Ui.Button(s.Cancel);
                cancel.Click += (sender, e) => Close();

                Content = new StackPanel
                {
                    Margin = new Thickness(24, 20),
                    Children = new Controls
                    {
                        Ui.Heading(s.WorldsAlreadyThere),
                        Wrapped(Ui.Hint(s.WorldsAlreadyThereHint), TextWidth + 112),
                        rows,
                        forAll,
                        new StackPanel
                        {
                            Orientation = Orientation.Horizontal,
                            HorizontalAlignment = HorizontalAlignment.Right,
                            Gap = 8,
                            Margin = new Thickness(0, 16, 0, 0),
                            Children = new Controls { cancel, go },
                        },
                    },
                };
            }

            private Dictionary<string, string> Answers() => _choices.ToDictionary(
                c => c.Key,
                c => c.Value[1].IsChecked ? "replace" : c.Value[2].IsChecked ? "skip" : "keep_both");
        }

        /// <summary>
        /// One progress bar, the percentage, speed, time left and Cancel. Speed
        /// and time left are worked out here from the bytes copied over time:
        /// that is display, not a decision.
        /// </summary>
        private sealed class ProgressWindow : Window
        {
            private const double MB = 1024 * 1024;

            private readonly BackendClient _backend;
            private readonly string _operation;
            private readonly ProgressBar _bar;
            private readonly TextBlock _amount;
            private readonly TextBlock _speed;
            private readonly TextBlock _current;
            private readonly Button _cancel;
            private readonly Stopwatch _clock = Stopwatch.StartNew();
            private double _startBytes = -1;
            private bool _finished;

            public ProgressWindow(BackendClient backend, string operation, string instanceName)
            {
                _backend = backend;
                _operation = operation;
                var s = Strings.Current;
                Title = s.CopyingWorlds;
                FontFamily = s.FontFamily;
                SetValue(ClientSizeProperty, new Size(TextWidth + 48, 200));
                SizeToContent = SizeToContent.Height;

                _bar = new ProgressBar { Minimum = 0, Maximum = 1, Height = 16, Margin = new Thickness(0, 16, 0, 8) };
                // Fixed heights: the window is sized when it opens, before there is any text.
                _amount = new TextBlock { Height = 22 };
                _speed = new TextBlock { Foreground = Ui.Muted, Height = 22 };
                _current = Wrapped(Ui.Hint(string.Empty), TextWidth);
                _current.Height = 36;
                _cancel = Ui.Button(s.Cancel);
                _cancel.Click += (sender, e) => Cancel();
                // Closing the window counts as Cancel; the copy stops and changes nothing.
                Closed += (sender, e) => Cancel();

                Content = new StackPanel
                {
                    Margin = new Thickness(24, 20),
                    Children = new Controls
                    {
                        Ui.Heading(s.CopyingWorlds),
                        Ui.Hint(s.ThisInstance(instanceName)),
                        _bar,
                        _amount,
                        _speed,
                        _current,
                        new StackPanel
                        {
                            Orientation = Orientation.Horizontal,
                            HorizontalAlignment = HorizontalAlignment.Right,
                            Margin = new Thickness(0, 12, 0, 0),
                            Children = new Controls { _cancel },
                        },
                    },
                };
            }

            public void Show(JObject data)
            {
                var s = Strings.Current;
                if ((string?)data["stage"] != "copying")
                {
                    // Before the copy (preparing for mods downloads first): what is going on.
                    var message = ProgressMessages.Describe(data, out var part);
                    if (message != null)
                    {
                        _current.Text = message(s);
                    }

                    _bar.Value = part ?? _bar.Value;
                    return;
                }

                var total = (double?)data["bytes_total"] ?? 0;
                var done = (double?)data["bytes_done"] ?? 0;
                var fraction = total > 0 ? Math.Min(1, done / total) : 1;
                _bar.Value = fraction;
                _amount.Text = s.CopyAmount(done / MB, total / MB, (int)(fraction * 100));
                _current.Text = (string?)data["current"] ?? string.Empty;

                var seconds = _clock.Elapsed.TotalSeconds;
                if (_startBytes < 0)
                {
                    _startBytes = done;
                    _clock.Restart();
                    return;
                }

                var speed = seconds > 0.5 ? (done - _startBytes) / seconds : 0;
                _speed.Text = speed > 0
                    ? s.Speed(speed / MB) + " · " + s.TimeLeft(s.Duration(TimeSpan.FromSeconds((total - done) / speed)))
                    : string.Empty;
            }

            /// <summary>The request is over (done, failed or cancelled): close without cancelling.</summary>
            public void Finish()
            {
                _finished = true;
                Close();
            }

            private async void Cancel()
            {
                if (_finished)
                {
                    return;
                }

                _finished = true;
                _cancel.IsEnabled = false;
                try
                {
                    await _backend.RequestAsync("operations.cancel", new { operation = _operation });
                }
                catch (BackendException e)
                {
                    Console.Error.WriteLine($"Could not cancel: {e.Message}");
                }
            }
        }

        /// <summary>Which worlds were replaced, and where the old ones are now.</summary>
        private sealed class BackupsWindow : Window
        {
            public BackupsWindow(BackendClient backend, InstanceInfo instance, IReadOnlyList<JToken> backups)
            {
                var s = Strings.Current;
                Title = s.WorldsReplaced;
                FontFamily = s.FontFamily;
                SetValue(ClientSizeProperty, new Size(TextWidth + 48, 200));
                SizeToContent = SizeToContent.Height;

                var lines = new StackPanel { Gap = 8, Margin = new Thickness(0, 12, 0, 0) };
                foreach (var backup in backups)
                {
                    lines.Children.Add(Wrapped(
                        new TextBlock { Text = s.BackupSaved((string?)backup["world"] ?? string.Empty, (string?)backup["path"] ?? string.Empty) },
                        TextWidth));
                }

                var error = Wrapped(new TextBlock { Foreground = Ui.Red }, TextWidth);
                var open = Ui.Button(s.OpenBackupFolder);
                open.Click += async (sender, e) =>
                {
                    try
                    {
                        await backend.RequestAsync("instances.open_folder", new { id = instance.Id, folder = "backups" });
                    }
                    catch (BackendException ex)
                    {
                        error.Text = s.Describe(ex);
                    }
                };
                var ok = Ui.Button(s.Ok, "accent");
                ok.Click += (sender, e) => Close();

                Content = new StackPanel
                {
                    Margin = new Thickness(24, 20),
                    Children = new Controls
                    {
                        Ui.Heading(s.WorldsReplaced),
                        lines,
                        error,
                        new StackPanel
                        {
                            Orientation = Orientation.Horizontal,
                            HorizontalAlignment = HorizontalAlignment.Right,
                            Gap = 8,
                            Margin = new Thickness(0, 16, 0, 0),
                            Children = new Controls { open, ok },
                        },
                    },
                };
            }
        }

        // alpha2 only wraps text that is given a finite width.
        private static TextBlock Wrapped(TextBlock text, double width)
        {
            text.TextWrapping = TextWrapping.Wrap;
            text.Width = width;
            return text;
        }
    }
}
