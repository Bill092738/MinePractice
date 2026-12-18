using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Templates;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// "More versions": every version of every mod loader in one list, for a
    /// player who needs a specific older one. The backend sends the list in
    /// its final order (the loaders take turns, newest first), so this only
    /// shows it. Completes with the chosen version, or null.
    /// </summary>
    public sealed class LoaderVersionsDialog : Window
    {
        private readonly ListBox _list;
        private readonly TextBlock _status;

        private LoaderVersionsDialog(IReadOnlyList<LoaderBuild> builds)
        {
            var s = Strings.Current;
            Title = s.AllLoaderVersions;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(560, 560));

            _list = new ListBox
            {
                Margin = new Thickness(0, 12, 0, 8),
                Items = builds,
                DataTemplates = new DataTemplates { new DataTemplate<LoaderBuild>(Row) },
                SelectedItem = builds.FirstOrDefault(),
            };
            _status = Ui.Hint(string.Empty);
            _status.Foreground = Ui.Red;
            _status.Width = 512; // alpha2 only wraps text that is given a finite width

            var install = Ui.Button(s.Install, "accent");
            install.Click += (sender, e) =>
            {
                if (_list.SelectedItem is LoaderBuild build)
                {
                    Close(build);
                }
                else
                {
                    _status.Text = s.PickLoaderVersionFirst;
                }
            };
            var cancel = Ui.Button(s.Cancel);
            cancel.Click += (sender, e) => Close();

            var hint = Ui.Hint(s.AllLoaderVersionsHint);
            hint.Width = 512;
            Content = new Grid
            {
                Margin = new Thickness(24, 20),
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
                    Ui.Heading(s.AllLoaderVersions),
                    Ui.At(hint, 1),
                    Ui.At(_list, 2),
                    Ui.At(_status, 3),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Gap = 8,
                        Margin = new Thickness(0, 8, 0, 0),
                        Children = new Controls { cancel, install },
                    }, 4),
                },
            };
        }

        /// <summary>Shows <paramref name="all"/>, the "all" list of "loaders.list".</summary>
        public static Task<LoaderBuild?> Run(JToken all) =>
            new LoaderVersionsDialog(all.Select(LoaderBuild.FromJson).ToList()).ShowDialog<LoaderBuild?>();

        // Like the version list of a new instance: name, version, number, "beta".
        private static Control Row(LoaderBuild build) => new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Gap = 12,
            Children = new Controls
            {
                new TextBlock { Text = build.Name, FontSize = 15, Width = 90 },
                new TextBlock { Text = build.Version, FontSize = 15, Width = 220 },
                new TextBlock { Text = "#" + build.Rank, Foreground = Ui.Muted, Width = 50, VerticalAlignment = VerticalAlignment.Center },
                new TextBlock { Text = build.Stable ? string.Empty : Strings.Current.Beta, Foreground = Ui.Accent, VerticalAlignment = VerticalAlignment.Center },
            },
        };

        /// <summary>One loader version, as "loaders.list" lists it in "all".</summary>
        public sealed class LoaderBuild
        {
            private LoaderBuild(string type, string name, string version, bool stable, int rank)
            {
                Type = type;
                Name = name;
                Version = version;
                Stable = stable;
                Rank = rank;
            }

            public string Type { get; }

            public string Name { get; }

            public string Version { get; }

            public bool Stable { get; }

            /// <summary>Its place in its own loader's list: 1 for the newest.</summary>
            public int Rank { get; }

            public static LoaderBuild FromJson(JToken data) => new LoaderBuild(
                (string?)data["type"] ?? string.Empty,
                (string?)data["name"] ?? string.Empty,
                (string?)data["version"] ?? string.Empty,
                (bool?)data["stable"] ?? true,
                (int?)data["rank"] ?? 0);
        }
    }
}
