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
    public sealed class AdvancedOptionsDialog : Window
    {
        // Fixed widths: alpha2 only wraps text that is given a finite width.
        private const double ColumnWidth = 400;

        private readonly BackendClient _backend;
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
        private readonly TextBlock _error;
        private readonly Button _save;

        private AdvancedOptionsDialog(BackendClient backend, JToken settings, InstanceInfo? instance)
        {
            _backend = backend;
            _instance = instance;
            var s = Strings.Current;
            Title = s.AdvancedOptions;
            FontFamily = s.FontFamily;
            // The height follows the content: Chinese text needs taller lines.
            SetValue(ClientSizeProperty, new Size(ColumnWidth * 2 + 72, 560));
            SizeToContent = SizeToContent.Height;

            var bmclapi = (string?)settings["download_source"] == "bmclapi";
            _mojang = new RadioButton { Content = s.MojangRecommended, IsChecked = !bmclapi };
            _bmclapi = new RadioButton { Content = s.BmclapiMirror, IsChecked = bmclapi };
            _memory = new TextBox { Text = ((int?)settings["memory_mb"] ?? 2048).ToString(), Width = 120, HorizontalAlignment = HorizontalAlignment.Left };
            _jvmArgs = new TextBox { Text = (string?)settings["jvm_args"] ?? string.Empty };

            var launcher = new StackPanel
            {
                Width = ColumnWidth,
                Children = new Controls
                {
                    Section(s.Downloads),
                    new StackPanel { Gap = 4, Children = new Controls { _mojang, _bmclapi } },
                    Ui.Hint(s.ChecksumHint),

                    Section(s.MemoryAndJavaArguments),
                    Ui.Label(s.MemoryInMb),
                    _memory,
                    Ui.Label(s.ExtraJavaArguments),
                    _jvmArgs,
                    Ui.Hint(s.JavaArgumentsHint),
                },
            };

            var instancePanel = new StackPanel { Width = ColumnWidth, Margin = new Thickness(24, 0, 0, 0) };
            if (instance != null)
            {
                _sharedFolder = new RadioButton { Content = s.FolderShared, IsChecked = instance.Folder == "shared" };
                _ownFolder = new RadioButton { Content = s.FolderOwn, IsChecked = instance.Folder == "own" };
                _customFolder = new RadioButton { Content = s.FolderCustom, IsChecked = instance.Folder == "custom" };
                _customFolderPath = new TextBox { Text = instance.CustomFolder ?? string.Empty, Margin = new Thickness(24, 0, 0, 0) };
                _javaPath = new TextBox { Text = instance.JavaPath ?? string.Empty };

                instancePanel.Children.AddRange(new Control[]
                {
                    Section(s.ThisInstance(instance.Name)),
                    Ui.Label(s.GameFolder),
                    new StackPanel { Gap = 4, Children = new Controls { _sharedFolder, _ownFolder, _customFolder, _customFolderPath } },
                    Ui.Hint(s.FolderHint(instance.GameDir)),
                    Ui.Label(s.Java),
                    _javaPath,
                    Ui.Hint(s.JavaHint),
                });
            }

            _error = new TextBlock { Foreground = Ui.Red, TextWrapping = TextWrapping.Wrap, Width = ColumnWidth * 2 + 24 };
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
                    new StackPanel { Orientation = Orientation.Horizontal, Children = new Controls { launcher, instancePanel } },
                    new Decorator { Child = _error, Margin = new Thickness(0, 16, 0, 0) },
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
        /// Completes with true if something was saved.
        /// </summary>
        public static async Task<bool> Run(BackendClient backend, InstanceInfo? instance)
        {
            var settings = await backend.RequestAsync("settings.get");
            var result = await new AdvancedOptionsDialog(backend, settings, instance).ShowDialog<object?>();
            return result is bool saved && saved;
        }

        private static TextBlock Section(string text)
        {
            var heading = Ui.Heading(text, 16);
            heading.Margin = new Thickness(0, 20, 0, 4);
            return heading;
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
                    var folder = _customFolder!.IsChecked ? "custom" : _ownFolder!.IsChecked ? "own" : "shared";
                    var changes = new JObject
                    {
                        ["id"] = _instance.Id,
                        ["folder"] = folder,
                        ["java_path"] = (_javaPath!.Text ?? string.Empty).Trim(),
                    };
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
    }
}
