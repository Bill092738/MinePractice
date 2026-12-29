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
    /// Prepares an instance for shaders: one block per shader loader (Iris,
    /// OptiFine), with its latest version below its name. Follows the exact
    /// same interaction pattern as <see cref="LoaderDialog"/>.
    /// Completes with the prepared instance, or null.
    /// </summary>
    public sealed class ShaderDialog : Window
    {
        private const double BlockWidth = 250;
        private const double TextWidth = BlockWidth * 2 + 12;

        private readonly BackendClient _backend;
        private readonly InstanceInfo _instance;
        private readonly IProgress<BackendEvent>? _mainProgress;
        private readonly StackPanel _blocks;
        private readonly TextBlock _status;
        private readonly ProgressBar _progress;
        private readonly Button _moreVersions;
        private readonly Button _cancel;
        private readonly List<bool> _available = new List<bool>();
        private JToken? _all;
        private bool _busy;

        private ShaderDialog(BackendClient backend, InstanceInfo instance, IProgress<BackendEvent>? progress)
        {
            _backend = backend;
            _instance = instance;
            _mainProgress = progress;
            var s = Strings.Current;
            Title = s.ChooseShader;
            FontFamily = s.FontFamily;
            _blocks = new StackPanel { Orientation = Orientation.Horizontal, Gap = 12, Height = 96, Margin = new Thickness(0, 16, 0, 0) };
            _status = Ui.Hint(s.LoadingShaders);
            _status.Width = TextWidth;
            _status.Height = 48;
            _progress = new ProgressBar { Minimum = 0, Maximum = 1, Height = 6, Opacity = 0, Margin = new Thickness(0, 4, 0, 0) };
            _moreVersions = Ui.LinkButton(s.MoreVersions);
            _moreVersions.IsEnabled = false;
            _moreVersions.Click += async (sender, e) => await PickFromAll();
            _cancel = Ui.Button(s.Cancel);
            _cancel.Click += (sender, e) => Close();

            var body = new StackPanel
            {
                Children = new Controls
                {
                    Ui.Heading(s.ChooseShader),
                    Wrapped(Ui.Hint(s.ChooseShaderHint(instance.Version))),
                    _blocks,
                    new Decorator { Child = _status, Margin = new Thickness(0, 16, 0, 0) },
                    _progress,
                },
            };
            Ui.Dialog(this, TextWidth + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(_moreVersions, _cancel));

            Load();
        }

        /// <summary>
        /// Shows the shader loaders for <paramref name="instance"/>'s Minecraft
        /// version. Completes with the prepared instance's data, or null.
        /// Install progress also goes to <paramref name="progress"/>.
        /// </summary>
        public static Task<JToken?> Run(BackendClient backend, InstanceInfo instance, IProgress<BackendEvent>? progress) =>
            new ShaderDialog(backend, instance, progress).ShowDialog<JToken?>();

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
                var request = new JObject { ["minecraft"] = _instance.Version };
                if (_instance.Loader != null)
                {
                    request["loader"] = _instance.Loader.Type;
                }

                var result = await _backend.RequestAsync("shaders.list", request);
                _all = result["all"];
                foreach (var shader in result["shaders"] ?? new JArray())
                {
                    _blocks.Children.Add(Block(shader));
                }

                _moreVersions.IsEnabled = _all != null && _all.Any();
                _status.Text = (bool?)result["cached"] == true ? s.OfflineLoaderList : string.Empty;
            }
            catch (BackendException e)
            {
                ShowError(s.CouldNotLoadShaders(s.Describe(e)));
            }
        }

        private Control Block(JToken shader)
        {
            var s = Strings.Current;
            var name = (string?)shader["name"] ?? string.Empty;
            var type = (string?)shader["type"] ?? string.Empty;
            var latest = (string?)shader["latest"];
            var reasonCode = (string?)shader["reason_code"];
            var available = (bool?)shader["available"] == true && latest != null;
            var below = available
                ? new TextBlock
                {
                    Text = latest,
                    Foreground = Ui.Muted,
                    TextWrapping = TextWrapping.Wrap,
                    Width = BlockWidth - 32,
                }
                : new TextBlock
                {
                    Text = reasonCode == "unreachable" ? s.LoaderUnreachable(name)
                        : reasonCode == "incompatible_loader" && _instance.Loader != null ? s.OptiFineIncompatible(_instance.Loader.Name)
                        : s.NoBuildFor(_instance.Version),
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
            block.Click += async (sender, e) => await Install(type, name, latest!, exact: false);
            _available.Add(available);
            return block;
        }

        private async Task PickFromAll()
        {
            if (_busy || _all == null)
            {
                return;
            }

            var s = Strings.Current;
            var build = await LoaderVersionsDialog.Run(_all, s.AllShaderVersions, s.AllShaderVersionsHint);
            if (build != null)
            {
                await Install(build.Type, build.Name, build.Version, exact: true);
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

        // Without an exact version the backend chooses: the latest, or the Iris
        // and Sodium a modpack brought, which its other mods are made for.
        private async Task Install(string type, string name, string version, bool exact)
        {
            if (_busy)
            {
                return;
            }

            var s = Strings.Current;
            SetBusy(true);
            _status.Foreground = Ui.Muted;
            _status.Text = s.Installing(exact ? $"{name} {version}" : name);
            try
            {
                var plan = _instance.Folder == "shared"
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
                {
                    var request = new JObject
                    {
                        ["id"] = _instance.Id,
                        ["shader"] = type,
                        ["resolutions"] = resolutions,
                        ["operation"] = operation,
                    };
                    if (exact)
                    {
                        request["shader_version"] = version;
                    }

                    return _backend.RequestAsync("instances.prepare_shaders", request, progress);
                }, events);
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
