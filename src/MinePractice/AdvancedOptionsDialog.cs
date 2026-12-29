using System;
using System.Threading.Tasks;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Primitives;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Everything a player never has to touch to play: the download source,
    /// memory and Java arguments, setting up mp for the terminal, and the
    /// selected instance's game folder and Java. About the launcher opens
    /// from here too. Completes with true if something was saved.
    /// </summary>
    /// <remarks>
    /// Mods start here too: "Prepare for mods" under the instance's folder
    /// opens <see cref="LoaderDialog"/>. A prepared instance gets a third
    /// column with its loader, the mods folder and uninstalling, and can't
    /// use the shared folder. Switching between the shared folder and its own
    /// copies the worlds, through <see cref="FolderCopyDialog"/>.
    ///
    /// "Command line" only shows in the packages, which have an mp to set up
    /// (cli.path_status): the same setup mp offers in a terminal, for
    /// players who never open one. It takes effect at once, without Save.
    /// </remarks>
    public sealed class AdvancedOptionsDialog : Window
    {
        // Fixed widths: alpha2 only wraps text that is given a finite width.
        // The two columns every instance has set the window's 16:10 shape; a
        // prepared instance's mods column only makes it wider.
        private const double ColumnWidth = 440;
        private const double ModsColumnWidth = 260;
        private const double ColumnGap = 24;
        private const double TwoColumns = ColumnWidth * 2 + ColumnGap;
        // "Set up mp…" and the gap after it, beside its hint.
        private const double CliButtonRoom = 112;

        private readonly BackendClient _backend;
        private readonly IProgress<BackendEvent>? _progress;
        private readonly InstanceInfo? _instance;

        private readonly RadioButton _mojang;
        private readonly RadioButton _bmclapi;
        private readonly TextBox _memory;
        private readonly TextBox _jvmArgs;
        private readonly RadioButton? _sharedFolder;
        private readonly RadioButton? _ownFolder;
        private readonly RadioButton? _customFolder;
        private readonly TextBox? _customFolderPath;
        private readonly TextBox? _javaPath;
        private readonly Button _save;
        private readonly TextBlock? _cliHint;
        private readonly Button? _setUpMp;

        private AdvancedOptionsDialog(BackendClient backend, Draft draft, InstanceInfo? instance, JToken? cli, IProgress<BackendEvent>? progress)
        {
            _backend = backend;
            _instance = instance;
            _progress = progress;
            var s = Strings.Current;
            Title = s.AdvancedOptions;
            FontFamily = s.FontFamily;
            var loader = instance?.Loader;
            var shader = instance?.Shader;
            var hasExtras = loader != null || shader != null;

            _mojang = Radio(s.MojangRecommended, !draft.Bmclapi);
            _bmclapi = Radio(s.BmclapiMirror, draft.Bmclapi);
            _memory = new TextBox { Text = draft.Memory, Width = 120, HorizontalAlignment = HorizontalAlignment.Left };
            _jvmArgs = new TextBox { Text = draft.JvmArgs };

            var launcher = new StackPanel
            {
                Width = ColumnWidth,
                Children = new Controls
                {
                    Section(s.Downloads),
                    new StackPanel { Gap = 4, Children = new Controls { _mojang, _bmclapi } },
                    Hint(s.ChecksumHint),

                    Section(s.MemoryAndJavaArguments),
                    Label(s.MemoryInMb),
                    _memory,
                    Label(s.ExtraJavaArguments),
                    _jvmArgs,
                    Hint(s.JavaArgumentsHint),
                },
            };
            if (cli != null && (bool?)cli["available"] == true)
            {
                // One row, button first, so the window keeps its shape; what
                // the button changes is in the question it asks.
                _setUpMp = Ui.Button(s.SetUpMpButton);
                _setUpMp.VerticalAlignment = VerticalAlignment.Center;
                _setUpMp.Click += async (sender, e) => await SetUpMp(cli);
                _cliHint = Hint(string.Empty, ColumnWidth - CliButtonRoom);
                _cliHint.VerticalAlignment = VerticalAlignment.Center;
                ShowCli(cli);
                launcher.Children.Add(Section(s.CommandLine));
                launcher.Children.Add(new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Gap = 12,
                    Children = new Controls { _setUpMp, _cliHint },
                });
            }

            var columnsPanel = new StackPanel { Orientation = Orientation.Horizontal, Children = new Controls { launcher } };

            if (instance != null)
            {
                var folder = draft.Folder ?? instance.Folder;
                _sharedFolder = Radio(s.FolderShared, folder == "shared");
                _sharedFolder.IsEnabled = !hasExtras;
                // alpha2 draws a disabled radio button like any other: grey it out.
                _sharedFolder.Opacity = !hasExtras ? 1 : 0.45;
                _ownFolder = Radio(s.FolderOwn, folder == "own");
                _customFolder = new RadioButton { Content = s.FolderCustom, IsChecked = folder == "custom", VerticalAlignment = VerticalAlignment.Center };
                _customFolderPath = new TextBox { Text = draft.CustomFolder ?? instance.CustomFolder ?? string.Empty, Margin = new Thickness(8, 0, 0, 0) };
                _javaPath = new TextBox { Text = draft.JavaPath ?? instance.JavaPath ?? string.Empty };
                OneOf(_sharedFolder, _ownFolder, _customFolder);
                columnsPanel.Children.Add(InstanceColumn(instance));
                if (hasExtras)
                {
                    columnsPanel.Children.Add(ModsColumn(instance, loader, shader));
                }
            }
            else
            {
                var none = Hint(s.NoInstanceForOptions);
                none.Margin = new Thickness(ColumnGap, 50, 0, 0); // level with the first options
                columnsPanel.Children.Add(none);
            }

            _save = Ui.Button(s.Save, "accent");
            _save.Click += (s, e) => Save();
            var cancel = Ui.Button(s.Cancel);
            cancel.Click += (s, e) => Close();
            var about = Ui.Button(s.About);
            about.Click += async (s, e) => await AboutDialog.Run(_backend);

            var body = new StackPanel
            {
                Children = new Controls
                {
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        Gap = 16,
                        Children = new Controls
                        {
                            Ui.Heading(s.AdvancedOptions),
                            new TextBlock { Text = s.NothingToChangeHere, Foreground = Ui.Muted, FontSize = 12, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(0, 0, 0, 4) },
                        },
                    },
                    columnsPanel,
                },
            };
            var width = TwoColumns + (hasExtras ? ColumnGap + ModsColumnWidth : 0) + Ui.DialogMargin.Left + Ui.DialogMargin.Right;
            Ui.Dialog(this, width, body, Ui.Footer(about, _save, cancel), height: Ui.DialogHeight(TwoColumns + Ui.DialogMargin.Left + Ui.DialogMargin.Right));
        }

        /// <summary>
        /// Shows the options for the launcher and, if given, one instance.
        /// Completes with true if something was saved. The progress of
        /// preparing for mods and of copying worlds also goes to
        /// <paramref name="progress"/>.
        /// </summary>
        public static async Task<bool> Run(BackendClient backend, InstanceInfo? instance, IProgress<BackendEvent>? progress = null)
        {
            var settings = await backend.RequestAsync("settings.get");
            var draft = new Draft
            {
                Bmclapi = (string?)settings["download_source"] == "bmclapi",
                Memory = ((int?)settings["memory_mb"] ?? 2048).ToString(),
                JvmArgs = (string?)settings["jvm_args"] ?? string.Empty,
            };
            var changed = false;
            while (true)
            {
                var cli = await CliStatus(backend);
                var result = await new AdvancedOptionsDialog(backend, draft, instance, cli, progress).ShowDialog<object?>();
                if (!(result is Reopen reopen))
                {
                    return changed || (result is bool saved && saved);
                }

                // Preparing for mods or uninstalling the loader saved the instance and
                // changed the columns: open again at the new size, keeping what was typed.
                // (alpha2 windows don't follow their content's size once shown.)
                changed = true;
                instance = reopen.Instance;
                draft = reopen.Draft;
            }
        }

        // Null if the backend can't say (one from before 0.5.3): the section stays hidden.
        private static async Task<JToken?> CliStatus(BackendClient backend)
        {
            try
            {
                return await backend.RequestAsync("cli.path_status");
            }
            catch (BackendException)
            {
                return null;
            }
        }

        // What was typed but not saved yet, kept when the dialog opens again.
        private sealed class Draft
        {
            public bool Bmclapi { get; set; }

            public string Memory { get; set; } = string.Empty;

            public string JvmArgs { get; set; } = string.Empty;

            public string? Folder { get; set; }

            public string? CustomFolder { get; set; }

            public string? JavaPath { get; set; }
        }

        private sealed class Reopen
        {
            public Reopen(InstanceInfo instance, Draft draft)
            {
                Instance = instance;
                Draft = draft;
            }

            public InstanceInfo Instance { get; }

            public Draft Draft { get; }
        }

        private void CloseAndReopen(InstanceInfo instance)
        {
            var draft = new Draft
            {
                Bmclapi = _bmclapi.IsChecked,
                Memory = _memory.Text ?? string.Empty,
                JvmArgs = _jvmArgs.Text ?? string.Empty,
                // A folder choice made before preparing no longer counts: the instance's own does.
                CustomFolder = _customFolderPath?.Text,
                JavaPath = _javaPath?.Text,
            };
            Close(new Reopen(instance, draft));
        }

        // Text in a column needs a width to wrap and to be measured right.
        private static TextBlock Fit(TextBlock text, double width = ColumnWidth)
        {
            text.Width = width;
            text.TextWrapping = TextWrapping.Wrap;
            return text;
        }

        private static TextBlock Hint(string text, double width = ColumnWidth) => Fit(Ui.Hint(text), width);

        private static TextBlock Label(string text, double width = ColumnWidth) => Fit(Ui.Label(text), width);

        private static RadioButton Radio(string text, bool isChecked) =>
            new RadioButton { Content = Fit(new TextBlock { Text = text }, ColumnWidth - 24), IsChecked = isChecked };

        // alpha2 groups radio buttons by their parent; these don't share one.
        private static void OneOf(params RadioButton[] buttons)
        {
            foreach (var button in buttons)
            {
                button.GetObservable(ToggleButton.IsCheckedProperty).Subscribe(isChecked =>
                {
                    if (isChecked)
                    {
                        foreach (var other in buttons)
                        {
                            if (other != button)
                            {
                                other.IsChecked = false;
                            }
                        }
                    }
                });
            }
        }

        private static TextBlock Section(string text)
        {
            var heading = Ui.Heading(text, 16);
            heading.Margin = new Thickness(0, 16, 0, 4);
            return heading;
        }

        // The instance's game folder and Java, then mods. Only the last part
        // differs once the instance has a loader, so nothing else moves.
        private Control InstanceColumn(InstanceInfo instance)
        {
            var s = Strings.Current;
            var custom = new Grid
            {
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(GridLength.Auto),
                    new ColumnDefinition(1, GridUnitType.Star),
                },
                Children = new Controls { _customFolder!, Ui.At(_customFolderPath!, 0, 1) },
            };
            var panel = new StackPanel
            {
                Width = ColumnWidth,
                Margin = new Thickness(ColumnGap, 0, 0, 0),
                Children = new Controls
                {
                    Section(s.ThisInstance(instance.Name)),
                    Label(s.GameFolder),
                    new StackPanel { Gap = 4, Children = new Controls { _sharedFolder!, _ownFolder!, custom } },
                    Hint(s.FolderHint(instance.GameDir)),
                    Label(s.Java),
                    _javaPath!,
                    Hint(s.JavaHint),
                },
            };

            if (instance.Loader != null || instance.Shader != null)
            {
                var why = Hint(s.SharedNeedsNoModsOrShaders);
                why.Margin = new Thickness(0, 8, 0, 0);
                panel.Children.Add(why);
            }
            else
            {
                var prepareMods = Ui.Button(s.PrepareForMods);
                prepareMods.Click += async (sender, e) => await PrepareForMods();
                var prepareShaders = Ui.Button(s.PrepareForShaders);
                prepareShaders.Click += async (sender, e) => await PrepareForShaders();
                panel.Children.Add(new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Gap = 8,
                    Margin = new Thickness(0, 8, 0, 4),
                    Children = new Controls { prepareMods, prepareShaders },
                });
                panel.Children.Add(Hint(s.PrepareForModsHint));
            }

            return panel;
        }

        // Only prepared instances have it: mods and/or shaders, folders and uninstalling.
        private Control ModsColumn(InstanceInfo instance, LoaderInfo? loader, ShaderInfo? shader)
        {
            var s = Strings.Current;
            var column = new StackPanel
            {
                Width = ModsColumnWidth,
                Margin = new Thickness(ColumnGap, 0, 0, 0),
            };

            if (loader != null)
            {
                var manage = Ui.Button(s.ManageMods);
                manage.Click += async (sender, e) => await ModsDialog.Run(_backend, _instance!);
                var change = Ui.Button(s.ChangeLoaderVersion);
                change.Click += async (sender, e) => await PrepareForMods();
                var uninstall = Ui.Button(s.UninstallLoader);
                uninstall.Click += async (sender, e) => await UninstallLoader();
                column.Children.Add(Section(s.Mods));
                column.Children.Add(Label(s.LoaderInstalled(loader.Name), ModsColumnWidth));
                column.Children.Add(Hint(s.ModsHint(instance.Version), ModsColumnWidth));
                column.Children.Add(new StackPanel
                {
                    Gap = 6,
                    Margin = new Thickness(0, 8, 0, 0),
                    HorizontalAlignment = HorizontalAlignment.Left,
                    Children = new Controls { manage, change, uninstall },
                });
            }
            else
            {
                column.Children.Add(Section(s.Mods));
                column.Children.Add(Hint(s.OptiFineBlocksMods, ModsColumnWidth));
            }

            column.Children.Add(Section(s.Shaders));
            if (shader != null)
            {
                var openShaders = Ui.Button(s.OpenShaderpacksFolder);
                openShaders.Click += async (sender, e) => await OpenFolder("shaderpacks");
                var changeShader = Ui.Button(s.ChangeShaderVersion);
                changeShader.Click += async (sender, e) => await PrepareForShaders();
                var uninstallShader = Ui.Button(s.UninstallShader);
                uninstallShader.Click += async (sender, e) => await UninstallShader();
                column.Children.Add(Label(s.ShaderInstalled(shader.Name), ModsColumnWidth));
                column.Children.Add(Hint(s.ShadersHint(instance.Version), ModsColumnWidth));
                column.Children.Add(new StackPanel
                {
                    Gap = 6,
                    Margin = new Thickness(0, 8, 0, 0),
                    HorizontalAlignment = HorizontalAlignment.Left,
                    Children = new Controls { openShaders, changeShader, uninstallShader },
                });
            }
            else
            {
                var prepareShaders = Ui.Button(s.PrepareForShaders);
                prepareShaders.Margin = new Thickness(0, 4, 0, 4);
                prepareShaders.HorizontalAlignment = HorizontalAlignment.Left;
                prepareShaders.Click += async (sender, e) => await PrepareForShaders();
                column.Children.Add(prepareShaders);
                column.Children.Add(Hint(s.PrepareForShadersWithLoaderHint, ModsColumnWidth));
            }

            return column;
        }

        // Like a Windows message box: there's room for a long message with a path in it.
        private static Task ShowError(string message) =>
            ConfirmDialog.Tell(Strings.Current.SomethingWentWrong, message);

        private string ChosenFolder() =>
            _customFolder!.IsChecked ? "custom" : _ownFolder!.IsChecked ? "own" : "shared";

        private async Task PrepareForMods()
        {
            if (_instance == null)
            {
                return;
            }

            var prepared = await LoaderDialog.Run(_backend, _instance, _progress);
            if (prepared != null)
            {
                CloseAndReopen(InstanceInfo.FromJson(prepared));
            }
        }

        private async Task PrepareForShaders()
        {
            if (_instance == null)
            {
                return;
            }

            var prepared = await ShaderDialog.Run(_backend, _instance, _progress);
            if (prepared != null)
            {
                CloseAndReopen(InstanceInfo.FromJson(prepared));
            }
        }

        // The hint says what the button would do, or that there's nothing left to do.
        private void ShowCli(JToken status)
        {
            var s = Strings.Current;
            var dir = Short((string?)status["dir"] ?? string.Empty);
            var shim = (string?)status["shim"];
            var ready = (bool?)status["ready"] == true;
            var blocked = (bool?)status["blocked"] == true;
            _cliHint!.Text = blocked ? s.CommandLineBlocked(Short(shim ?? dir))
                : ready ? s.CommandLineReady
                : s.CommandLineShort;
            _setUpMp!.IsEnabled = !ready && !blocked;
        }

        // ~/.local/bin, as a terminal would show it. Windows paths stay whole.
        private static string Short(string path)
        {
            var home = Environment.GetEnvironmentVariable("HOME");
            if (Environment.OSVersion.Platform == PlatformID.Win32NT || string.IsNullOrEmpty(home))
            {
                return path;
            }

            home = home!.TrimEnd('/');
            return path.StartsWith(home + "/", StringComparison.Ordinal) ? "~" + path.Substring(home.Length) : path;
        }

        private async Task SetUpMp(JToken status)
        {
            var s = Strings.Current;
            var dir = Short((string?)status["dir"] ?? string.Empty);
            if (!await ConfirmDialog.Ask(s.SetUpMp, s.CommandLineHint(dir, status["shim"]?.Type == JTokenType.String), s.SetUp))
            {
                return;
            }

            _setUpMp!.IsEnabled = false;
            try
            {
                var result = await _backend.RequestAsync("cli.path_setup");
                ShowCli(result);
                var manual = (string?)result["manual"];
                var addedTo = (string?)result["added_to"];
                if (manual != null)
                {
                    await ConfirmDialog.Tell(s.SetUpMp, s.MpAddLine(manual));
                }
                else
                {
                    // On Windows, the PATH is in the registry rather than a file.
                    var message = addedTo == null ? s.CommandLineReady
                        : s.MpAdded(dir, addedTo == @"HKCU\Environment" ? null : Short(addedTo));
                    await ConfirmDialog.Tell(s.MpSetUp, message);
                }
            }
            catch (BackendException e)
            {
                await ShowError(s.Describe(e));
                _setUpMp.IsEnabled = true;
            }
        }

        private async Task OpenFolder(string folder)
        {
            try
            {
                await _backend.RequestAsync("instances.open_folder", new { id = _instance!.Id, folder });
            }
            catch (BackendException e)
            {
                await ShowError(Strings.Current.Describe(e));
            }
        }

        private async Task UninstallLoader()
        {
            var s = Strings.Current;
            var instance = _instance!;
            var message = instance.Shader?.Type == "iris"
                ? s.UninstallLoaderWithIrisMessage(instance.GameDir)
                : s.UninstallLoaderMessage(instance.GameDir);
            if (!await ConfirmDialog.Ask(s.UninstallLoaderTitle(instance.Loader!.Name),
                    message, s.UninstallLoader, "danger"))
            {
                return;
            }

            try
            {
                var updated = await _backend.RequestAsync("instances.update", new JObject { ["id"] = instance.Id, ["loader"] = null });
                CloseAndReopen(InstanceInfo.FromJson(updated));
            }
            catch (BackendException e)
            {
                await ShowError(s.Describe(e));
            }
        }

        private async Task UninstallShader()
        {
            var s = Strings.Current;
            var instance = _instance!;
            if (!await ConfirmDialog.Ask(s.UninstallShaderTitle(instance.Shader!.Name),
                    s.UninstallShaderMessage(instance.Shader.Type == "iris", instance.GameDir), s.UninstallShader, "danger"))
            {
                return;
            }

            try
            {
                var updated = await _backend.RequestAsync("instances.update", new JObject { ["id"] = instance.Id, ["shader"] = null });
                CloseAndReopen(InstanceInfo.FromJson(updated));
            }
            catch (BackendException e)
            {
                await ShowError(s.Describe(e));
            }
        }

        private async void Save()
        {
            if (!int.TryParse((_memory.Text ?? string.Empty).Trim(), out var memory))
            {
                await ShowError(Strings.Current.MemoryNotANumber);
                return;
            }

            _save.IsEnabled = false;
            try
            {
                await _backend.RequestAsync("settings.set", new
                {
                    download_source = _bmclapi.IsChecked ? "bmclapi" : "mojang",
                    memory_mb = memory,
                    jvm_args = (_jvmArgs.Text ?? string.Empty).Trim(),
                });

                if (_instance != null)
                {
                    var folder = ChosenFolder();
                    var customFolder = folder == "custom" ? (_customFolderPath!.Text ?? string.Empty).Trim() : null;
                    var changes = new JObject
                    {
                        ["id"] = _instance.Id,
                        ["java_path"] = (_javaPath!.Text ?? string.Empty).Trim(),
                    };

                    // Changing folders (including to/from a custom folder) copies the worlds along, leaving the source intact.
                    var folderChanged = folder != _instance.Folder
                        || (folder == "custom" && !string.Equals(customFolder, _instance.CustomFolder ?? string.Empty, StringComparison.Ordinal));
                    if (folderChanged)
                    {
                        if (!await MoveWorlds(folder, customFolder))
                        {
                            _save.IsEnabled = true;
                            return;
                        }
                    }

                    await _backend.RequestAsync("instances.update", changes);
                }

                Close(true);
            }
            catch (BackendException e)
            {
                // Settings saved before an instance error stay saved; say what's left to fix.
                await ShowError(Strings.Current.Describe(e));
                _save.IsEnabled = true;
            }
        }

        // Copies the worlds into the new folder and saves it. False if the player backed out.
        private async Task<bool> MoveWorlds(string folder, string? customFolder)
        {
            var instance = _instance!;
            var planRequest = new JObject { ["id"] = instance.Id, ["folder"] = folder };
            if (folder == "custom" && !string.IsNullOrEmpty(customFolder))
            {
                planRequest["custom_folder"] = customFolder;
            }

            var plan = await _backend.RequestAsync("instances.folder_plan", planRequest);
            var left = (int?)plan["mods_left_behind"] ?? 0;
            if (left > 0 && !await ConfirmDialog.Ask(
                    Strings.Current.ModsStayBehindTitle, Strings.Current.ModsStayBehind(left, instance.GameDir), Strings.Current.Continue))
            {
                return false;
            }

            var result = await FolderCopyDialog.Run(_backend, instance, plan, folder == "shared", (resolutions, operation, events) =>
            {
                var request = new JObject
                {
                    ["id"] = instance.Id,
                    ["folder"] = folder,
                    ["resolutions"] = resolutions,
                    ["operation"] = operation,
                };
                if (folder == "custom" && !string.IsNullOrEmpty(customFolder))
                {
                    request["custom_folder"] = customFolder;
                }

                return _backend.RequestAsync("instances.change_folder", request, events);
            }, _progress);
            return result != null;
        }
    }
}
