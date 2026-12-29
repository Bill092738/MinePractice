using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Primitives;
using Perspex.Controls.Templates;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// The mods of an instance: turn them on and off, remove them, and add
    /// more from Modrinth. Changes happen at once; there is nothing to save.
    /// </summary>
    public sealed class ModsDialog : Window
    {
        private const double TextWidth = 848;

        private readonly BackendClient _backend;
        private readonly InstanceInfo _instance;
        private readonly ListBox _mods;
        private readonly TextBlock _status;
        private readonly Button _switch;
        private readonly Button _remove;
        private readonly Button _add;
        private bool _closed;

        private ModsDialog(BackendClient backend, InstanceInfo instance)
        {
            _backend = backend;
            _instance = instance;
            var s = Strings.Current;
            Title = s.Mods;
            FontFamily = s.FontFamily;

            _mods = new ListBox
            {
                Margin = new Thickness(0, 12, 0, 8),
                DataTemplates = new DataTemplates { new DataTemplate<Mod>(Row) },
            };
            _status = Ui.Hint(string.Empty);
            _status.Width = TextWidth;
            _add = Ui.Button(s.AddMods, "accent");
            _add.Click += async (sender, e) =>
            {
                await new AddModsWindow(backend, instance).ShowDialog<object?>();
                await Load(null);
            };
            _switch = Ui.Button(s.TurnOff);
            _switch.Click += async (sender, e) => await Switch();
            _remove = Ui.Button(s.Remove);
            _remove.Click += async (sender, e) => await Remove();
            var folder = Ui.Button(s.OpenModsFolder);
            folder.Click += async (sender, e) => await Try(
                () => _backend.RequestAsync("instances.open_folder", new { id = instance.Id, folder = "mods" }));
            var close = Ui.Button(s.Close);
            close.Click += (sender, e) => Close();
            Closed += (sender, e) => _closed = true;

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
                    Ui.Heading(s.Mods),
                    Ui.At(Ui.Hint(s.ThisInstance(instance.Name)), 1),
                    Ui.At(_mods, 2),
                    Ui.At(_status, 3),
                },
            };
            Ui.Dialog(this, TextWidth + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body,
                Ui.Footer(folder, _add, _switch, _remove, close), fills: true);
            _mods.GetObservable(SelectingItemsControl.SelectedItemProperty).Subscribe(item => ShowSelected(item as Mod));
        }

        public static async Task Run(BackendClient backend, InstanceInfo instance)
        {
            var dialog = new ModsDialog(backend, instance);
            var shown = dialog.ShowDialog<object?>();
            await dialog.Load(null);
            await shown;
        }

        private static Control Row(Mod mod) => new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Gap = 12,
            Children = new Controls
            {
                new TextBlock { Text = Cut(mod.Title, 40), FontSize = 15, Width = 330, Foreground = mod.Enabled ? Perspex.Media.Brushes.Black : Ui.Muted },
                new TextBlock { Text = Cut(mod.Number, 28), Foreground = Ui.Muted, Width = 210 },
                new TextBlock { Text = mod.Enabled ? string.Empty : Strings.Current.IsOff, Foreground = Ui.Red, Width = 60 },
                new TextBlock { Text = Origin(mod), Foreground = Ui.Muted },
            },
        };

        private static string Cut(string text, int length) => text.Length <= length ? text : text.Substring(0, length - 1) + "…";

        private static string Origin(Mod mod) => mod.ManagedByShader ? Strings.Current.Shaders
            : mod.From == "pack" ? Strings.Current.FromThePack
            : mod.From == "dependency" ? Strings.Current.NeededByOthers
            : string.Empty;

        private void ShowSelected(Mod? mod)
        {
            var s = Strings.Current;
            _switch.IsEnabled = _remove.IsEnabled = mod != null && !mod.ManagedByShader;
            _switch.Content = mod == null || mod.Enabled ? s.TurnOff : s.TurnOn;
        }

        private async Task Load(string? select)
        {
            SetStatus(Strings.Current.ReadingMods, false);
            await Try(async () =>
            {
                var answer = await _backend.RequestAsync("content.list", new { id = _instance.Id });
                if (_closed)
                {
                    return;
                }

                var mods = answer["mods"]!.Select(Mod.FromJson).ToList();
                _mods.Items = mods;
                _mods.SelectedItem = mods.FirstOrDefault(m => m.File == select) ?? mods.FirstOrDefault();
                ShowSelected(_mods.SelectedItem as Mod);
                SetStatus(mods.Count == 0 ? Strings.Current.NoModsYet
                    : (bool?)answer["offline"] == true ? Strings.Current.ModsOffline
                    : Strings.Current.ModCount(mods.Count), false);
            });
        }

        private async Task Switch()
        {
            if (_mods.SelectedItem is Mod mod
                && (!mod.Enabled || mod.NeededBy.Count == 0
                    || await ConfirmDialog.Ask(mod.Title, Strings.Current.OthersNeedIt(string.Join(", ", mod.NeededBy)), Strings.Current.TurnOff)))
            {
                await Try(async () =>
                {
                    await _backend.RequestAsync("content.set_enabled", new { id = _instance.Id, mod = mod.File, enabled = !mod.Enabled });
                    await Load(mod.File);
                });
            }
        }

        private async Task Remove()
        {
            var s = Strings.Current;
            if (_mods.SelectedItem is Mod mod
                && await ConfirmDialog.Ask(s.RemoveModTitle(mod.Title),
                    mod.NeededBy.Count == 0 ? s.RemoveModMessage : s.OthersNeedIt(string.Join(", ", mod.NeededBy)), s.Remove, "danger"))
            {
                await Try(async () =>
                {
                    await _backend.RequestAsync("content.remove", new { id = _instance.Id, mod = mod.File });
                    await Load(null);
                });
            }
        }

        private async Task Try(Func<Task> action)
        {
            try
            {
                await action();
            }
            catch (BackendException e)
            {
                if (!_closed)
                {
                    SetStatus(Strings.Current.Describe(e), true);
                }
            }
        }

        private void SetStatus(string text, bool error)
        {
            _status.Foreground = error ? Ui.Red : Ui.Muted;
            _status.Text = text;
        }

        /// <summary>One entry of "content.list".</summary>
        private sealed class Mod
        {
            private Mod(JToken data)
            {
                File = (string)data["filename"]!;
                Title = (string?)data["title"] ?? File;
                Number = (string?)data["number"] ?? string.Empty;
                From = (string?)data["from"];
                Enabled = (bool?)data["enabled"] ?? true;
                ManagedByShader = (bool?)data["managed_by_shader"] ?? false;
                NeededBy = (data["needed_by"] ?? new JArray()).Select(n => (string)n!).ToList();
            }

            public string File { get; }

            public string Title { get; }

            public string Number { get; }

            public string? From { get; }

            public bool Enabled { get; }

            public bool ManagedByShader { get; }

            public IReadOnlyList<string> NeededBy { get; }

            public static Mod FromJson(JToken data) => new Mod(data);
        }

        /// <summary>Searches for mods that fit the instance and installs them, one after another.</summary>
        private sealed class AddModsWindow : Window
        {
            private readonly BackendClient _backend;
            private readonly InstanceInfo _instance;
            private readonly ContentSearch _search;
            private readonly TextBlock _status;
            private readonly Button _install;
            private string? _operation;
            private bool _closed;

            public AddModsWindow(BackendClient backend, InstanceInfo instance)
            {
                _backend = backend;
                _instance = instance;
                var s = Strings.Current;
                Title = s.AddMods;
                FontFamily = s.FontFamily;
                _status = Ui.Hint(string.Empty);
                _status.Width = TextWidth;
                _search = new ContentSearch(backend, "mod", instance.Id, TextWidth, SetStatus);
                _search.View.Margin = new Thickness(0, 12, 0, 0);
                _install = Ui.Button(s.Install, "accent");
                _install.Click += (sender, e) => Install();
                var close = Ui.Button(s.Close);
                close.Click += (sender, e) => Close();
                // Closing the window stops an installation; the mods stay as they were.
                Closed += (sender, e) =>
                {
                    _closed = true;
                    _search.Stop();
                    CancelInstall();
                };

                var hint = Ui.Hint(s.AddModsHint(instance.Version, instance.Loader?.Name ?? string.Empty));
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
                        Ui.Heading(s.AddMods),
                        Ui.At(hint, 1),
                        Ui.At(_search.View, 2),
                        Ui.At(_status, 3),
                    },
                };
                Ui.Dialog(this, TextWidth + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(null, _install, close), fills: true);
                _search.Start();
            }

            private async void Install()
            {
                var s = Strings.Current;
                var project = _search.Selected;
                if (project == null)
                {
                    SetStatus(s.PickModFirst, true);
                    return;
                }

                SetBusy(true);
                SetStatus(s.CheckingMod, false);
                try
                {
                    var plan = await _backend.RequestAsync("content.plan", new { id = _instance.Id, project = project.Id });
                    var additions = plan["additions"]!.ToList();
                    if (additions.Count == 0)
                    {
                        SetStatus(s.ModAlreadyThere(project.Title), false);
                        return;
                    }

                    if (_closed || !await Agreed(project.Title, plan, additions))
                    {
                        SetStatus(string.Empty, false);
                        return;
                    }

                    _operation = Guid.NewGuid().ToString("N");
                    await _backend.RequestAsync(
                        "content.install", new { id = _instance.Id, project = project.Id, operation = _operation }, new Progress<BackendEvent>(ShowProgress));
                    _operation = null;
                    if (!_closed)
                    {
                        _search.Refresh(s.ModsAdded(string.Join(", ", additions.Select(a => (string?)a["title"]))));
                    }
                }
                catch (BackendException e)
                {
                    if (!_closed)
                    {
                        SetStatus(s.Describe(e), true);
                    }
                }
                finally
                {
                    _operation = null;
                    SetBusy(false);
                }
            }

            // Only asks when the mod brings, replaces or misses something.
            private static async Task<bool> Agreed(string title, JToken plan, IReadOnlyList<JToken> additions)
            {
                var s = Strings.Current;
                var others = additions.Where(a => (string?)a["from"] == "dependency").Select(a => (string?)a["title"]).ToList();
                var replaced = plan["replaced"]!.Select(r => $"{(string?)r["title"]} {(string?)r["number"]}").ToList();
                var off = plan["kept"]!.Where(k => (bool?)k["enabled"] == false).Select(k => (string?)k["title"]).ToList();
                var otherVersion = plan["kept"]!.Where(k => (bool?)k["other_version_wanted"] == true).Select(k => (string?)k["title"]).ToList();
                var lines = new List<string>();
                if (others.Count > 0)
                {
                    lines.Add(s.AlsoInstalls(string.Join(", ", others)));
                }

                if (replaced.Count > 0)
                {
                    lines.Add(s.Replaces(string.Join(", ", replaced)));
                }

                if (off.Count > 0)
                {
                    lines.Add(s.NeededButOff(string.Join(", ", off)));
                }

                if (otherVersion.Count > 0)
                {
                    lines.Add(s.WantsOtherVersion(string.Join(", ", otherVersion)));
                }

                return lines.Count == 0 || await ConfirmDialog.Ask(title, string.Join("\n\n", lines), s.Install);
            }

            private void ShowProgress(BackendEvent e)
            {
                if (e.Name == "progress" && _operation != null && !_closed)
                {
                    var message = ProgressMessages.Describe(e.Data, out _);
                    if (message != null)
                    {
                        SetStatus(message(Strings.Current), false);
                    }
                }
            }

            private async void CancelInstall()
            {
                if (_operation == null)
                {
                    return;
                }

                try
                {
                    await _backend.RequestAsync("operations.cancel", new { operation = _operation });
                }
                catch (BackendException e)
                {
                    Console.Error.WriteLine($"Could not cancel: {e.Message}");
                }
            }

            private void SetBusy(bool busy)
            {
                _install.IsEnabled = !busy;
                _search.SetEnabled(!busy);
            }

            private void SetStatus(string text, bool error)
            {
                _status.Foreground = error ? Ui.Red : Ui.Muted;
                _status.Text = text;
            }
        }
    }
}
