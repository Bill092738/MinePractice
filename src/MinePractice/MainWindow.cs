using System;
using System.Collections.Generic;
using System.Linq;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Templates;
using Perspex.Layout;
using Perspex.Media;
using Perspex.Threading;

namespace MinePractice
{
    /// <summary>
    /// The launcher's main window: the version list on the left; player name,
    /// Play button, progress and the game's log on the right.
    /// The UI is built in code: XAML support was removed from the vendored Perspex.
    /// </summary>
    public sealed class MainWindow : Window
    {
        private const int MaxLogLines = 400;
        private const double MB = 1024.0 * 1024;

        private static readonly Brush Muted = SolidColorBrush.Parse("#727272");
        private static readonly Brush Accent = SolidColorBrush.Parse("#1976d2");
        private static readonly Brush Green = SolidColorBrush.Parse("#2e9e3e");

        private readonly BackendClient? _backend;
        private readonly TextBlock _status;
        private readonly ListBox _versions;
        private readonly Button _refresh;
        private readonly CheckBox _showSnapshots;
        private readonly TextBox _playerName;
        private readonly Button _play;
        private readonly ProgressBar _progress;
        private readonly TextBlock _progressText;
        private readonly TextBlock _log;
        private readonly ScrollViewer _logScroller;
        private readonly ProgressBar _listLoading;

        // The "installed" label of each row in the version list, so a version can
        // be marked installed without rebuilding the list (which would scroll it).
        private readonly Dictionary<string, TextBlock> _installedTags = new Dictionary<string, TextBlock>();

        private readonly Queue<string> _logLines = new Queue<string>();
        private bool _logChanged;
        private bool _loadingVersions;
        private bool _launching;

        public MainWindow(BackendClient? backend, string? startupError)
        {
            _backend = backend;

            Title = "MinePractice";
            // Perspex alpha2 sizes windows through ClientSize (its setter is private); Width/Height are ignored.
            SetValue(ClientSizeProperty, new Size(980, 600));

            _refresh = new Button { Content = "Refresh", Padding = new Thickness(12, 4) };
            _refresh.Click += (s, e) => LoadVersions();

            _showSnapshots = new CheckBox { Content = "Show snapshots and old versions", Margin = new Thickness(12, 0, 0, 0) };
            _showSnapshots.Click += (s, e) => LoadVersions();

            _versions = new ListBox
            {
                Margin = new Thickness(16, 8, 8, 8),
                DataTemplates = new DataTemplates { new DataTemplate<VersionInfo>(VersionRow) },
                [Grid.RowProperty] = 2,
            };

            // Perspex alpha2's ProgressBar has no indeterminate mode; LoadVersions animates it.
            // Transparent rather than hidden when idle, so the layout doesn't jump.
            _listLoading = new ProgressBar
            {
                Minimum = 0,
                Maximum = 1,
                Foreground = Green,
                Opacity = 0,
                Margin = new Thickness(16, 0, 8, 4),
                [Grid.RowProperty] = 3,
            };

            _playerName = new TextBox { Text = "Player", Margin = new Thickness(0, 4, 0, 12) };

            _play = new Button
            {
                Content = "Play",
                FontSize = 18,
                Padding = new Thickness(0, 8),
                HorizontalAlignment = HorizontalAlignment.Stretch,
            };
            _play.Click += (s, e) => Launch();

            _progress = new ProgressBar
            {
                Minimum = 0,
                Maximum = 1,
                Value = 0,
                Foreground = Green,
                Margin = new Thickness(0, 12, 0, 4),
            };
            _progressText = new TextBlock { Foreground = Muted, Text = "Pick a version, then press Play." };

            _log = new TextBlock { Text = string.Empty, FontSize = 11, TextWrapping = TextWrapping.Wrap };
            _logScroller = new ScrollViewer
            {
                Content = _log,
                CanScrollHorizontally = false,
                Margin = new Thickness(0, 4, 0, 0),
                [Grid.RowProperty] = 7,
            };

            _status = new TextBlock
            {
                Margin = new Thickness(16, 4, 16, 10),
                Foreground = Muted,
                [Grid.RowProperty] = 4,
                [Grid.ColumnSpanProperty] = 2,
            };

            var side = new Grid
            {
                Margin = new Thickness(8, 8, 16, 8),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                },
                Children = new Controls
                {
                    new TextBlock { Text = "Player name", Foreground = Muted },
                    WithRow(_playerName, 1),
                    WithRow(_play, 2),
                    WithRow(_progress, 3),
                    WithRow(_progressText, 4),
                    WithRow(new TextBlock
                    {
                        Text = "Game log",
                        Foreground = Muted,
                        Margin = new Thickness(0, 20, 0, 0)
                    }, 6),
                    _logScroller,
                },
                [Grid.RowProperty] = 2,
                [Grid.RowSpanProperty] = 2,
                [Grid.ColumnProperty] = 1,
            };

            Content = new Grid
            {
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(1, GridUnitType.Star),
                    new ColumnDefinition(360, GridUnitType.Pixel),
                },
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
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
                        [Grid.ColumnSpanProperty] = 2,
                    },
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Margin = new Thickness(16, 4),
                        Children = new Controls { _refresh, _showSnapshots },
                        [Grid.RowProperty] = 1,
                    },
                    _versions,
                    _listLoading,
                    side,
                    _status,
                },
            };

            // Redraw the log a few times a second rather than once per line: a
            // starting game can print hundreds of lines at once.
            DispatcherTimer.Run(FlushLog, TimeSpan.FromMilliseconds(200));

            if (_backend == null)
            {
                _status.Text = startupError ?? "The backend is not available.";
            }
            else
            {
                LoadVersions();
            }

            UpdateButtons();
        }

        private static Control WithRow(Control control, int row)
        {
            Grid.SetRow(control, row);
            return control;
        }

        private Control VersionRow(VersionInfo version)
        {
            var installed = new TextBlock
            {
                Text = version.IsInstalled ? "installed" : string.Empty,
                Foreground = Green,
                Width = 70,
            };
            _installedTags[version.Id] = installed;

            return new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Gap = 12,
                Children = new Controls
                {
                    new TextBlock { Text = version.Id, FontSize = 15, Width = 200 },
                    new TextBlock { Text = version.Type, Foreground = Muted, Width = 80 },
                    new TextBlock { Text = version.ReleaseTime.ToString("yyyy-MM-dd"), Foreground = Muted, Width = 90 },
                    installed,
                    new TextBlock { Text = version.IsLatest ? "latest" : string.Empty, Foreground = Accent },
                },
            };
        }

        private void MarkInstalled(string id)
        {
            if (_installedTags.TryGetValue(id, out var tag))
            {
                tag.Text = "installed";
            }
        }

        private void UpdateButtons()
        {
            var ready = _backend != null;
            _refresh.IsEnabled = ready && !_loadingVersions;
            _play.IsEnabled = ready && !_launching;
            _playerName.IsEnabled = !_launching;
        }

        // async void is fine here: these are top-level UI actions that handle their own errors.
        private async void LoadVersions()
        {
            if (_backend == null)
            {
                return;
            }

            _loadingVersions = true;
            UpdateButtons();
            _status.Text = "Loading the version list…";
            StartListLoadingBar();

            try
            {
                var type = _showSnapshots.IsChecked ? null : "release";
                var result = await _backend.RequestAsync("versions.list", new { type });

                var latest = result["latest"]!;
                var versions = result["versions"]!.Select(v => VersionInfo.FromJson(v, latest)).ToList();
                _installedTags.Clear();
                _versions.Items = versions;
                _versions.SelectedItem = versions.FirstOrDefault(v => v.IsLatest) ?? versions.FirstOrDefault();
                var installed = versions.Count(v => v.IsInstalled);
                _status.Text = $"{versions.Count} versions, {installed} installed. Latest release: {latest["release"]}, latest snapshot: {latest["snapshot"]}.";
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not load versions ({e.Code}): {e.Message}";
            }
            finally
            {
                _loadingVersions = false;
                UpdateButtons();
            }
        }

        // Sweeps the bar under the list while it loads; fills it and fades it out when done.
        private void StartListLoadingBar()
        {
            _listLoading.Opacity = 1;
            _listLoading.Value = 0;
            DispatcherTimer.Run(
                () =>
                {
                    if (_loadingVersions)
                    {
                        _listLoading.Value = _listLoading.Value >= 1 ? 0 : _listLoading.Value + 0.04;
                        return true;
                    }

                    _listLoading.Value = 1;
                    DispatcherTimer.Run(
                        () =>
                        {
                            if (!_loadingVersions)
                            {
                                _listLoading.Opacity = 0;
                            }

                            return false;
                        },
                        TimeSpan.FromMilliseconds(400));
                    return false;
                },
                TimeSpan.FromMilliseconds(30));
        }

        private async void Launch()
        {
            if (_backend == null)
            {
                return;
            }

            if (!(_versions.SelectedItem is VersionInfo version))
            {
                _progressText.Text = "Pick a version first.";
                return;
            }

            _launching = true;
            UpdateButtons();
            ClearLog();
            _progress.Value = 0;
            _progressText.Text = $"Preparing {version.Id}…";

            try
            {
                var result = await _backend.RequestAsync(
                    "game.launch",
                    new { version = version.Id, player_name = (_playerName.Text ?? string.Empty).Trim() },
                    new Progress<BackendEvent>(e => OnLaunchEvent(version, e)));

                var exitCode = (int?)result["exit_code"];
                _progressText.Text = exitCode == 0
                    ? $"Minecraft {version.Id} closed."
                    : $"Minecraft {version.Id} stopped with exit code {exitCode?.ToString() ?? "unknown"}. See the log below.";
            }
            catch (BackendException e)
            {
                _progressText.Text = $"Could not start {version.Id}: {e.Message}";
            }
            finally
            {
                _progress.Value = 0;
                _launching = false;
                UpdateButtons();
            }
        }

        private void OnLaunchEvent(VersionInfo version, BackendEvent e)
        {
            switch (e.Name)
            {
                case "progress":
                    ShowProgress(e.Data);
                    break;
                case "started":
                    MarkInstalled(version.Id);
                    _progress.Value = 1;
                    _progressText.Text = $"Minecraft {version.Id} is running, please wait for the window to appear.";
                    break;
                case "log":
                    AppendLog(FormatLog(e.Data));
                    break;
            }
        }

        private void ShowProgress(JObject data)
        {
            var stage = (string?)data["stage"];
            if (stage == "downloading")
            {
                var bytesTotal = (double?)data["bytes_total"] ?? 0;
                var bytesDone = (double?)data["bytes_done"] ?? 0;
                _progress.Value = bytesTotal > 0 ? bytesDone / bytesTotal : 1;
                _progressText.Text = bytesTotal > 0
                    ? $"Downloading {data["files_done"]}/{data["files_total"]} files ({bytesDone / MB:0.0} of {bytesTotal / MB:0.0} MB)"
                    : "Checking files…";
                return;
            }

            _progressText.Text = stage switch
            {
                "version" => "Checking the version…",
                "java" => "Checking Java…",
                "assets" => "Checking game assets…",
                "natives" => "Preparing native libraries…",
                "starting" => "Starting Minecraft…",
                _ => _progressText.Text,
            };
        }

        private static string FormatLog(JObject entry)
        {
            var message = (string?)entry["message"] ?? string.Empty;
            var level = (string?)entry["level"];
            if (level == null)
            {
                return message;
            }

            var time = entry["time"] != null ? ((DateTime)entry["time"]!).ToLocalTime().ToString("HH:mm:ss") : "--:--:--";
            return $"[{time}] [{entry["thread"]}/{level}] {message}";
        }

        private void ClearLog()
        {
            _logLines.Clear();
            _logChanged = true;
        }

        private void AppendLog(string line)
        {
            _logLines.Enqueue(line);
            while (_logLines.Count > MaxLogLines)
            {
                _logLines.Dequeue();
            }

            _logChanged = true;
        }

        private bool FlushLog()
        {
            if (_logChanged)
            {
                _log.Text = string.Join("\n", _logLines);
                _logChanged = false;
            }

            // Keep following the end of the log.
            var bottom = Math.Max(0, _logScroller.Extent.Height - _logScroller.Viewport.Height);
            if (_logScroller.Offset.Y != bottom)
            {
                _logScroller.Offset = new Vector(0, bottom);
            }

            return true;
        }
    }
}
