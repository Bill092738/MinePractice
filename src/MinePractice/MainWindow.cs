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
using Perspex.Threading;

namespace MinePractice
{
    /// <summary>
    /// The launcher's main window: instances on the left; player name, Play,
    /// progress and the game's log on the right. Rarely needed options live in
    /// the Advanced options dialog.
    /// The UI is built in code: XAML support was removed from the vendored Perspex.
    /// </summary>
    public sealed class MainWindow : Window
    {
        private const int MaxLogLines = 400;
        private const double MB = 1024.0 * 1024;
        private const string FirstInstanceName = "Minecraft";

        private readonly BackendClient? _backend;
        private readonly TextBlock _status;
        private readonly ListBox _instances;
        private readonly Button _newInstance;
        private readonly Button _deleteInstance;
        private readonly Button _advanced;
        private readonly TextBox _playerName;
        private readonly Button _play;
        private readonly ProgressBar _progress;
        private readonly TextBlock _progressText;
        private readonly TextBlock _log;
        private readonly ScrollViewer _logScroller;

        private readonly Queue<string> _logLines = new Queue<string>();
        private bool _logChanged;
        private bool _loading;
        private string? _runningId;

        public MainWindow(BackendClient? backend, string? startupError)
        {
            _backend = backend;

            Title = "MinePractice";
            // Perspex alpha2 sizes windows through ClientSize (its setter is private); Width/Height are ignored.
            SetValue(ClientSizeProperty, new Size(980, 600));

            _instances = new ListBox
            {
                Margin = new Thickness(0, 8),
                DataTemplates = new DataTemplates { new DataTemplate<InstanceInfo>(InstanceRow) },
            };

            _newInstance = Ui.Button("New instance");
            _newInstance.Click += (s, e) => NewInstance();
            _deleteInstance = Ui.Button("Delete");
            _deleteInstance.Click += (s, e) => DeleteInstance();

            _playerName = new TextBox { Text = "Player", Margin = new Thickness(0, 4, 0, 12) };

            _play = Ui.Button("Play", "accent");
            _play.FontSize = 18;
            _play.Padding = new Thickness(0, 10);
            _play.HorizontalAlignment = HorizontalAlignment.Stretch;
            _play.Click += (s, e) => Launch();

            _progress = new ProgressBar
            {
                Minimum = 0,
                Maximum = 1,
                Value = 0,
                Foreground = Ui.Green,
                Margin = new Thickness(0, 12, 0, 4),
            };
            _progressText = new TextBlock { Foreground = Ui.Muted, TextWrapping = TextWrapping.Wrap, Text = "Pick an instance, then press Play." };

            _log = new TextBlock { Text = string.Empty, FontSize = 11, TextWrapping = TextWrapping.Wrap };
            _logScroller = new ScrollViewer
            {
                Content = _log,
                CanScrollHorizontally = false,
                Margin = new Thickness(0, 4, 0, 0),
            };

            _status = new TextBlock { Foreground = Ui.Muted, VerticalAlignment = VerticalAlignment.Center };
            _advanced = Ui.Button("Advanced options");
            _advanced.Click += (s, e) => ShowAdvancedOptions();

            var instancesPane = new Grid
            {
                Margin = new Thickness(16, 8, 8, 8),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    new TextBlock { Text = "Instances", Foreground = Ui.Muted },
                    Ui.At(_instances, 1),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Gap = 8,
                        Children = new Controls { _newInstance, _deleteInstance },
                    }, 2),
                },
                [Grid.RowProperty] = 1,
            };

            var playPane = new Grid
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
                    new RowDefinition(1, GridUnitType.Star),
                },
                Children = new Controls
                {
                    new TextBlock { Text = "Player name", Foreground = Ui.Muted },
                    Ui.At(_playerName, 1),
                    Ui.At(_play, 2),
                    Ui.At(_progress, 3),
                    Ui.At(_progressText, 4),
                    Ui.At(new TextBlock { Text = "Game log", Foreground = Ui.Muted, Margin = new Thickness(0, 20, 0, 0) }, 5),
                    Ui.At(_logScroller, 6),
                },
                [Grid.RowProperty] = 1,
                [Grid.ColumnProperty] = 1,
            };

            var footer = new Grid
            {
                Margin = new Thickness(16, 4, 16, 12),
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(1, GridUnitType.Star),
                    new ColumnDefinition(GridLength.Auto),
                },
                Children = new Controls { _status, Ui.At(_advanced, 0, 1) },
                [Grid.RowProperty] = 2,
                [Grid.ColumnSpanProperty] = 2,
            };

            var title = Ui.Heading("MinePractice", 26);
            title.Margin = new Thickness(16, 12, 16, 4);
            Grid.SetColumnSpan(title, 2);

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
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls { title, instancesPane, playPane, footer },
            };

            // Redraw the log a few times a second rather than once per line: a
            // starting game can print hundreds of lines at once.
            DispatcherTimer.Run(FlushLog, TimeSpan.FromMilliseconds(200));

            // Subscribing reports the current value at once, so the controls must exist by now.
            _instances.GetObservable(SelectingItemsControl.SelectedItemProperty).Subscribe(_ => OnInstanceSelected());

            if (_backend == null)
            {
                _status.Text = startupError ?? "The backend is not available.";
            }
            else
            {
                Initialize();
            }

            UpdateButtons();
        }

        private InstanceInfo? Selected => _instances.SelectedItem as InstanceInfo;

        private static Control InstanceRow(InstanceInfo instance)
        {
            var details = $"Minecraft {instance.Version} · "
                + (instance.IsInstalled ? "ready to play" : "downloads when you first play it");
            if (instance.Folder == "own")
            {
                details += " · own folder";
            }
            else if (instance.Folder == "custom")
            {
                details += " · custom folder";
            }

            return new StackPanel
            {
                Margin = new Thickness(4, 4),
                Children = new Controls
                {
                    new TextBlock { Text = instance.Name, FontSize = 16 },
                    new TextBlock { Text = details, Foreground = Ui.Muted, FontSize = 12 },
                },
            };
        }

        private void UpdateButtons()
        {
            var ready = _backend != null && !_loading;
            var selected = Selected;
            _play.IsEnabled = ready && _runningId == null && selected != null;
            _newInstance.IsEnabled = ready;
            _deleteInstance.IsEnabled = ready && selected != null && selected.Id != _runningId;
            _advanced.IsEnabled = ready;
            _playerName.IsEnabled = _runningId == null;
        }

        private void OnInstanceSelected()
        {
            var selected = Selected;
            if (selected != null)
            {
                _status.Text = $"{selected.Name} keeps its worlds in {selected.GameDir}";
            }

            UpdateButtons();
        }

        // async void is fine here: these are top-level UI actions that handle their own errors.
        private async void Initialize()
        {
            _loading = true;
            UpdateButtons();
            try
            {
                var settings = await _backend!.RequestAsync("settings.get");
                _playerName.Text = (string?)settings["player_name"] ?? "Player";

                if (await LoadInstances() == 0)
                {
                    await CreateFirstInstance();
                }
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not talk to the backend: {e.Message}";
            }
            finally
            {
                _loading = false;
                UpdateButtons();
            }
        }

        /// <summary>
        /// Shows the instances, selecting <paramref name="selectId"/> (or the
        /// one selected before, or the most recently played). Returns how many there are.
        /// </summary>
        private async Task<int> LoadInstances(string? selectId = null)
        {
            var keep = selectId ?? Selected?.Id;
            var result = await _backend!.RequestAsync("instances.list");
            var list = result["instances"]!.Select(InstanceInfo.FromJson).ToList();
            _instances.Items = list;
            _instances.SelectedItem = list.FirstOrDefault(i => i.Id == keep) ?? list.FirstOrDefault();
            if (list.Count == 0)
            {
                _status.Text = "No instances yet. Press New instance to make one.";
            }

            UpdateButtons();
            return list.Count;
        }

        // A first-time player gets an instance of the latest release, so Play just works.
        private async Task CreateFirstInstance()
        {
            try
            {
                var versions = await _backend!.RequestAsync("versions.list", new { type = "release" });
                var latest = (string)versions["latest"]!["release"]!;
                var created = await _backend.RequestAsync("instances.create", new { name = FirstInstanceName, version = latest });
                await LoadInstances((string)created["id"]!);
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not set up your first instance ({e.Message}). Press New instance to try again.";
            }
        }

        private async void NewInstance()
        {
            try
            {
                var id = await NewInstanceDialog.Run(_backend!);
                if (id != null)
                {
                    await LoadInstances(id);
                }
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not create the instance: {e.Message}";
            }
        }

        private async void DeleteInstance()
        {
            var instance = Selected;
            if (instance == null)
            {
                return;
            }

            string message;
            if (instance.HasOwnFolder)
            {
                message = $"This also deletes its own game folder, with its worlds, mods and options, for good:\n{instance.GameDir}";
                if (instance.Folder != "own")
                {
                    message = "This also deletes the folder it used to have of its own, with its worlds, mods and options, for good.";
                }
            }
            else if (instance.Folder == "custom")
            {
                message = $"Its game folder is kept:\n{instance.GameDir}";
            }
            else
            {
                message = "Your worlds stay in the shared game folder, where your other instances can still play them.";
            }

            if (!await ConfirmDialog.Ask($"Delete {instance.Name}?", message, "Delete", "danger"))
            {
                return;
            }

            try
            {
                await _backend!.RequestAsync("instances.delete", new { id = instance.Id });
                await LoadInstances();
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not delete {instance.Name}: {e.Message}";
            }
        }

        private async void ShowAdvancedOptions()
        {
            try
            {
                if (await AdvancedOptionsDialog.Run(_backend!, Selected))
                {
                    await LoadInstances();
                }
            }
            catch (BackendException e)
            {
                _status.Text = $"Could not open the advanced options: {e.Message}";
            }
        }

        private async void Launch()
        {
            var instance = Selected;
            if (_backend == null || instance == null)
            {
                return;
            }

            _runningId = instance.Id;
            UpdateButtons();
            ClearLog();
            _progress.Value = 0;
            _progressText.Text = $"Preparing {instance.Name}…";

            try
            {
                var playerName = (_playerName.Text ?? string.Empty).Trim();
                await _backend.RequestAsync("settings.set", new { player_name = playerName });

                var result = await _backend.RequestAsync(
                    "game.launch",
                    new { instance = instance.Id, player_name = playerName },
                    new Progress<BackendEvent>(e => OnLaunchEvent(instance, e)));

                var exitCode = (int?)result["exit_code"];
                _progressText.Text = exitCode == 0
                    ? $"{instance.Name} closed."
                    : $"Minecraft stopped with exit code {exitCode?.ToString() ?? "unknown"}. See the log below.";
            }
            catch (BackendException e)
            {
                _progressText.Text = $"Could not start {instance.Name}: {e.Message}";
            }
            finally
            {
                _progress.Value = 0;
                _runningId = null;
                await RefreshQuietly();
            }
        }

        private void OnLaunchEvent(InstanceInfo instance, BackendEvent e)
        {
            switch (e.Name)
            {
                case "progress":
                    ShowProgress(e.Data);
                    break;
                case "started":
                    _progress.Value = 1;
                    _progressText.Text = $"Minecraft {instance.Version} is running, please wait for its window to appear.";
                    RefreshQuietlyAndForget();
                    break;
                case "log":
                    AppendLog(FormatLog(e.Data));
                    break;
            }
        }

        // The list shows "ready to play" once a version is downloaded.
        private async Task RefreshQuietly()
        {
            try
            {
                await LoadInstances();
            }
            catch (BackendException)
            {
                UpdateButtons();
            }
        }

        private async void RefreshQuietlyAndForget() => await RefreshQuietly();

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
