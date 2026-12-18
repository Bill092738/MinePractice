using System.Threading.Tasks;
using Perspex;
using Perspex.Controls;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Asks a yes/no question in a small modal window. Closing the window
    /// counts as "no".
    /// </summary>
    public sealed class ConfirmDialog : Window
    {
        private ConfirmDialog(string title, string message, string confirm, string style)
        {
            Title = title;
            FontFamily = Strings.Current.FontFamily;
            SetValue(ClientSizeProperty, new Size(460, 200));
            SizeToContent = SizeToContent.Height;

            var yes = Ui.Button(confirm, style);
            yes.Click += (s, e) => Close(true);
            var no = Ui.Button(Strings.Current.Cancel);
            no.Click += (s, e) => Close();

            Content = new Grid
            {
                Margin = new Thickness(24, 20),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    Fit(Ui.Heading(title)),
                    Ui.At(Fit(new TextBlock { Text = message, Margin = new Thickness(0, 12) }), 1),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Gap = 8,
                        Margin = new Thickness(0, 12, 0, 0),
                        Children = new Controls { no, yes },
                    }, 2),
                },
            };
        }

        // A width, so that long text is measured with all its lines.
        private static TextBlock Fit(TextBlock text)
        {
            text.Width = 412;
            text.TextWrapping = TextWrapping.Wrap;
            return text;
        }

        /// <summary>Completes with true if the player confirmed.</summary>
        public static async Task<bool> Ask(string title, string message, string confirm, string style = "accent")
        {
            var result = await new ConfirmDialog(title, message, confirm, style).ShowDialog<object?>();
            return result is bool yes && yes;
        }
    }
}
