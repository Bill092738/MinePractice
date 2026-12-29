using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Makes a new instance from a modpack: found on Modrinth, or a .mrpack
    /// file. A second window says what the pack contains, asks for a name and
    /// the optional files, and imports it. Completes with the new instance's
    /// id, or null.
    /// </summary>
    public sealed class ModpackDialog : Window
    {
        private const double TextWidth = 848;

        private readonly BackendClient _backend;
        private readonly ContentSearch _search;
        private readonly TextBlock _status;
        private readonly Button _next;
        private readonly Button _openFile;
        private bool _closed;

        private ModpackDialog(BackendClient backend)
        {
            _backend = backend;
            var s = Strings.Current;
            Title = s.FromModpack;
            FontFamily = s.FontFamily;

            _status = Ui.Hint(string.Empty);
            _status.Width = TextWidth;
            _search = new ContentSearch(backend, "modpack", null, TextWidth, SetStatus);
            _search.View.Margin = new Thickness(0, 12, 0, 0);
            Closed += (sender, e) =>
            {
                _closed = true;
                _search.Stop();
            };

            _openFile = Ui.Button(s.OpenModpackFile);
            _openFile.Click += async (sender, e) =>
            {
                var file = FilePicker.Open(s.OpenModpackFile, s.ModpackFiles, "*.mrpack");
                if (file != null)
                {
                    await Look(new JObject { ["file"] = file });
                }
            };
            _next = Ui.Button(s.Continue, "accent");
            _next.Click += async (sender, e) =>
            {
                if (_search.Selected == null)
                {
                    SetStatus(s.PickModpackFirst, true);
                    return;
                }

                await Look(new JObject { ["project"] = _search.Selected.Id });
            };
            var cancel = Ui.Button(s.Cancel);
            cancel.Click += (sender, e) => Close();

            var hint = Ui.Hint(s.FromModpackHint);
            hint.Width = TextWidth;
            var body = new Grid
            {
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    Ui.Heading(s.FromModpack),
                    Ui.At(hint, 1),
                    Ui.At(_search.View, 2),
                    Ui.At(_status, 3),
                },
            };
            Ui.Dialog(this, TextWidth + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(_openFile, _next, cancel), fills: true);
            _search.Start();
        }

        /// <summary>Completes with the new instance's id, or null.</summary>
        public static Task<string?> Run(BackendClient backend) => new ModpackDialog(backend).ShowDialog<string?>();

        // Reads the pack (downloading it first, if it's on Modrinth), then opens the import window.
        private async Task Look(JObject source)
        {
            SetBusy(true);
            SetStatus(Strings.Current.ReadingModpack, false);
            try
            {
                var pack = await _backend.RequestAsync("modpack.inspect", source);
                if (_closed)
                {
                    return;
                }

                SetStatus(string.Empty, false);
                if (pack["version_id"]?.Type == JTokenType.String)
                {
                    source["version_id"] = pack["version_id"];
                }

                var id = await new ImportWindow(_backend, source, pack).ShowDialog<string?>();
                if (id != null)
                {
                    Close(id);
                }
            }
            catch (BackendException e)
            {
                SetStatus(Strings.Current.Describe(e), true);
            }
            finally
            {
                SetBusy(false);
            }
        }

        private void SetBusy(bool busy)
        {
            _next.IsEnabled = !busy;
            _openFile.IsEnabled = !busy;
            _search.SetEnabled(!busy);
        }

        private void SetStatus(string text, bool error)
        {
            _status.Foreground = error ? Ui.Red : Ui.Muted;
            _status.Text = text;
        }

        /// <summary>What the pack contains, the choices it leaves, and the import itself.</summary>
        private sealed class ImportWindow : Window
        {
            private const double Width1 = 572;
            private const double MB = 1024 * 1024;

            private readonly BackendClient _backend;
            private readonly JObject _source;
            private readonly string _operation = Guid.NewGuid().ToString("N");
            private readonly TextBox _name = new TextBox();
            private readonly string _packName;
            private readonly List<KeyValuePair<string, CheckBox>> _optional = new List<KeyValuePair<string, CheckBox>>();
            private readonly TextBlock _status;
            private readonly ProgressBar _bar;
            private readonly Button _import;
            private readonly Button _cancel;
            private bool _running;
            private bool _cancelled;

            public ImportWindow(BackendClient backend, JObject source, JToken pack)
            {
                _backend = backend;
                _source = source;
                var s = Strings.Current;
                Title = s.ImportModpack;
                FontFamily = s.FontFamily;
                _packName = (string?)pack["name"] ?? string.Empty;
                _name.Text = _packName;

                var details = new StackPanel
                {
                    Children = new Controls
                    {
                        Line(s.ModpackPlays((string?)pack["minecraft"] ?? string.Empty, (string?)pack["loader"]?.SelectToken("name"))),
                        Line(s.ModpackSize((int?)pack["files"] ?? 0, ((double?)pack["bytes"] ?? 0) / MB)),
                        Line(s.ModpackTrust((int?)pack["override_jars"] ?? 0)),
                    },
                };
                var optional = (pack["optional"] ?? new JArray()).ToList();
                if (optional.Count > 0)
                {
                    details.Children.Add(Ui.Label(s.OptionalFiles));
                    foreach (var file in optional)
                    {
                        var path = (string)file["path"]!;
                        var box = new CheckBox { Content = path };
                        _optional.Add(new KeyValuePair<string, CheckBox>(path, box));
                        details.Children.Add(box);
                    }
                }

                _status = Ui.Hint(string.Empty);
                _status.Width = Width1;
                _status.Height = 36; // room for two lines
                _bar = new ProgressBar { Minimum = 0, Maximum = 1, Height = 16, Margin = new Thickness(0, 12, 0, 8) };
                _import = Ui.Button(s.Import, "accent");
                _import.Click += (sender, e) => Import();
                _cancel = Ui.Button(s.Cancel);
                _cancel.Click += (sender, e) => CancelOrClose();
                // Closing the window counts as Cancel.
                Closed += (sender, e) => CancelImport();

                var title = Ui.Heading(_packName + " " + (string?)pack["number"]);
                title.Width = Width1;
                var body = new Grid
                {
                    RowDefinitions = new RowDefinitions
                    {
                        new RowDefinition(GridLength.Auto),
                        new RowDefinition(1, GridUnitType.Star),
                        new RowDefinition(GridLength.Auto),
                        new RowDefinition(GridLength.Auto),
                        new RowDefinition(GridLength.Auto),
                        new RowDefinition(GridLength.Auto),
                    },
                    Children = new Controls
                    {
                        title,
                        Ui.At(new ScrollViewer { Content = details, CanScrollHorizontally = false, Margin = new Thickness(0, 8, 0, 0) }, 1),
                        Ui.At(Ui.Label(s.Name), 2),
                        Ui.At(_name, 3),
                        Ui.At(_bar, 4),
                        Ui.At(_status, 5),
                    },
                };
                Ui.Dialog(this, Width1 + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(null, _import, _cancel), fills: true);
            }

            private static TextBlock Line(string text) =>
                new TextBlock { Text = text, Width = Width1 - 20, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 0) };

            private async void Import()
            {
                var request = new JObject(_source) { ["operation"] = _operation };
                // The pack's own name may be taken or too long; the backend fits it then.
                var name = (_name.Text ?? string.Empty).Trim();
                if (name.Length > 0 && name != _packName)
                {
                    request["name"] = name;
                }

                request["optional"] = new JArray(_optional.Where(o => o.Value.IsChecked).Select(o => o.Key));
                SetRunning(true);
                try
                {
                    var result = await _backend.RequestAsync("modpack.import", request, new Progress<BackendEvent>(ShowProgress));
                    _running = false;
                    Close((string)result["instance"]!["id"]!);
                }
                catch (BackendException e)
                {
                    SetRunning(false);
                    _bar.Value = 0;
                    _status.Foreground = e.Code == "cancelled" ? Ui.Muted : Ui.Red;
                    _status.Text = e.Code == "cancelled" ? Strings.Current.ImportCancelled : Strings.Current.Describe(e);
                }
            }

            private void ShowProgress(BackendEvent e)
            {
                if (e.Name != "progress" || !_running || _cancelled)
                {
                    return;
                }

                var message = ProgressMessages.Describe(e.Data, out var fraction);
                if (message != null)
                {
                    _status.Foreground = Ui.Muted;
                    _status.Text = message(Strings.Current);
                }

                _bar.Value = fraction ?? _bar.Value;
            }

            private void SetRunning(bool running)
            {
                _running = running;
                _cancelled = false;
                _import.IsEnabled = !running;
                _cancel.IsEnabled = true;
                _name.IsEnabled = !running;
                foreach (var file in _optional)
                {
                    file.Value.IsEnabled = !running;
                }
            }

            private void CancelOrClose()
            {
                if (_running)
                {
                    CancelImport();
                }
                else
                {
                    Close();
                }
            }

            private async void CancelImport()
            {
                if (!_running || _cancelled)
                {
                    return;
                }

                _cancelled = true;
                _cancel.IsEnabled = false;
                _status.Text = Strings.Current.Cancelling;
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
    }
}
