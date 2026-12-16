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
    /// The launcher's main window: instances on the left; the player name (or
    /// the skin-server account chosen in More features), Play, progress and
    /// the game's log on the right. Rarely needed options live in
    /// the Advanced options dialog, extras such as server status in the More
    /// features menu; the language button sits in the corner.
    /// The UI is built in code (XAML support was removed from the vendored
    /// Perspex), and rebuilt when the language changes.
    /// </summary>
    public sealed class MainWindow : Window
    {
        private const int MaxLogLines = 400;
        private const double MB = 1024.0 * 1024;
        private const string FirstInstanceName = "Minecraft";

        private readonly BackendClient? _backend;
        private readonly Queue<string> _logLines = new Queue<string>();

        // Controls; BuildContent makes a new set.
        private TextBlock _status = null!;
        private ListBox _instances = null!;
        private Button _newInstance = null!;
        private Button _deleteInstance = null!;
        private Button _advanced = null!;
        private Button _moreFeatures = null!;
        private Button _language = null!;
        private TextBlock _playerLabel = null!;
        private TextBox _playerName = null!;
        private Grid _accountRow = null!;
        private Button _play = null!;
        private ProgressBar _progress = null!;
        private TextBlock _progressText = null!;
        private TextBlock _log = null!;
        private ScrollViewer _logScroller = null!;

        // What the controls show, kept so a rebuild can show it again. Texts
        // are kept as functions of the language, so they come back translated.
        private List<InstanceInfo> _instanceList = new List<InstanceInfo>();
        private string _playerNameText = "Player";
        private AccountInfo? _account;
        private double _progressValue;
        private Func<Strings, string> _progressMessage = s => s.PickInstanceThenPlay;
        private Func<Strings, string> _statusMessage = s => string.Empty;

        private bool _logChanged;
        private bool _loading;
        private string? _runningId;

        public MainWindow(BackendClient? backend, string? startupError)
        {
            _backend = backend;

            Title = "MinePractice";
            // Perspex alpha2 sizes windows through ClientSize (its setter is private); Width/Height are ignored.
            SetValue(ClientSizeProperty, new Size(980, 600));

            BuildContent();

            // Redraw the log a few times a second rather than once per line: a
            // starting game can print hundreds of lines at once.
            DispatcherTimer.Run(FlushLog, TimeSpan.FromMilliseconds(200));

            if (_backend == null)
            {
                var error = startupError;
                SetStatus(s => error ?? s.BackendNotAvailable);
            }
            else
            {
                Initialize();
            }

            UpdateButtons();
        }

        private static Strings S => Strings.Current;

        private InstanceInfo? Selected => _instances.SelectedItem as InstanceInfo;

        private void BuildContent()
        {
            var s = S;
            FontFamily = s.FontFamily;
            var selectedId = _instances?.SelectedItem is InstanceInfo selected ? selected.Id : null;

            _instances = new ListBox
            {
                Margin = new Thickness(0, 8),
                DataTemplates = new DataTemplates { new DataTemplate<InstanceInfo>(InstanceRow) },
            };

            _newInstance = Ui.Button(s.NewInstance);
            _newInstance.Click += (sender, e) => NewInstance();
            _deleteInstance = Ui.Button(s.Delete);
            _deleteInstance.Click += (sender, e) => DeleteInstance();

            _playerName = new TextBox { Text = _playerNameText, Margin = new Thickness(0, 4, 0, 12) };
            _playerLabel = new TextBlock { Foreground = Ui.Muted };
            // Alpha2's Grid can't have its columns replaced, so they are set once here.
            _accountRow = new Grid
            {
                Margin = new Thickness(0, 4, 0, 12),
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(44, GridUnitType.Pixel),
                    new ColumnDefinition(1, GridUnitType.Star),
                },
            };

            _play = Ui.Button(s.Play, "accent");
            _play.FontSize = 18;
            _play.Padding = new Thickness(0, 10);
            _play.HorizontalAlignment = HorizontalAlignment.Stretch;
            _play.Click += (sender, e) => Launch();

            _progress = new ProgressBar
            {
                Minimum = 0,
                Maximum = 1,
                Value = _progressValue,
                Foreground = Ui.Green,
                Margin = new Thickness(0, 12, 0, 4),
            };
            _progressText = new TextBlock { Foreground = Ui.Muted, TextWrapping = TextWrapping.Wrap, Text = _progressMessage(s) };

            _log = new TextBlock { Text = string.Join("\n", _logLines), FontSize = 11, TextWrapping = TextWrapping.Wrap };
            _logScroller = new ScrollViewer
            {
                Content = _log,
                CanScrollHorizontally = false,
                Margin = new Thickness(0, 4, 0, 0),
            };

            _language = Ui.LanguageButton();
            _language.Margin = new Thickness(0, 0, 8, 0);
            _language.Click += (sender, e) => ChangeLanguage();
            _status = new TextBlock { Foreground = Ui.Muted, VerticalAlignment = VerticalAlignment.Center, Text = _statusMessage(s) };
            _advanced = Ui.Button(s.AdvancedOptions);
            _advanced.Click += (sender, e) => ShowAdvancedOptions();
            _moreFeatures = Ui.Button(s.MoreFeatures);
            _moreFeatures.Click += (sender, e) => ShowMoreFeatures();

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
                    new TextBlock { Text = s.Instances, Foreground = Ui.Muted },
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
                    _playerLabel,
                    Ui.At(new StackPanel { Children = new Controls { _playerName, _accountRow } }, 1),
                    Ui.At(_play, 2),
                    Ui.At(_progress, 3),
                    Ui.At(_progressText, 4),
                    Ui.At(new TextBlock { Text = s.GameLog, Foreground = Ui.Muted, Margin = new Thickness(0, 20, 0, 0) }, 5),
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
                    new ColumnDefinition(GridLength.Auto),
                    new ColumnDefinition(1, GridUnitType.Star),
                    new ColumnDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    _language,
                    Ui.At(_status, 0, 1),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Gap = 8,
                        Children = new Controls { _moreFeatures, _advanced },
                    }, 0, 2),
                },
                [Grid.RowProperty] = 2,
                [Grid.ColumnSpanProperty] = 2,
            };

            var name = Ui.Heading("MinePractice", 26);
            name.VerticalAlignment = VerticalAlignment.Center;
            var title = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Gap = 10,
                Margin = new Thickness(16, 12, 16, 4),
                Children = new Controls { Ui.Logo(32), name },
            };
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

            ShowInstances(selectedId);
            ShowAccount();

            // Subscribing reports the current value at once, so the controls must exist by now.
            _instances.GetObservable(SelectingItemsControl.SelectedItemProperty).Subscribe(_ => OnInstanceSelected());
            _logChanged = true;
        }

        private static Control InstanceRow(InstanceInfo instance)
        {
            var s = S;
            var details = $"Minecraft {instance.Version} · " + (instance.IsInstalled ? s.InstanceReady : s.InstanceNotDownloaded);
            if (instance.Folder == "own")
            {
                details += " · " + s.InstanceOwnFolder;
            }
            else if (instance.Folder == "custom")
            {
                details += " · " + s.InstanceCustomFolder;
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

        // The offline name box, or the chosen skin-server account with its face.
        private void ShowAccount()
        {
            var s = S;
            var account = _account;
            _playerLabel.Text = account == null ? s.PlayerName : s.Account;
            _playerName.IsVisible = account == null;
            _accountRow.IsVisible = account != null;
            _accountRow.Children.Clear();
            if (account == null)
            {
                return;
            }

            _accountRow.Children.Add(Ui.Avatar(account.Name, account.Avatar, 32));
            _accountRow.Children.Add(Ui.At(new StackPanel
            {
                VerticalAlignment = VerticalAlignment.Center,
                Children = new Controls
                {
                    new TextBlock { Text = account.Name, FontSize = 15 },
                    new TextBlock { Text = account.ServerName, Foreground = Ui.Muted, FontSize = 12 },
                },
            }, 0, 1));
        }

        // Which account Play uses; shown without going online.
        private async Task LoadAccount()
        {
            var list = await _backend!.RequestAsync("accounts.list");
            _account = (list["accounts"] ?? new JArray()).Select(AccountInfo.FromJson).FirstOrDefault(a => a.IsSelected);
            ShowAccount();
        }

        private void SetStatus(Func<Strings, string> message)
        {
            _statusMessage = message;
            _status.Text = message(S);
        }

        private void SetProgress(Func<Strings, string> message)
        {
            _progressMessage = message;
            _progressText.Text = message(S);
        }

        private void SetProgressValue(double value)
        {
            _progressValue = value;
            _progress.Value = value;
        }

        private void UpdateButtons()
        {
            var ready = _backend != null && !_loading;
            var selected = Selected;
            _play.IsEnabled = ready && _runningId == null && selected != null;
            _newInstance.IsEnabled = ready;
            _deleteInstance.IsEnabled = ready && selected != null && selected.Id != _runningId;
            _advanced.IsEnabled = ready;
            _moreFeatures.IsEnabled = ready;
            _language.IsEnabled = ready;
            _playerName.IsEnabled = _runningId == null;
        }

        private void OnInstanceSelected()
        {
            var selected = Selected;
            if (selected != null)
            {
                SetStatus(s => s.KeepsWorldsIn(selected.Name, selected.GameDir));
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
                _playerNameText = (string?)settings["player_name"] ?? "Player";
                _playerName.Text = _playerNameText;
                await LoadAccount();

                if (await LoadInstances() == 0)
                {
                    await CreateFirstInstance();
                }
            }
            catch (BackendException e)
            {
                SetStatus(s => s.CouldNotTalkToBackend(s.Describe(e)));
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
            _instanceList = result["instances"]!.Select(InstanceInfo.FromJson).ToList();
            ShowInstances(keep);
            if (_instanceList.Count == 0)
            {
                SetStatus(s => s.NoInstancesYet);
            }

            UpdateButtons();
            return _instanceList.Count;
        }

        private void ShowInstances(string? selectId)
        {
            _instances.Items = _instanceList;
            _instances.SelectedItem = _instanceList.FirstOrDefault(i => i.Id == selectId) ?? _instanceList.FirstOrDefault();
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
                SetStatus(s => s.CouldNotSetUpFirstInstance(s.Describe(e)));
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
                SetStatus(s => s.CouldNotCreateInstance(s.Describe(e)));
            }
        }

        private async void DeleteInstance()
        {
            var instance = Selected;
            if (instance == null)
            {
                return;
            }

            var s = S;
            string message;
            if (instance.HasOwnFolder)
            {
                message = instance.Folder == "own" ? s.DeleteOwnFolder(instance.GameDir) : s.DeleteFormerOwnFolder;
            }
            else if (instance.Folder == "custom")
            {
                message = s.DeleteKeepsCustomFolder(instance.GameDir);
            }
            else
            {
                message = s.DeleteKeepsSharedFolder;
            }

            if (!await ConfirmDialog.Ask(s.DeleteTitle(instance.Name), message, s.Delete, "danger"))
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
                SetStatus(t => t.CouldNotDelete(instance.Name, t.Describe(e)));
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
                SetStatus(s => s.CouldNotOpenAdvancedOptions(s.Describe(e)));
            }
        }

        private async void ShowMoreFeatures()
        {
            try
            {
                var feature = await MoreFeaturesDialog.Run(_backend!);
                if (feature != null)
                {
                    await feature.Open(_backend!, Selected);
                    await LoadAccount(); // the account may have changed
                }
            }
            catch (BackendException e)
            {
                SetStatus(s => s.CouldNotOpenMoreFeatures(s.Describe(e)));
            }
        }

        private async void ChangeLanguage()
        {
            var chosen = await LanguageDialog.Run();
            if (chosen == null || chosen == S)
            {
                return;
            }

            _playerNameText = _playerName.Text ?? string.Empty;
            Strings.Current = chosen;
            BuildContent();
            UpdateButtons();

            try
            {
                await _backend!.RequestAsync("settings.set", new { language = chosen.Code });
            }
            catch (BackendException e)
            {
                SetStatus(s => s.CouldNotSaveLanguage(s.Describe(e)));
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
            SetProgressValue(0);
            SetProgress(s => s.Preparing(instance.Name));

            try
            {
                // The player name only counts offline; a skin-server account has its own.
                var playerName = (_playerName.Text ?? string.Empty).Trim();
                _playerNameText = playerName;
                if (_account == null)
                {
                    await _backend.RequestAsync("settings.set", new { player_name = playerName });
                }

                var result = await _backend.RequestAsync(
                    "game.launch",
                    _account == null
                        ? (object)new { instance = instance.Id, account = "offline", player_name = playerName }
                        : new { instance = instance.Id, account = _account.Id },
                    new Progress<BackendEvent>(e => OnLaunchEvent(instance, e)));

                var exitCode = (int?)result["exit_code"];
                if (exitCode == 0)
                {
                    SetProgress(s => s.GameClosed(instance.Name));
                }
                else
                {
                    SetProgress(s => s.GameStopped(exitCode?.ToString() ?? s.Unknown));
                }
            }
            catch (BackendException e)
            {
                SetProgress(s => s.CouldNotStart(instance.Name, s.Describe(e)));
            }
            finally
            {
                SetProgressValue(0);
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
                    SetProgressValue(1);
                    SetProgress(s => s.GameRunning(instance.Version));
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
                var filesDone = data["files_done"]?.ToString() ?? "0";
                var filesTotal = data["files_total"]?.ToString() ?? "0";
                SetProgressValue(bytesTotal > 0 ? bytesDone / bytesTotal : 1);
                SetProgress(bytesTotal > 0
                    ? (Func<Strings, string>)(s => s.Downloading(filesDone, filesTotal, bytesDone / MB, bytesTotal / MB))
                    : s => s.CheckingFiles);
                return;
            }

            Func<Strings, string>? message = stage switch
            {
                "version" => s => s.CheckingVersion,
                "java" => s => s.CheckingJava,
                "assets" => s => s.CheckingAssets,
                "natives" => s => s.PreparingNatives,
                "account" => s => s.CheckingAccount,
                "authlib_injector" => s => s.GettingAuthlibInjector,
                "starting" => s => s.StartingMinecraft,
                _ => null,
            };
            if (message != null)
            {
                SetProgress(message);
            }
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
