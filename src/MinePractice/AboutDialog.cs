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
        // Who and where on the left, the license on the right: two columns
        // keep the dialog 16:10.
        private const double ColumnWidth = 400;
        private const double ColumnGap = 24;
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
                            Hint(s.AboutTagline, ColumnWidth - LogoSize - 20),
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
            _note.Height = 80;
            _note.Margin = new Thickness(0, 12, 0, 0);

            var thirdParty = Ui.Button(s.ThirdPartyLicenses);
            thirdParty.Click += (sender, e) => Open(ThirdPartyUrl);
            var close = Ui.Button(s.Close);
            close.Click += (sender, e) => Close();

            var who = new StackPanel
            {
                Width = ColumnWidth,
                Children = new Controls
                {
                    header,
                    Section(s.MadeBy),
                    LinkRow(Author, AuthorUrl, s.OpenAuthorPage),
                    Section(s.ProjectAddress),
                    LinkRow(null, ProjectUrl, s.OpenProjectPage),
                    _note,
                },
            };
            var licenseSection = Section(s.License);
            licenseSection.Margin = new Thickness(0, 0, 0, 4);
            var terms = new Grid
            {
                Width = ColumnWidth,
                Margin = new Thickness(ColumnGap, 0, 0, 0),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                },
                Children = new Controls
                {
                    licenseSection,
                    Ui.At(Hint(s.LicenseHint, ColumnWidth), 1),
                    Ui.At(new ScrollViewer
                    {
                        Content = license,
                        CanScrollHorizontally = false,
                        Margin = new Thickness(0, 8, 0, 0),
                    }, 2),
                },
            };
            var body = new Grid
            {
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(GridLength.Auto),
                    new ColumnDefinition(GridLength.Auto),
                },
                Children = new Controls { who, Ui.At(terms, 0, 1) },
            };
            Ui.Dialog(this, ColumnWidth * 2 + ColumnGap + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(thirdParty, close), fills: true);
        }

        /// <summary>The launcher's version, such as "0.5.1".</summary>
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

        // A name, if any, over its address, and under them a button that opens it.
        private Control LinkRow(string? name, string url, string openText)
        {
            var row = new StackPanel();
            if (name != null)
            {
                row.Children.Add(new TextBlock { Text = name, FontSize = 15 });
            }

            row.Children.Add(new TextBlock { Text = url, Foreground = Ui.Muted, FontSize = 12 });
            var open = Ui.Button(openText);
            open.HorizontalAlignment = HorizontalAlignment.Left;
            open.Margin = new Thickness(0, 6, 0, 0);
            open.Click += (sender, e) => Open(url);
            row.Children.Add(open);
            return row;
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
