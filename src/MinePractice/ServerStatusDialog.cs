using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Input;
using Perspex.Interactivity;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Shows whether multiplayer servers are online, with their players,
    /// version and message of the day, like the game's Multiplayer screen.
    /// The servers come from the selected instance's multiplayer list (the
    /// game's servers.dat), plus any address the player types here. Typed
    /// addresses are only kept while the dialog is open. Pinging is done by
    /// mp-helper, through the backend ("servers.list", "server.ping").
    /// </summary>
    public sealed class ServerStatusDialog : Window
    {
        // Fixed widths: alpha2 only wraps text that is given a finite width.
        private const double NameWidth = 230;
        private const double StatusWidth = 410;

        // At most this many pings at once; each one can take seconds.
        private const int ParallelPings = 8;

        private readonly BackendClient _backend;
        private readonly InstanceInfo? _instance;
        private readonly TextBox _address;
        private readonly Button _check;
        private readonly Button _refresh;
        private readonly StackPanel _rows;
        private readonly ScrollViewer _scroller;
        private readonly TextBlock _message;
        private readonly List<Row> _servers = new List<Row>();
        private readonly SemaphoreSlim _pings = new SemaphoreSlim(ParallelPings);

        // Bumped by Refresh, so answers to pings from before it are dropped.
        private int _generation;

        private ServerStatusDialog(BackendClient backend, InstanceInfo? instance)
        {
            _backend = backend;
            _instance = instance;
            var s = Strings.Current;
            Title = s.ServerStatus;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(NameWidth + StatusWidth + 80, 600));

            _address = new TextBox();
            // TextBox marks every key it sees as handled, Enter included, so
            // listen for handled events too.
            _address.AddHandler(
                InputElement.KeyDownEvent,
                (object? sender, KeyEventArgs e) =>
                {
                    if (e.Key == Key.Enter)
                    {
                        CheckTyped();
                    }
                },
                RoutingStrategies.Direct | RoutingStrategies.Bubble,
                handledEventsToo: true);
            _check = Ui.Button(s.Check, "accent");
            _check.Margin = new Thickness(8, 0, 0, 0);
            _check.Click += (sender, e) => CheckTyped();

            _rows = new StackPanel { Gap = 4 };
            _scroller = new ScrollViewer { Content = _rows, CanScrollHorizontally = false };
            _message = Ui.Hint(string.Empty);
            _message.Width = NameWidth + StatusWidth + 32;

            _refresh = Ui.Button(s.Refresh);
            _refresh.Click += (sender, e) => Refresh();
            var close = Ui.Button(s.Close);
            close.Click += (sender, e) => Close();

            var hint = Ui.Hint(instance == null ? s.ServerStatusHintNoInstance : s.ServerStatusHint(instance.Name));
            hint.Width = NameWidth + StatusWidth + 32;

            Content = new Grid
            {
                Margin = new Thickness(24, 20),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    Ui.Heading(s.ServerStatus),
                    Ui.At(hint, 1),
                    Ui.At(Ui.Label(s.ServerAddress), 2),
                    Ui.At(new Grid
                    {
                        ColumnDefinitions = new ColumnDefinitions
                        {
                            new ColumnDefinition(1, GridUnitType.Star),
                            new ColumnDefinition(GridLength.Auto),
                        },
                        Children = new Controls { _address, Ui.At(_check, 0, 1) },
                    }, 3),
                    Ui.At(new Decorator { Child = _message, Margin = new Thickness(0, 12, 0, 4) }, 4),
                    Ui.At(_scroller, 5),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Gap = 8,
                        Margin = new Thickness(0, 12, 0, 0),
                        Children = new Controls { _refresh, close },
                    }, 6),
                },
            };

            Refresh();
        }

        /// <summary>Shows the servers of <paramref name="instance"/>, if given.</summary>
        public static Task Run(BackendClient backend, InstanceInfo? instance) =>
            new ServerStatusDialog(backend, instance).ShowDialog<object?>();

        // Reads the server list again and pings everything, typed addresses included.
        private async void Refresh()
        {
            var generation = ++_generation;
            var s = Strings.Current;
            var typed = _servers.Where(r => r.Typed).ToList();
            _servers.Clear();
            _servers.AddRange(typed);
            _refresh.IsEnabled = false;
            SetMessage(_instance == null ? string.Empty : s.ReadingServerList, false);

            if (_instance != null)
            {
                try
                {
                    var result = await _backend.RequestAsync("servers.list", new { instance = _instance.Id });
                    if (generation != _generation)
                    {
                        return;
                    }

                    foreach (var server in result["servers"] ?? new JArray())
                    {
                        _servers.Add(new Row((string?)server["name"] ?? string.Empty, (string)server["address"]!, false));
                    }

                    SetMessage(_servers.Count == typed.Count ? s.NoServersInList(_instance.Name) : string.Empty, false);
                }
                catch (BackendException e)
                {
                    SetMessage(s.CouldNotReadServerList(s.Describe(e)), true);
                }
            }

            _refresh.IsEnabled = true;
            ShowRows();
            foreach (var row in _servers)
            {
                Ping(row, generation);
            }
        }

        private void CheckTyped()
        {
            var address = (_address.Text ?? string.Empty).Trim();
            if (address.Length == 0)
            {
                return;
            }

            // Shown at the top, where the player is looking; a server that is
            // already in the list moves there.
            var row = _servers.FirstOrDefault(r => r.Address == address) ?? new Row(string.Empty, address, true);
            _servers.Remove(row);
            _servers.Insert(0, row);
            ShowRows();
            _scroller.Offset = new Vector(0, 0);

            _address.Text = string.Empty;
            Ping(row, _generation);
        }

        private void ShowRows()
        {
            _rows.Children.Clear();
            _rows.Children.AddRange(_servers.Select(r => r.Control));
        }

        private async void Ping(Row row, int generation)
        {
            var s = Strings.Current;
            row.ShowChecking(s);
            await _pings.WaitAsync();
            try
            {
                var status = await _backend.RequestAsync("server.ping", new { address = row.Address });
                if (generation == _generation)
                {
                    row.ShowStatus(s, status);
                }
            }
            catch (BackendException e)
            {
                if (generation == _generation)
                {
                    row.ShowError(s, e);
                }
            }
            finally
            {
                _pings.Release();
            }
        }

        private void SetMessage(string text, bool error)
        {
            _message.Text = text;
            _message.Foreground = error ? Ui.Red : Ui.Muted;
        }

        /// <summary>One server: its name and address, and what it last answered.</summary>
        private sealed class Row
        {
            private readonly TextBlock _status;
            private readonly TextBlock _motd;

            public Row(string name, string address, bool typed)
            {
                var s = Strings.Current;
                Address = address;
                Typed = typed;
                _status = new TextBlock { Width = StatusWidth, TextWrapping = TextWrapping.Wrap };
                _motd = new TextBlock { Width = StatusWidth, TextWrapping = TextWrapping.Wrap, Foreground = Ui.Muted, FontSize = 12 };

                Control = new Grid
                {
                    Margin = new Thickness(0, 6),
                    ColumnDefinitions = new ColumnDefinitions
                    {
                        new ColumnDefinition(NameWidth, GridUnitType.Pixel),
                        new ColumnDefinition(1, GridUnitType.Star),
                    },
                    Children = new Controls
                    {
                        new StackPanel
                        {
                            Children = new Controls
                            {
                                new TextBlock { Text = name.Length > 0 ? name : address, FontSize = 15, Width = NameWidth - 12, TextWrapping = TextWrapping.Wrap },
                                new TextBlock { Text = typed ? s.TypedHere : address, Foreground = Ui.Muted, FontSize = 12, Width = NameWidth - 12, TextWrapping = TextWrapping.Wrap },
                            },
                        },
                        Ui.At(new StackPanel { Children = new Controls { _status, _motd } }, 0, 1),
                    },
                };
            }

            public string Address { get; }

            /// <summary>Typed in the dialog rather than read from the server list.</summary>
            public bool Typed { get; }

            public Control Control { get; }

            public void ShowChecking(Strings s)
            {
                _status.Text = s.Checking;
                _status.Foreground = Ui.Muted;
                _motd.Text = string.Empty;
            }

            public void ShowStatus(Strings s, JToken status)
            {
                var players = status["players"];
                _status.Text = s.ServerOnline(
                    (long?)players?["online"] ?? 0,
                    (long?)players?["max"] ?? 0,
                    (string?)status["version"] ?? string.Empty,
                    (long?)status["latency_ms"] ?? 0);
                _status.Foreground = Ui.Green;
                _motd.Text = (string?)status["motd"] ?? string.Empty;
            }

            public void ShowError(Strings s, BackendException error)
            {
                _status.Text = error.Code == "server_unreachable" ? s.ServerUnreachable(error.Message) : s.Describe(error);
                _status.Foreground = Ui.Red;
                _motd.Text = string.Empty;
            }
        }
    }
}
