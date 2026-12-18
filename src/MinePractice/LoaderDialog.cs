using System;
using System.Collections.Generic;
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
    /// Prepares an instance for mods: one block per mod loader, like the
    /// entries of More features, with its latest version below its name. A
    /// click installs that loader at that version, so most players are done
    /// in one click. "More versions" lists every version of every loader.
    /// The worlds' copy goes through <see cref="FolderCopyDialog"/>.
    /// Completes with the prepared instance, or null.
    /// </summary>
    public sealed class LoaderDialog : Window
    {
        private const double BlockWidth = 220;
        private const double TextWidth = BlockWidth * 2 + 12;

        private readonly BackendClient _backend;
        private readonly InstanceInfo _instance;
        private readonly IProgress<BackendEvent>? _mainProgress;
        private readonly StackPanel _blocks;
        private readonly TextBlock _status;
        private readonly ProgressBar _progress;
        private readonly Button _moreVersions;
        private readonly Button _cancel;
        // Whether each block's loader can be installed, in the order of the blocks.
        private readonly List<bool> _available = new List<bool>();
        private JToken? _all;
        private bool _busy;

        private LoaderDialog(BackendClient backend, InstanceInfo instance, IProgress<BackendEvent>? progress)
        {
            _backend = backend;
            _instance = instance;
            _mainProgress = progress;
            var s = Strings.Current;
            Title = s.ChooseLoader;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(TextWidth + 48, 300));
            SizeToContent = SizeToContent.Height;

            // Fixed heights: the window is sized to its content once, when it opens,
            // and the blocks and messages only arrive later.
            _blocks = new StackPanel { Orientation = Orientation.Horizontal, Gap = 12, Height = 96, Margin = new Thickness(0, 16, 0, 0) };
            _status = Ui.Hint(s.LoadingLoaders);
            _status.Width = TextWidth;
            _status.Height = 48;
            _progress = new ProgressBar { Minimum = 0, Maximum = 1, Height = 6, Opacity = 0, Margin = new Thickness(0, 4, 0, 0) };
            _moreVersions = Ui.LinkButton(s.MoreVersions);
            _moreVersions.IsEnabled = false;
            _moreVersions.Click += async (sender, e) => await PickFromAll();
            _cancel = Ui.Button(s.Cancel);
            _cancel.Click += (sender, e) => Close();

            Content = new StackPanel
            {
                Margin = new Thickness(24, 20),
                Children = new Controls
                {
                    Ui.Heading(s.ChooseLoader),
                    Wrapped(Ui.Hint(s.ChooseLoaderHint(instance.Version))),
                    _blocks,
                    new Decorator { Child = _status, Margin = new Thickness(0, 16, 0, 0) },
                    _progress,
                    new Grid
                    {
                        Margin = new Thickness(0, 16, 0, 0),
                        ColumnDefinitions = new ColumnDefinitions
                        {
                            new ColumnDefinition(GridLength.Auto),
                            new ColumnDefinition(1, GridUnitType.Star),
                            new ColumnDefinition(GridLength.Auto),
                        },
                        Children = new Controls { _moreVersions, Ui.At(_cancel, 0, 2) },
                    },
                },
            };

            Load();
        }

        /// <summary>
        /// Shows the loaders for <paramref name="instance"/>'s Minecraft
        /// version. Completes with the prepared instance's data, or null.
        /// Install progress also goes to <paramref name="progress"/>.
        /// </summary>
        public static Task<JToken?> Run(BackendClient backend, InstanceInfo instance, IProgress<BackendEvent>? progress) =>
            new LoaderDialog(backend, instance, progress).ShowDialog<JToken?>();

        private static TextBlock Wrapped(TextBlock text)
        {
            text.Width = TextWidth;
            return text;
        }

        private async void Load()
        {
            var s = Strings.Current;
            try
            {
                var result = await _backend.RequestAsync("loaders.list", new { minecraft = _instance.Version });
                _all = result["all"];
                foreach (var loader in result["loaders"] ?? new JArray())
                {
                    _blocks.Children.Add(Block(loader));
                }

                _moreVersions.IsEnabled = _all != null && _all.Any();
                _status.Text = (bool?)result["cached"] == true ? s.OfflineLoaderList : string.Empty;
            }
            catch (BackendException e)
            {
                ShowError(s.CouldNotLoadLoaders(s.Describe(e)));
            }
        }

        // The loader's name on top, its latest version below; greyed out, with why, when it can't be installed.
        private Control Block(JToken loader)
        {
            var s = Strings.Current;
            var name = (string?)loader["name"] ?? string.Empty;
            var type = (string?)loader["type"] ?? string.Empty;
            var latest = (string?)loader["latest"];
            var available = (bool?)loader["available"] == true && latest != null;
            var below = available
                ? new TextBlock { Text = latest, Foreground = Ui.Muted }
                : new TextBlock
                {
                    Text = (string?)loader["reason_code"] == "unreachable" ? s.LoaderUnreachable(name) : s.NoBuildFor(_instance.Version),
                    Foreground = Ui.Red,
                    FontSize = 12,
                    TextWrapping = TextWrapping.Wrap,
                    Width = BlockWidth - 32,
                };
            var block = new Button
            {
                Width = BlockWidth,
                Height = 96,
                Padding = new Thickness(12, 10),
                VerticalContentAlignment = VerticalAlignment.Top,
                HorizontalContentAlignment = HorizontalAlignment.Left,
                IsEnabled = available,
                Content = new StackPanel
                {
                    Gap = 2,
                    Children = new Controls { new TextBlock { Text = name, FontSize = 18, FontWeight = Perspex.Media.FontWeight.Light }, below },
                },
            };
            block.Click += async (sender, e) => await Install(type, name, latest!);
            _available.Add(available);
            return block;
        }

        private async Task PickFromAll()
        {
            if (_busy || _all == null)
            {
                return;
            }

            var build = await LoaderVersionsDialog.Run(_all);
            if (build != null)
            {
                await Install(build.Type, build.Name, build.Version);
            }
        }

        private void SetBusy(bool busy)
        {
            _busy = busy;
            var blocks = _blocks.Children.OfType<Button>().ToList();
            for (var i = 0; i < blocks.Count; i++)
            {
                blocks[i].IsEnabled = !busy && i < _available.Count && _available[i];
            }

            _moreVersions.IsEnabled = !busy && _all != null;
            _cancel.IsEnabled = !busy;
            _progress.Opacity = busy ? 1 : 0;
            _progress.Value = 0;
        }

        private async Task Install(string type, string name, string version)
        {
            if (_busy)
            {
                return;
            }

            var s = Strings.Current;
            SetBusy(true);
            _status.Foreground = Ui.Muted;
            _status.Text = s.Installing($"{name} {version}");
            try
            {
                // Only an instance on the shared folder gets its own, with the worlds copied.
                var plan = _instance.Loader == null && _instance.Folder == "shared"
                    ? await _backend.RequestAsync("instances.folder_plan", new { id = _instance.Id, folder = "own" })
                    : new JObject { ["worlds"] = new JArray(), ["large"] = false };
                var events = new Progress<BackendEvent>(e =>
                {
                    _mainProgress?.Report(e);
                    if (e.Name != "progress")
                    {
                        return;
                    }

                    var message = ProgressMessages.Describe(e.Data, out var fraction);
                    if (fraction != null)
                    {
                        _progress.Value = fraction.Value;
                    }

                    if (message != null)
                    {
                        _status.Text = message(Strings.Current);
                    }
                });
                var result = await FolderCopyDialog.Run(_backend, _instance, plan, false, (resolutions, operation, progress) =>
                    _backend.RequestAsync("instances.prepare_mods", new JObject
                    {
                        ["id"] = _instance.Id,
                        ["loader"] = type,
                        ["loader_version"] = version,
                        ["resolutions"] = resolutions,
                        ["operation"] = operation,
                    }, progress), events);
                if (result != null)
                {
                    Close(result["instance"]);
                    return;
                }

                _status.Text = string.Empty;
            }
            catch (BackendException e)
            {
                ShowError(s.Describe(e));
            }

            SetBusy(false);
        }

        private void ShowError(string message)
        {
            _status.Foreground = Ui.Red;
            _status.Text = message;
        }
    }
}
