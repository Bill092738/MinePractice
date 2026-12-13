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
    /// Java. Completes with true if something was saved.
    /// </summary>
    public sealed class AdvancedOptionsDialog : Window
    {
        // Fixed widths: alpha2 only wraps text that is given a finite width.
        private const double ColumnWidth = 400;

        private static readonly bool IsWindows = Environment.OSVersion.Platform == PlatformID.Win32NT;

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
            Title = "Advanced options";
            SetValue(ClientSizeProperty, new Size(ColumnWidth * 2 + 72, 560));

            var bmclapi = (string?)settings["download_source"] == "bmclapi";
            _mojang = new RadioButton { Content = "Mojang (recommended)", IsChecked = !bmclapi };
            _bmclapi = new RadioButton { Content = "BMCLAPI mirror: faster in mainland China", IsChecked = bmclapi };
            _memory = new TextBox { Text = ((int?)settings["memory_mb"] ?? 2048).ToString(), Width = 120, HorizontalAlignment = HorizontalAlignment.Left };
            _jvmArgs = new TextBox { Text = (string?)settings["jvm_args"] ?? string.Empty };

            var launcher = new StackPanel
            {
                Width = ColumnWidth,
                Children = new Controls
                {
                    Section("Downloads"),
                    new StackPanel { Gap = 4, Children = new Controls { _mojang, _bmclapi } },
                    Ui.Hint("Every file is checked against Mojang's checksums either way. If the mirror fails, Mojang is used."),

                    Section("Memory and Java arguments"),
                    Ui.Label("Memory for the game, in MB"),
                    _memory,
                    Ui.Label("Extra Java arguments"),
                    _jvmArgs,
                    Ui.Hint("For example: -XX:+UseG1GC. Applies to every instance."),
                },
            };

            var instancePanel = new StackPanel { Width = ColumnWidth, Margin = new Thickness(24, 0, 0, 0) };
            if (instance != null)
            {
                _sharedFolder = new RadioButton { Content = "Shared with your other instances (recommended)", IsChecked = instance.Folder == "shared" };
                _ownFolder = new RadioButton { Content = "Its own folder, kept apart from the others", IsChecked = instance.Folder == "own" };
                _customFolder = new RadioButton { Content = "A folder you choose:", IsChecked = instance.Folder == "custom" };
                _customFolderPath = new TextBox { Text = instance.CustomFolder ?? string.Empty, Margin = new Thickness(24, 0, 0, 0) };
                _javaPath = new TextBox { Text = instance.JavaPath ?? string.Empty };

                instancePanel.Children.AddRange(new Control[]
                {
                    Section($"This instance: {instance.Name}"),
                    Ui.Label("Game folder (worlds, options, resource packs)"),
                    new StackPanel { Gap = 4, Children = new Controls { _sharedFolder, _ownFolder, _customFolder, _customFolderPath } },
                    Ui.Hint((IsWindows ? @"For example: D:\Minecraft" : "For example: /home/you/minecraft")
                            + $". Now in use: {instance.GameDir}. Changing this moves no files; a folder of its own starts empty."),
                    Ui.Label("Java"),
                    _javaPath,
                    Ui.Hint("Leave empty and the launcher picks and downloads the right Java. For example: "
                            + (IsWindows ? @"C:\Program Files\Java\jdk-21\bin\javaw.exe" : "/usr/lib/jvm/java-21-openjdk/bin/java")),
                });
            }

            _error = new TextBlock { Foreground = Ui.Red, TextWrapping = TextWrapping.Wrap, Width = ColumnWidth * 2 + 24 };
            _save = Ui.Button("Save", "accent");
            _save.Click += (s, e) => Save();
            var cancel = Ui.Button("Cancel");
            cancel.Click += (s, e) => Close();

            Content = new StackPanel
            {
                Margin = new Thickness(24, 20),
                Children = new Controls
                {
                    Ui.Heading("Advanced options"),
                    Ui.Hint("You don't need to change anything here to play."),
                    new StackPanel { Orientation = Orientation.Horizontal, Children = new Controls { launcher, instancePanel } },
                    new Decorator { Child = _error, Margin = new Thickness(0, 16, 0, 0) },
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Gap = 8,
                        Margin = new Thickness(0, 12, 0, 0),
                        Children = new Controls { cancel, _save },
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
                _error.Text = "Memory must be a whole number of MB, for example 4096.";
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
                _error.Text = e.Message;
                _save.IsEnabled = true;
            }
        }
    }
}
