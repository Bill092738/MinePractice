using System.Threading.Tasks;
using Perspex;
using Perspex.Controls;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Picks the UI's language. Each choice is written in its own language, so
    /// anyone can find theirs. Completes with the chosen language, or null if
    /// cancelled.
    /// </summary>
    public sealed class LanguageDialog : Window
    {
        private LanguageDialog()
        {
            var s = Strings.Current;
            Title = s.Language;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(360, 240));
            SizeToContent = SizeToContent.Height;

            var english = new RadioButton { Content = "English", IsChecked = s == Strings.English };
            var chinese = new RadioButton { Content = "简体中文", IsChecked = s == Strings.Chinese };

            var ok = Ui.Button(s.Ok, "accent");
            ok.Click += (sender, e) => Close(chinese.IsChecked ? Strings.Chinese : Strings.English);
            var cancel = Ui.Button(s.Cancel);
            cancel.Click += (sender, e) => Close();

            Content = new Grid
            {
                Margin = new Thickness(24, 20),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    Ui.Heading(s.Language),
                    Ui.At(Ui.Hint(s.LanguageHint), 1),
                    Ui.At(new StackPanel
                    {
                        Gap = 8,
                        Margin = new Thickness(0, 16, 0, 0),
                        Children = new Controls { english, chinese },
                    }, 2),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Gap = 8,
                        Children = new Controls { cancel, ok },
                    }, 3),
                },
            };
        }

        /// <summary>Completes with the chosen language, or null if cancelled.</summary>
        public static Task<Strings?> Run() => new LanguageDialog().ShowDialog<Strings?>();
    }
}
