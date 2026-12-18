using Perspex;
using Perspex.Controls;
using Perspex.Controls.Primitives;
using Perspex.Media;
using Perspex.Media.Imaging;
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
        public static readonly Brush Glyph = SolidColorBrush.Parse("#9e9e9e");

        /// <summary>
        /// A font that has Chinese. Text set in a Latin font with Chinese from a
        /// fallback font sits too low on its line. GTK (Pango) takes a list and
        /// uses the first installed font; DirectWrite takes one name.
        /// </summary>
        public static readonly string ChineseFont = System.Environment.OSVersion.Platform == System.PlatformID.Win32NT
            ? "Microsoft YaHei UI"
            : "Noto Sans CJK SC,Source Han Sans SC,WenQuanYi Micro Hei,Droid Sans Fallback,sans-serif";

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

                // Text that acts as a link: no box, the accent colour, an underline.
                Style(x => x.OfType<Button>().Class("link"), TemplatedControl.BackgroundProperty, White, TemplatedControl.BorderBrushProperty, White, TemplatedControl.BorderThicknessProperty, 0.0, TemplatedControl.ForegroundProperty, Accent),
                Style(x => x.OfType<Button>().Class("link").Class(":pointerover").Template().Name("border"), TemplatedControl.BackgroundProperty, flat),

                // The small boxed "文" in the corner, like the input-method indicator of Windows 8/10.
                Style(x => x.OfType<Button>().Class("glyph"), TemplatedControl.BackgroundProperty, White, TemplatedControl.BorderBrushProperty, White, TemplatedControl.BorderThicknessProperty, 0.0),
                Style(x => x.OfType<Button>().Class("glyph").Class(":pointerover").Template().Name("border"), TemplatedControl.BackgroundProperty, flat),
                Style(x => x.OfType<Button>().Class("glyph").Class(":pointerover").Class(":pressed").Template().Name("border"), TemplatedControl.BackgroundProperty, flatHover),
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

        /// <summary>
        /// Every dialog is 16:10, the main window's shape, like the dialogs of
        /// Windows Setup: a dialog with more to show gets wider, never taller
        /// than this.
        /// </summary>
        public const double DialogRatio = 1.6;

        /// <summary>The height of a dialog <paramref name="width"/> wide.</summary>
        public static double DialogHeight(double width) => System.Math.Round(width / DialogRatio);

        /// <summary>
        /// Lays out <paramref name="window"/> as a dialog
        /// <paramref name="width"/> wide and 16:10: <paramref name="body"/> at
        /// the top and <paramref name="footer"/> (see <see cref="Footer"/>) at
        /// the bottom, with the room between them left empty.
        /// </summary>
        /// <remarks>
        /// A body that scrolls fills the room instead (<paramref name="fills"/>):
        /// the window then has a fixed size. Otherwise it follows its content
        /// once, when shown (alpha2), and the content is at least 16:10 tall,
        /// so it only grows taller if text didn't fit; screenshots in both
        /// languages make sure none does. A dialog that is wider than usual
        /// for a while (Advanced options with a mods column) passes the
        /// <paramref name="height"/> of its usual width, so it only grows wider.
        /// </remarks>
        public static void Dialog(Window window, double width, Control body, Control footer, bool fills = false, double? height = null)
        {
            var size = new Size(width, height ?? DialogHeight(width));
            window.SetValue(TopLevel.ClientSizeProperty, size);
            window.SizeToContent = fills ? SizeToContent.Manual : SizeToContent.Height;
            footer.Margin = new Thickness(0, 16, 0, 0);
            window.Content = new Grid
            {
                Margin = DialogMargin,
                MinHeight = size.Height - DialogMargin.Top - DialogMargin.Bottom,
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls { body, At(footer, 1) },
            };
        }

        /// <summary>The space around a dialog's content.</summary>
        public static readonly Thickness DialogMargin = new Thickness(24, 20);

        /// <summary>
        /// The buttons at the bottom of a dialog, the Windows way: on the
        /// right, the main button first and Cancel or Close last; anything in
        /// <paramref name="left"/> (a button or a message) on the left.
        /// </summary>
        public static Control Footer(Control? left, params Button[] right)
        {
            // Margins, not Gap: alpha2's StackPanel leaves a gap after its last child too.
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = Perspex.Layout.VerticalAlignment.Center };
            foreach (var button in right)
            {
                button.Margin = new Thickness(buttons.Children.Count == 0 ? 0 : 8, 0, 0, 0);
                buttons.Children.Add(button);
            }

            var footer = new Grid
            {
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(1, GridUnitType.Star),
                    new ColumnDefinition(GridLength.Auto),
                },
                Children = new Controls { At(buttons, 0, 1) },
            };
            if (left != null)
            {
                left.VerticalAlignment = Perspex.Layout.VerticalAlignment.Center;
                left.HorizontalAlignment = Perspex.Layout.HorizontalAlignment.Left;
                footer.Children.Add(left);
            }

            return footer;
        }

        /// <summary>
        /// A button that looks like an underlined link. alpha2's text has no
        /// underline and there is no hyperlink control, so the line is drawn
        /// under the text.
        /// </summary>
        public static Button LinkButton(string text)
        {
            var label = new TextBlock { Text = text, Foreground = Accent };
            var button = new Button
            {
                Padding = new Thickness(2, 2),
                Content = new StackPanel
                {
                    Children = new Controls
                    {
                        label,
                        new Perspex.Controls.Shapes.Rectangle { Height = 1, Fill = Accent },
                    },
                },
            };
            button.Classes.Add("link");
            return button;
        }

        /// <summary>The language button: a small grey box with "文" in it.</summary>
        /// <remarks>
        /// The box is a Border sized by its text: alpha2 draws text lower than
        /// a fixed-size box expects, so a fixed box doesn't hold the glyph.
        /// </remarks>
        public static Button LanguageButton()
        {
            var button = new Button
            {
                Padding = new Thickness(2),
                VerticalAlignment = Perspex.Layout.VerticalAlignment.Center,
                Content = new Border
                {
                    Padding = new Thickness(3, 1),
                    BorderThickness = 1,
                    BorderBrush = Glyph,
                    Child = new TextBlock
                    {
                        Text = "文",
                        FontSize = 12,
                        FontFamily = ChineseFont,
                        Foreground = Glyph,
                        TextAlignment = TextAlignment.Center,
                    },
                },
            };
            button.Classes.Add("glyph");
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

        /// <summary>The logo's picture files; see packaging/icons/make-icons.sh.</summary>
        public static string LogoFile(int size) => System.IO.Path.Combine(
            System.AppDomain.CurrentDomain.BaseDirectory, "icons", $"minepractice-{size}.png");

        /// <summary>
        /// The logo, a blue tile <paramref name="size"/> pixels square. There
        /// has to be a picture of exactly that size, so it stays sharp.
        /// </summary>
        public static Control Logo(double size)
        {
            var logo = new Image
            {
                Width = size,
                Height = size,
                HorizontalAlignment = Perspex.Layout.HorizontalAlignment.Left,
                VerticalAlignment = Perspex.Layout.VerticalAlignment.Center,
            };
            try
            {
                logo.Source = new Bitmap(LogoFile((int)size));
            }
            catch (System.Exception e)
            {
                // The launcher works without its logo.
                System.Console.Error.WriteLine($"No logo: {e.Message}");
            }

            return logo;
        }

        // Tile colours of the Windows 8 start screen, for stand-in pictures.
        private static readonly string[] TileColors =
        {
            "#2d89ef", "#00a300", "#da532c", "#9f00a7", "#1e7145", "#b91d47", "#603cba", "#e3a21a",
        };

        /// <summary>
        /// The picture of a player's face, <paramref name="size"/> pixels
        /// square: the file at <paramref name="path"/>, or a Windows 8 style
        /// tile with the name's first letter when there is no picture (the
        /// default skin, no connection, or no mp-helper to draw it).
        /// </summary>
        public static Control Avatar(string name, string? path, double size)
        {
            if (path != null)
            {
                try
                {
                    return new Image
                    {
                        Source = new Bitmap(path),
                        Width = size,
                        Height = size,
                        HorizontalAlignment = Perspex.Layout.HorizontalAlignment.Left,
                        VerticalAlignment = Perspex.Layout.VerticalAlignment.Center,
                    };
                }
                catch (System.Exception e)
                {
                    // A damaged or missing file: show the stand-in.
                    System.Console.Error.WriteLine($"Could not show {path}: {e.Message}");
                }
            }

            var letter = name.Length > 0 ? char.ToUpperInvariant(name[0]).ToString() : "?";
            var hash = 0;
            foreach (var c in name)
            {
                hash = unchecked((hash * 31) + c);
            }

            return new Border
            {
                Width = size,
                Height = size,
                HorizontalAlignment = Perspex.Layout.HorizontalAlignment.Left,
                VerticalAlignment = Perspex.Layout.VerticalAlignment.Center,
                Background = SolidColorBrush.Parse(TileColors[(hash & 0x7fffffff) % TileColors.Length]),
                Child = new TextBlock
                {
                    Text = letter,
                    FontSize = size * 0.5,
                    FontWeight = FontWeight.Light,
                    Foreground = White,
                    TextAlignment = TextAlignment.Center,
                    VerticalAlignment = Perspex.Layout.VerticalAlignment.Center,
                },
            };
        }
    }
}
