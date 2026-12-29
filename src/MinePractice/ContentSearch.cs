using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Templates;

namespace MinePractice
{
    /// <summary>
    /// A search box with Modrinth's results under it, for the modpack and mod
    /// dialogs. It searches a moment after the player stops typing; an empty
    /// box lists the most downloaded.
    /// </summary>
    internal sealed class ContentSearch
    {
        private static readonly TimeSpan TypingPause = TimeSpan.FromMilliseconds(300);

        private readonly BackendClient _backend;
        private readonly string _type;
        private readonly string? _instance;
        private readonly TextBox _query = new TextBox();
        private readonly ListBox _results;
        private readonly Action<string, bool> _say;
        private int _latest;
        private bool _closed;

        /// <param name="type">"mod" or "modpack".</param>
        /// <param name="instance">The instance the results have to fit, or null.</param>
        /// <param name="say">Shows a message; true for an error.</param>
        public ContentSearch(BackendClient backend, string type, string? instance, double width, Action<string, bool> say)
        {
            _backend = backend;
            _type = type;
            _instance = instance;
            _say = say;
            _results = new ListBox
            {
                Margin = new Thickness(0, 8),
                DataTemplates = new DataTemplates { new DataTemplate<Project>(p => Row(p, width - 40)) },
            };
            View = new Grid
            {
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                },
                Children = new Controls { _query, Ui.At(_results, 1) },
            };
        }

        public Control View { get; }

        public Project? Selected => _results.SelectedItem as Project;

        /// <summary>Starts listening, which also runs the first search.</summary>
        public void Start() => _query.GetObservable(TextBox.TextProperty).Subscribe(text => Search(text ?? string.Empty));

        /// <summary>The window closed: answers still on their way are ignored.</summary>
        public void Stop() => _closed = true;

        public void SetEnabled(bool enabled)
        {
            _query.IsEnabled = enabled;
            _results.IsEnabled = enabled;
        }

        /// <summary>Searches again, to show what is installed now; <paramref name="message"/> stays on screen.</summary>
        public void Refresh(string message) => Search(_query.Text ?? string.Empty, message);

        private async void Search(string text, string? message = null)
        {
            var mine = ++_latest;
            await Task.Delay(text.Length == 0 ? TimeSpan.Zero : TypingPause);
            if (mine != _latest || _closed)
            {
                return;
            }

            _say(message ?? Strings.Current.Searching, false);
            try
            {
                var request = new JObject { ["type"] = _type, ["query"] = text, ["limit"] = 30 };
                if (_instance != null)
                {
                    request["instance"] = _instance;
                }

                var answer = await _backend.RequestAsync("content.search", request);
                if (mine != _latest || _closed)
                {
                    return;
                }

                var projects = answer["results"]!.Select(Project.FromJson).ToList();
                _results.Items = projects;
                _results.SelectedItem = projects.FirstOrDefault();
                _say(message ?? (projects.Count == 0 ? Strings.Current.NothingFound : string.Empty), false);
            }
            catch (BackendException e)
            {
                if (mine == _latest && !_closed)
                {
                    _say(Strings.Current.CouldNotSearch(Strings.Current.Describe(e)), true);
                }
            }
        }

        private static Control Row(Project project, double width)
        {
            var title = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Gap = 12,
                Children = new Controls
                {
                    new TextBlock { Text = project.Title, FontSize = 15 },
                    new TextBlock { Text = Strings.Current.ByAuthor(project.Author, project.Downloads), Foreground = Ui.Muted },
                },
            };
            if (project.Installed)
            {
                title.Children.Add(new TextBlock { Text = Strings.Current.Installed, Foreground = Ui.Green });
            }

            var summary = Ui.Hint(Shorten(project.Summary));
            summary.Width = width;
            return new StackPanel { Margin = new Thickness(0, 2, 0, 6), Children = new Controls { title, summary } };
        }

        // One or two lines each, so the list stays easy to scan.
        private static string Shorten(string text) => text.Length <= 160 ? text : text.Substring(0, 159).TrimEnd() + "…";

        /// <summary>One result of "content.search".</summary>
        public sealed class Project
        {
            private Project(string id, string title, string summary, string author, long downloads, bool installed)
            {
                Id = id;
                Title = title;
                Summary = summary;
                Author = author;
                Downloads = downloads;
                Installed = installed;
            }

            public string Id { get; }

            public string Title { get; }

            public string Summary { get; }

            public string Author { get; }

            public long Downloads { get; }

            public bool Installed { get; }

            public static Project FromJson(JToken data) => new Project(
                (string)data["project"]!,
                (string?)data["title"] ?? (string)data["project"]!,
                ((string?)data["summary"] ?? string.Empty).Replace('\n', ' '),
                (string?)data["author"] ?? string.Empty,
                (long?)data["downloads"] ?? 0,
                (bool?)data["installed"] ?? false);
        }
    }
}
