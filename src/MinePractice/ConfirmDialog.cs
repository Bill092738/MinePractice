using System.Threading.Tasks;
using Perspex;
using Perspex.Controls;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Asks a yes/no question in a small modal window. Closing the window
    /// counts as "no". <see cref="Tell"/> shows a message with only OK.
    /// </summary>
    public sealed class ConfirmDialog : Window
    {
        private const double TextWidth = 432;

        private ConfirmDialog(string title, string message, string confirm, string style, bool canCancel)
        {
            Title = title;
            FontFamily = Strings.Current.FontFamily;
            var yes = Ui.Button(confirm, style);
            yes.Click += (s, e) => Close(true);
            var no = Ui.Button(Strings.Current.Cancel);
            no.Click += (s, e) => Close();
            var footer = canCancel ? Ui.Footer(null, yes, no) : Ui.Footer(null, yes);

            var body = new StackPanel
            {
                Children = new Controls
                {
                    Fit(Ui.Heading(title)),
                    Fit(new TextBlock { Text = message, Margin = new Thickness(0, 12, 0, 0) }),
                },
            };
            Ui.Dialog(this, TextWidth + 48, body, footer);
        }

        // A width, so that long text is measured with all its lines.
        private static TextBlock Fit(TextBlock text)
        {
            text.Width = TextWidth;
            text.TextWrapping = TextWrapping.Wrap;
            return text;
        }

        /// <summary>Completes with true if the player confirmed.</summary>
        public static async Task<bool> Ask(string title, string message, string confirm, string style = "accent")
        {
            var result = await new ConfirmDialog(title, message, confirm, style, true).ShowDialog<object?>();
            return result is bool yes && yes;
        }

        /// <summary>
        /// Says something went wrong, like a Windows message box, with only
        /// an OK button. Completes when it is closed.
        /// </summary>
        public static Task Tell(string title, string message) =>
            new ConfirmDialog(title, message, Strings.Current.Ok, "accent", false).ShowDialog<object?>();
    }
}
