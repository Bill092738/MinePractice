using Perspex;
using Perspex.Controls;
using Perspex.Controls.Primitives;
using Perspex.Media;
using Perspex.Styling;

namespace MinePractice
{
    /// <summary>
    /// The launcher's look: flat, light, one accent colour (in the spirit of
    /// Windows 8), and small helpers for building screens in code.
    /// </summary>
    internal static class Ui
    {
        public static readonly Brush Muted = SolidColorBrush.Parse("#727272");
        public static readonly Brush Accent = SolidColorBrush.Parse("#1976d2");
        public static readonly Brush Green = SolidColorBrush.Parse("#2e9e3e");
        public static readonly Brush Red = SolidColorBrush.Parse("#c62828");
        public static readonly Brush White = SolidColorBrush.Parse("#ffffff");

        /// <summary>Button styles, added after Perspex's default theme so they win.</summary>
        public static Styles Styles()
        {
            var flat = SolidColorBrush.Parse("#e3e3e3");
            var flatHover = SolidColorBrush.Parse("#c4c4c4");
            var accentHover = SolidColorBrush.Parse("#0d47a1");
            var accentPressed = SolidColorBrush.Parse("#1565c0");
            var danger = SolidColorBrush.Parse("#c62828");
            var dangerHover = SolidColorBrush.Parse("#8e0000");

            return new Styles
            {
                Style(x => x.OfType<Button>(), TemplatedControl.BackgroundProperty, flat, TemplatedControl.BorderBrushProperty, flat),
                Style(x => x.OfType<Button>().Class(":pointerover").Template().Name("border"), TemplatedControl.BorderBrushProperty, flatHover),
                Style(x => x.OfType<Button>().Class(":pointerover").Class(":pressed").Template().Name("border"), TemplatedControl.BackgroundProperty, flatHover),
                Style(x => x.OfType<Button>().Class("accent"), TemplatedControl.BackgroundProperty, Accent, TemplatedControl.BorderBrushProperty, Accent, TemplatedControl.ForegroundProperty, White),
                Style(x => x.OfType<Button>().Class("accent").Class(":pointerover").Template().Name("border"), TemplatedControl.BorderBrushProperty, accentHover),
                Style(x => x.OfType<Button>().Class("accent").Class(":pointerover").Class(":pressed").Template().Name("border"), TemplatedControl.BackgroundProperty, accentPressed),
                Style(x => x.OfType<Button>().Class("danger"), TemplatedControl.BackgroundProperty, danger, TemplatedControl.BorderBrushProperty, danger, TemplatedControl.ForegroundProperty, White),
                Style(x => x.OfType<Button>().Class("danger").Class(":pointerover").Template().Name("border"), TemplatedControl.BorderBrushProperty, dangerHover),
            };
        }

        private static Style Style(System.Func<Selector, Selector> selector, params object[] propertiesAndValues)
        {
            var setters = new Setter[propertiesAndValues.Length / 2];
            for (var i = 0; i < setters.Length; i++)
            {
                setters[i] = new Setter((PerspexProperty)propertiesAndValues[2 * i], propertiesAndValues[2 * i + 1]);
            }

            return new Style(selector) { Setters = setters };
        }

        public static Button Button(string text, string? style = null)
        {
            var button = new Button { Content = text, Padding = new Thickness(16, 6) };
            if (style != null)
            {
                button.Classes.Add(style);
            }

            return button;
        }

        /// <summary>A screen or section title.</summary>
        public static TextBlock Heading(string text, double size = 20) =>
            new TextBlock { Text = text, FontSize = size, FontWeight = FontWeight.Light, Foreground = Accent };

        /// <summary>A label above an input.</summary>
        public static TextBlock Label(string text) =>
            new TextBlock { Text = text, Margin = new Thickness(0, 12, 0, 4) };

        /// <summary>A muted line that explains something.</summary>
        public static TextBlock Hint(string text) =>
            new TextBlock { Text = text, Foreground = Muted, FontSize = 12, TextWrapping = TextWrapping.Wrap };

        public static T At<T>(T control, int row, int column = 0)
            where T : Control
        {
            Grid.SetRow(control, row);
            Grid.SetColumn(control, column);
            return control;
        }
    }
}
