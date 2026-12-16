using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using Perspex;
using Perspex.Controls;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// About the launcher, from Advanced options: its version, who makes it,
    /// where the project lives and its license. The license text is the
    /// repository's LICENSE, built into the program.
    /// </summary>
    public sealed class AboutDialog : Window
    {
        private const double ColumnWidth = 570;
        private const double LogoSize = 96;
        private const string Author = "Bill Zhao";
        private const string AuthorUrl = "https://github.com/Bill092738";
        private const string ProjectUrl = "https://github.com/Bill092738/MinePractice";
        private const string ThirdPartyUrl = ProjectUrl + "/blob/main/THIRD-PARTY-NOTICES.md";

        private readonly BackendClient _backend;
        private readonly TextBlock _note;

        private AboutDialog(BackendClient backend)
        {
            _backend = backend;
            var s = Strings.Current;
            Title = s.About;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(ColumnWidth + 48, 600));
            SizeToContent = SizeToContent.Height;

            var header = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Gap = 20,
                Children = new Controls
                {
                    Ui.Logo(LogoSize),
                    new StackPanel
                    {
                        VerticalAlignment = VerticalAlignment.Center,
                        Children = new Controls
                        {
                            Ui.Heading("MinePractice", 26),
                            new TextBlock { Text = s.LauncherVersion(Version) },
                            // Alpha2's StackPanel has a gap after its last child too.
                            Hint(s.AboutTagline, ColumnWidth - LogoSize - 40),
                        },
                    },
                },
            };

            var license = new TextBlock
            {
                Text = LicenseText(),
                FontSize = 11,
                TextWrapping = TextWrapping.Wrap,
                Width = ColumnWidth - 24,
            };

            // Says why a link can't be opened, when one can't. Alpha2 doesn't grow
            // a window for new content, so there is room for that from the start.
            _note = Hint(s.NotAnOfficialProduct, ColumnWidth);
            _note.Height = 100;
            _note.Margin = new Thickness(0, 12, 0, 0);

            var thirdParty = Ui.Button(s.ThirdPartyLicenses);
            thirdParty.Click += (sender, e) => Open(ThirdPartyUrl);
            var close = Ui.Button(s.Close);
            close.Click += (sender, e) => Close();

            Content = new StackPanel
            {
                Margin = new Thickness(24, 20),
                Children = new Controls
                {
                    header,
                    Section(s.MadeBy),
                    LinkRow(Author, AuthorUrl, s.OpenAuthorPage),
                    Section(s.ProjectAddress),
                    LinkRow(null, ProjectUrl, s.OpenProjectPage),
                    Section(s.License),
                    Hint(s.LicenseHint, ColumnWidth),
                    new ScrollViewer
                    {
                        Content = license,
                        CanScrollHorizontally = false,
                        Height = 130,
                        Margin = new Thickness(0, 8, 0, 0),
                    },
                    _note,
                    new Grid
                    {
                        ColumnDefinitions = new ColumnDefinitions
                        {
                            new ColumnDefinition(GridLength.Auto),
                            new ColumnDefinition(1, GridUnitType.Star),
                            new ColumnDefinition(GridLength.Auto),
                        },
                        Children = new Controls { thirdParty, Ui.At(close, 0, 2) },
                    },
                },
            };
        }

        /// <summary>The launcher's version, such as "0.4.2".</summary>
        private static string Version => typeof(AboutDialog).Assembly.GetName().Version.ToString(3);

        /// <summary>Completes when the dialog is closed.</summary>
        public static Task Run(BackendClient backend) => new AboutDialog(backend).ShowDialog();

        private static TextBlock Section(string text)
        {
            var heading = Ui.Heading(text, 16);
            heading.Margin = new Thickness(0, 16, 0, 4);
            return heading;
        }

        private static TextBlock Hint(string text, double width)
        {
            var hint = Ui.Hint(text);
            hint.Width = width;
            return hint;
        }

        // LICENSE has its lines broken at 78 characters; the dialog wraps them itself.
        private static string LicenseText()
        {
            using (var stream = typeof(AboutDialog).Assembly.GetManifestResourceStream("LICENSE")!)
            using (var reader = new StreamReader(stream))
            {
                var paragraphs = reader.ReadToEnd().Replace("\r\n", "\n").Trim()
                    .Split(new[] { "\n\n" }, StringSplitOptions.RemoveEmptyEntries);
                return string.Join("\n\n", paragraphs.Select(p => p.Replace('\n', ' ')));
            }
        }

        // A name, if any, over its address, and a button that opens it.
        private Control LinkRow(string? name, string url, string openText)
        {
            var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            if (name != null)
            {
                text.Children.Add(new TextBlock { Text = name, FontSize = 15 });
            }

            text.Children.Add(new TextBlock { Text = url, Foreground = Ui.Muted, FontSize = 12 });

            var open = Ui.Button(openText);
            open.VerticalAlignment = VerticalAlignment.Center;
            open.Click += (sender, e) => Open(url);
            return new Grid
            {
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(1, GridUnitType.Star),
                    new ColumnDefinition(GridLength.Auto),
                },
                Children = new Controls { text, Ui.At(open, 0, 1) },
            };
        }

        private async void Open(string url)
        {
            try
            {
                await _backend.RequestAsync("browser.open", new { url });
                _note.Text = Strings.Current.NotAnOfficialProduct;
                _note.Foreground = Ui.Muted;
            }
            catch (BackendException e)
            {
                _note.Text = Strings.Current.Describe(e);
                _note.Foreground = Ui.Red;
            }
        }
    }
}
