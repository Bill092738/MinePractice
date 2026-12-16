using System;
using System.Collections.Generic;
using System.Linq;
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
    /// The "More features" menu: things nobody needs to play, kept off the
    /// main window. Each entry opens a dialog of its own. The backend says
    /// which features work here (some need mp-helper, which may be missing);
    /// the others are shown greyed out, with the reason. Completes with the
    /// chosen feature, or null.
    /// </summary>
    /// <remarks>
    /// To add a feature: add it to <see cref="All"/>, give it a dialog and its
    /// strings, and, if it may be unavailable, report it in the backend's
    /// "features.list".
    /// </remarks>
    public sealed class MoreFeaturesDialog : Window
    {
        private const double RowWidth = 480;

        private static readonly Feature[] All =
        {
            new Feature(
                "server_status",
                s => s.ServerStatus,
                s => s.ServerStatusDescription,
                (backend, instance) => ServerStatusDialog.Run(backend, instance)),
            new Feature(
                "accounts",
                s => s.Accounts,
                s => s.AccountsDescription,
                (backend, instance) => AccountsDialog.Run(backend)),
        };

        private MoreFeaturesDialog(IReadOnlyDictionary<string, JToken> availability)
        {
            var s = Strings.Current;
            Title = s.MoreFeatures;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(RowWidth + 48, 300));
            SizeToContent = SizeToContent.Height;

            var entries = new StackPanel { Gap = 8, Margin = new Thickness(0, 16, 0, 0) };
            foreach (var feature in All)
            {
                entries.Children.Add(Entry(feature, availability.TryGetValue(feature.Id, out var state) ? state : null));
            }

            var close = Ui.Button(s.Close);
            close.Click += (sender, e) => Close();

            Content = new StackPanel
            {
                Margin = new Thickness(24, 20),
                Children = new Controls
                {
                    Ui.Heading(s.MoreFeatures),
                    Ui.Hint(s.MoreFeaturesHint),
                    entries,
                    new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Margin = new Thickness(0, 16, 0, 0),
                        Children = new Controls { close },
                    },
                },
            };
        }

        /// <summary>
        /// Shows the menu. Completes with the chosen feature, which the caller
        /// opens, or null.
        /// </summary>
        public static async Task<Feature?> Run(BackendClient backend)
        {
            var result = await backend.RequestAsync("features.list");
            var availability = (result["features"] ?? new JArray())
                .Where(f => f["id"] != null)
                .ToDictionary(f => (string)f["id"]!, f => f);
            return await new MoreFeaturesDialog(availability).ShowDialog<Feature?>();
        }

        // A feature the backend doesn't mention needs nothing special, so it is available.
        private Control Entry(Feature feature, JToken? state)
        {
            var s = Strings.Current;
            var available = state == null || (bool?)state["available"] != false;
            var text = new StackPanel
            {
                Margin = new Thickness(4, 2),
                Children = new Controls
                {
                    new TextBlock { Text = feature.Title(s), FontSize = 16 },
                    new TextBlock
                    {
                        Text = feature.Description(s),
                        Foreground = Ui.Muted,
                        FontSize = 12,
                        TextWrapping = TextWrapping.Wrap,
                        Width = RowWidth - 40,
                    },
                },
            };
            if (!available)
            {
                text.Children.Add(new TextBlock
                {
                    Text = s.FeatureUnavailable((string?)state!["reason"] ?? s.Unknown),
                    Foreground = Ui.Red,
                    FontSize = 12,
                    TextWrapping = TextWrapping.Wrap,
                    Width = RowWidth - 40,
                    Margin = new Thickness(0, 4, 0, 0),
                });
            }

            var entry = new Button
            {
                Content = text,
                Padding = new Thickness(12, 8),
                HorizontalAlignment = HorizontalAlignment.Stretch,
                HorizontalContentAlignment = HorizontalAlignment.Left,
                IsEnabled = available,
            };
            entry.Click += (sender, e) => Close(feature);
            return entry;
        }

        /// <summary>One entry of the menu.</summary>
        public sealed class Feature
        {
            public Feature(string id, Func<Strings, string> title, Func<Strings, string> description,
                Func<BackendClient, InstanceInfo?, Task> open)
            {
                Id = id;
                Title = title;
                Description = description;
                Open = open;
            }

            /// <summary>Its id in the backend's "features.list".</summary>
            public string Id { get; }

            public Func<Strings, string> Title { get; }

            public Func<Strings, string> Description { get; }

            /// <summary>Opens the feature's dialog for the selected instance, if any.</summary>
            public Func<BackendClient, InstanceInfo?, Task> Open { get; }
        }
    }
}
