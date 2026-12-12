using System;
using System.Linq;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Templates;
using Perspex.Layout;
using Perspex.Media;

namespace MinePractice
{
    /// <summary>
    /// The launcher's main window. For milestone 0 it only lists Minecraft versions.
    /// The UI is built in code: XAML support was removed from the vendored Perspex.
    /// </summary>
    public sealed class MainWindow : Window
    {
        private static readonly Brush Muted = SolidColorBrush.Parse("#727272");
        private static readonly Brush Accent = SolidColorBrush.Parse("#1976d2");

        private readonly BackendClient? _backend;
        private readonly TextBlock _status;
        private readonly ListBox _versions;
        private readonly Button _refresh;
        private readonly CheckBox _showSnapshots;

        public MainWindow(BackendClient? backend, string? startupError)
        {
            _backend = backend;

            Title = "MinePractice";
            // Perspex alpha2 sizes windows through ClientSize (its setter is private); Width/Height are ignored.
            SetValue(ClientSizeProperty, new Size(720, 520));

            _refresh = new Button { Content = "Refresh", Padding = new Thickness(12, 4) };
            _refresh.Click += (s, e) => LoadVersions();

            _showSnapshots = new CheckBox { Content = "Show snapshots and old versions", Margin = new Thickness(12, 0, 0, 0) };
            _showSnapshots.Click += (s, e) => LoadVersions();

            _versions = new ListBox
            {
                Margin = new Thickness(16, 8),
                DataTemplates = new DataTemplates { new DataTemplate<VersionInfo>(VersionRow) },
                [Grid.RowProperty] = 2,
            };

            _status = new TextBlock
            {
                Margin = new Thickness(16, 4, 16, 10),
                Foreground = Muted,
                [Grid.RowProperty] = 3,
            };

            Content = new Grid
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
                    new TextBlock
                    {
                        Text = "MinePractice",
                        FontSize = 24,
                        FontWeight = FontWeight.Medium,
                        Foreground = Accent,
                        Margin = new Thickness(16, 12, 16, 4),
                    },
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Margin = new Thickness(16, 4),
                        Children = new Controls { _refresh, _showSnapshots },
                        [Grid.RowProperty] = 1,
                    },
                    _versions,
                    _status,
                },
            };

            if (_backend == null)
            {
                _refresh.IsEnabled = false;
                _status.Text = startupError ?? "The backend is not available.";
            }
            else
            {
                LoadVersions();
            }
        }

        private static Control VersionRow(VersionInfo version) => new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Gap = 12,
            Children = new Controls
            {
                new TextBlock { Text = version.Id, FontSize = 15, Width = 220 },
                new TextBlock { Text = version.Type, Foreground = Muted, Width = 90 },
                new TextBlock { Text = version.ReleaseTime.ToString("yyyy-MM-dd"), Foreground = Muted, Width = 100 },
                new TextBlock { Text = version.IsLatest ? "latest" : string.Empty, Foreground = Accent },
            },
        };

        // async void is fine here: this is a top-level UI action and handles its own errors.
        private async void LoadVersions()
        {
            if (_backend == null)
            {
                return;
            }

            _refresh.IsEnabled = false;
            _status.Text = "Loading the version list…";

            try
            {
                var type = _showSnapshots.IsChecked ? null : "release";
                var result = await _backend.RequestAsync(
                    "versions.list",
                    new { type },
                    new Progress<JObject>(p => _status.Text = $"Loading the version list ({p["stage"]})…"));

                var latest = result["latest"]!;
                var versions = result["versions"]!.Select(v => VersionInfo.FromJson(v, latest)).ToList();
                _versions.Items = versions;
                _status.Text = $"{versions.Count} versions. Latest release: {latest["release"]}, latest snapshot: {latest["snapshot"]}.";
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not load versions ({e.Code}): {e.Message}";
            }
            finally
            {
                _refresh.IsEnabled = true;
            }
        }
    }
}
