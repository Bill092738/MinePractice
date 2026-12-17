using System;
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
    /// Everything a player never has to touch to play: the download source,
    /// memory and Java arguments, and the selected instance's game folder and
    /// Java. About the launcher opens from here too. Completes with true if
    /// something was saved.
    /// </summary>
    /// <remarks>
    /// Mods start here too: "Prepare for mods" under the instance's folder
    /// opens <see cref="LoaderDialog"/>. A prepared instance gets a third
    /// column with its loader, the mods folder and uninstalling, and can't
    /// use the shared folder. Switching between the shared folder and its own
    /// copies the worlds, through <see cref="FolderCopyDialog"/>.
    /// </remarks>
    public sealed class AdvancedOptionsDialog : Window
    {
        // Fixed widths: alpha2 only wraps text that is given a finite width.
        // Three columns of 400 would be too wide for a 1,024 or 1,280 px screen.
        private const double ColumnWidth = 400;
        private const double NarrowColumnWidth = 320;
        private const double ColumnGap = 24;

        private readonly BackendClient _backend;
        private readonly IProgress<BackendEvent>? _progress;
        private readonly InstanceInfo? _instance;
        private readonly double _width;

        private readonly RadioButton _mojang;
        private readonly RadioButton _bmclapi;
        private readonly TextBox _memory;
        private readonly TextBox _jvmArgs;
        private readonly RadioButton? _sharedFolder;
        private readonly RadioButton? _ownFolder;
        private readonly RadioButton? _customFolder;
        private readonly TextBox? _customFolderPath;
        private readonly TextBox? _javaPath;
        private readonly TextBlock _error;
        private readonly Button _save;

        private AdvancedOptionsDialog(BackendClient backend, Draft draft, InstanceInfo? instance, IProgress<BackendEvent>? progress)
        {
            _backend = backend;
            _instance = instance;
            _progress = progress;
            var s = Strings.Current;
            Title = s.AdvancedOptions;
            FontFamily = s.FontFamily;
            var loader = instance?.Loader;
            var columns = loader != null ? 3 : 2;
            _width = loader != null ? NarrowColumnWidth : ColumnWidth;
            // The height follows the content: Chinese text needs taller lines.
            SetValue(ClientSizeProperty, new Size(_width * columns + ColumnGap * (columns - 1) + 48, 560));
            SizeToContent = SizeToContent.Height;

            _mojang = Radio(s.MojangRecommended, !draft.Bmclapi);
            _bmclapi = Radio(s.BmclapiMirror, draft.Bmclapi);
            _memory = new TextBox { Text = draft.Memory, Width = 120, HorizontalAlignment = HorizontalAlignment.Left };
            _jvmArgs = new TextBox { Text = draft.JvmArgs };

            var launcher = new StackPanel
            {
                Width = _width,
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
            var columnsPanel = new StackPanel { Orientation = Orientation.Horizontal, Children = new Controls { launcher } };

            if (instance != null)
            {
                var folder = draft.Folder ?? instance.Folder;
                _sharedFolder = Radio(s.FolderShared, folder == "shared");
                _sharedFolder.IsEnabled = loader == null;
                // alpha2 draws a disabled radio button like any other: grey it out.
                _sharedFolder.Opacity = loader == null ? 1 : 0.45;
                _ownFolder = Radio(s.FolderOwn, folder == "own");
                _customFolder = Radio(s.FolderCustom, folder == "custom");
                _customFolderPath = new TextBox { Text = draft.CustomFolder ?? instance.CustomFolder ?? string.Empty, Margin = new Thickness(24, 0, 0, 0) };
                _javaPath = new TextBox { Text = draft.JavaPath ?? instance.JavaPath ?? string.Empty };
                columnsPanel.Children.Add(InstanceColumn(instance));
                if (loader != null)
                {
                    columnsPanel.Children.Add(ModsColumn(instance, loader));
                }
            }

            // Room for three lines, kept from the start: the window doesn't grow
            // once shown, and a message that pushed the buttons out of it would
            // leave no way to save or cancel.
            _error = new TextBlock { Foreground = Ui.Red, TextWrapping = TextWrapping.Wrap, Width = _width * columns + ColumnGap * (columns - 1), Height = 58 };
            _save = Ui.Button(s.Save, "accent");
            _save.Click += (s, e) => Save();
            var cancel = Ui.Button(s.Cancel);
            cancel.Click += (s, e) => Close();
            var about = Ui.Button(s.About);
            about.Click += async (s, e) => await AboutDialog.Run(_backend);

            Content = new StackPanel
            {
                Margin = new Thickness(24, 20),
                Children = new Controls
                {
                    Ui.Heading(s.AdvancedOptions),
                    Ui.Hint(s.NothingToChangeHere),
                    columnsPanel,
                    new Decorator { Child = _error, Margin = new Thickness(0, 12, 0, 0) },
                    new Grid
                    {
                        Margin = new Thickness(0, 12, 0, 0),
                        ColumnDefinitions = new ColumnDefinitions
                        {
                            new ColumnDefinition(GridLength.Auto),
                            new ColumnDefinition(1, GridUnitType.Star),
                            new ColumnDefinition(GridLength.Auto),
                        },
                        Children = new Controls
                        {
                            about,
                            Ui.At(new StackPanel
                            {
                                Orientation = Orientation.Horizontal,
                                Gap = 8,
                                Children = new Controls { cancel, _save },
                            }, 0, 2),
                        },
                    },
                },
            };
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
                var result = await new AdvancedOptionsDialog(backend, draft, instance, progress).ShowDialog<object?>();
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
        private TextBlock Fit(TextBlock text, double indent = 0)
        {
            text.Width = _width - indent;
            text.TextWrapping = TextWrapping.Wrap;
            return text;
        }

        private TextBlock Hint(string text) => Fit(Ui.Hint(text));

        private TextBlock Label(string text) => Fit(Ui.Label(text));

        private RadioButton Radio(string text, bool isChecked) =>
            new RadioButton { Content = Fit(new TextBlock { Text = text }, 24), IsChecked = isChecked };

        private static TextBlock Section(string text)
        {
            var heading = Ui.Heading(text, 16);
            heading.Margin = new Thickness(0, 20, 0, 4);
            return heading;
        }

        // The instance's game folder and Java, and "Prepare for mods" until it has a loader.
        private Control InstanceColumn(InstanceInfo instance)
        {
            var s = Strings.Current;
            var loader = instance.Loader;
            var panel = new StackPanel { Width = _width, Margin = new Thickness(ColumnGap, 0, 0, 0) };
            panel.Children.AddRange(new Control[]
            {
                Section(s.ThisInstance(instance.Name)),
                Label(s.GameFolder),
                new StackPanel { Gap = 4, Children = new Controls { _sharedFolder!, _ownFolder!, _customFolder!, _customFolderPath! } },
            });
            if (loader != null)
            {
                var why = Hint(s.SharedNeedsNoMods);
                why.Margin = new Thickness(0, 4, 0, 0);
                panel.Children.Add(why);
            }

            panel.Children.Add(Hint(s.FolderHint(instance.GameDir)));
            if (loader == null)
            {
                var prepare = Ui.Button(s.PrepareForMods);
                prepare.Margin = new Thickness(0, 12, 0, 4);
                prepare.HorizontalAlignment = HorizontalAlignment.Left;
                prepare.Click += async (sender, e) => await PrepareForMods();
                panel.Children.Add(prepare);
                panel.Children.Add(Hint(s.PrepareForModsHint));
            }

            panel.Children.AddRange(new Control[] { Label(s.Java), _javaPath!, Hint(s.JavaHint) });
            return panel;
        }

        // Only prepared instances have it: the loader, the mods folder, uninstalling.
        private Control ModsColumn(InstanceInfo instance, LoaderInfo loader)
        {
            var s = Strings.Current;
            var open = Ui.Button(s.OpenModsFolder);
            open.Click += async (sender, e) => await OpenModsFolder();
            var change = Ui.Button(s.ChangeLoaderVersion);
            change.Click += async (sender, e) => await PrepareForMods();
            var uninstall = Ui.Button(s.UninstallLoader);
            uninstall.Click += async (sender, e) => await UninstallLoader();

            return new StackPanel
            {
                Width = _width,
                Margin = new Thickness(ColumnGap, 0, 0, 0),
                Children = new Controls
                {
                    Section(s.Mods),
                    Label(s.LoaderInstalled(loader.Name)),
                    Hint(s.ModsHint(instance.Version)),
                    new StackPanel
                    {
                        Gap = 8,
                        Margin = new Thickness(0, 12, 0, 0),
                        HorizontalAlignment = HorizontalAlignment.Left,
                        Children = new Controls { open, change, uninstall },
                    },
                },
            };
        }

        private string ChosenFolder() =>
            _customFolder!.IsChecked ? "custom" : _ownFolder!.IsChecked ? "own" : "shared";

        private async Task PrepareForMods()
        {
            if (_instance == null)
            {
                return;
            }

            _error.Text = string.Empty;
            var prepared = await LoaderDialog.Run(_backend, _instance, _progress);
            if (prepared != null)
            {
                CloseAndReopen(InstanceInfo.FromJson(prepared));
            }
        }

        private async Task OpenModsFolder()
        {
            _error.Text = string.Empty;
            try
            {
                await _backend.RequestAsync("instances.open_folder", new { id = _instance!.Id, folder = "mods" });
            }
            catch (BackendException e)
            {
                _error.Text = Strings.Current.Describe(e);
            }
        }

        private async Task UninstallLoader()
        {
            var s = Strings.Current;
            var instance = _instance!;
            if (!await ConfirmDialog.Ask(s.UninstallLoaderTitle(instance.Loader!.Name),
                    s.UninstallLoaderMessage(instance.GameDir), s.UninstallLoader, "danger"))
            {
                return;
            }

            _error.Text = string.Empty;
            try
            {
                var updated = await _backend.RequestAsync("instances.update", new JObject { ["id"] = instance.Id, ["loader"] = null });
                CloseAndReopen(InstanceInfo.FromJson(updated));
            }
            catch (BackendException e)
            {
                _error.Text = s.Describe(e);
            }
        }

        private async void Save()
        {
            if (!int.TryParse((_memory.Text ?? string.Empty).Trim(), out var memory))
            {
                _error.Text = Strings.Current.MemoryNotANumber;
                return;
            }

            _save.IsEnabled = false;
            _error.Text = string.Empty;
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
                    var changes = new JObject
                    {
                        ["id"] = _instance.Id,
                        ["java_path"] = (_javaPath!.Text ?? string.Empty).Trim(),
                    };

                    // Between the shared folder and its own, the worlds come along.
                    if ((_instance.Folder == "shared" && folder == "own") || (_instance.Folder == "own" && folder == "shared"))
                    {
                        if (!await MoveWorlds(folder))
                        {
                            _save.IsEnabled = true;
                            return;
                        }
                    }
                    else
                    {
                        changes["folder"] = folder;
                    }

                    // The path box only counts when its option is chosen.
                    if (folder == "custom")
                    {
                        changes["custom_folder"] = (_customFolderPath!.Text ?? string.Empty).Trim();
                    }

                    await _backend.RequestAsync("instances.update", changes);
                }

                Close(true);
            }
            catch (BackendException e)
            {
                // Settings saved before an instance error stay saved; say what's left to fix.
                _error.Text = Strings.Current.Describe(e);
                _save.IsEnabled = true;
            }
        }

        // Copies the worlds into the new folder and saves it. False if the player backed out.
        private async Task<bool> MoveWorlds(string folder)
        {
            var instance = _instance!;
            var plan = await _backend.RequestAsync("instances.folder_plan", new { id = instance.Id, folder });
            var result = await FolderCopyDialog.Run(_backend, instance, plan, folder == "shared", (resolutions, operation, events) =>
                _backend.RequestAsync("instances.change_folder", new JObject
                {
                    ["id"] = instance.Id,
                    ["folder"] = folder,
                    ["resolutions"] = resolutions,
                    ["operation"] = operation,
                }, events), _progress);
            return result != null;
        }
    }
}
