using System;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Templates;
using Perspex.Layout;
using Perspex.Threading;

namespace MinePractice
{
    /// <summary>
    /// Signs in to a skin server: LittleSkin, or another Yggdrasil server by
    /// its address. With a password ("accounts.login"), which only goes to
    /// the server; or through the browser ("accounts.login_browser"), where
    /// the server offers it: the player enters a code on the server's page
    /// while a bar shows how long the code still works. A Microsoft account
    /// ("accounts.login_microsoft") works like the latter, and is offered only
    /// if the backend says it can. Completes with true if an account was added.
    /// </summary>
    public sealed class AddAccountDialog : Window
    {
        // The skin server on the left, how to sign in on the right.
        private const double ColumnWidth = 420;
        private const double ColumnGap = 24;
        private const char PasswordDot = '●';

        private readonly BackendClient _backend;
        private readonly RadioButton _microsoft;
        private readonly RadioButton _littleSkin;
        private readonly RadioButton _other;
        private readonly TextBox _address;
        private readonly StackPanel _addressPanel;
        private readonly TextBox _username;
        private readonly TextBox _password;
        private readonly StackPanel _passwordPanel;
        private readonly ListBox _profiles;
        private readonly StackPanel _profilePanel;
        private readonly StackPanel _browserPanel;
        private readonly TextBlock _browserHint;
        private readonly TextBlock _code;
        private readonly TextBox _pageAddress;
        private readonly ProgressBar _timeLeft;
        private readonly TextBlock _timeLeftText;
        private readonly TextBlock _status;
        private readonly Button _register;
        private readonly Button _browser;
        private readonly Button _signIn;
        private readonly Button _cancel;

        private string? _registerUrl;
        private string? _pageUrl;
        private string? _login;
        private DateTime _codeExpires;
        private double _codeSeconds;
        private IDisposable? _timer;
        private bool _busy;

        private AddAccountDialog(BackendClient backend, bool offerMicrosoft)
        {
            _backend = backend;
            var s = Strings.Current;
            Title = s.AddAccount;
            FontFamily = s.FontFamily;

            _microsoft = new RadioButton { Content = s.MicrosoftAccount, IsVisible = offerMicrosoft };
            _littleSkin = new RadioButton { Content = s.LittleSkinRecommended, IsChecked = true };
            _other = new RadioButton { Content = s.OtherSkinServer };
            _address = new TextBox();
            _addressPanel = new StackPanel
            {
                IsVisible = false,
                Margin = new Thickness(24, 0, 0, 0),
                Children = new Controls { _address, Hint(s.OtherSkinServerHint, ColumnWidth - 24) },
            };
            _microsoft.Click += (sender, e) => ServerChosen();
            _littleSkin.Click += (sender, e) => ServerChosen();
            _other.Click += (sender, e) => ServerChosen();
            _address.LostFocus += (sender, e) => { if (_other.IsChecked) CheckServer(); };

            _username = new TextBox();
            _password = new TextBox { PasswordChar = PasswordDot };
            _passwordPanel = new StackPanel
            {
                Children = new Controls
                {
                    Ui.Label(s.EmailOrPlayerName),
                    _username,
                    Ui.Label(s.Password),
                    _password,
                    Hint(s.PasswordHint),
                },
            };

            _profiles = new ListBox
            {
                Margin = new Thickness(0, 4, 0, 0),
                DataTemplates = new DataTemplates
                {
                    new DataTemplate<Profile>(p => new TextBlock { Text = p.Name, FontSize = 15, Margin = new Thickness(4) }),
                },
            };
            _profilePanel = new StackPanel
            {
                IsVisible = false,
                Children = new Controls { Ui.Label(s.PickPlayer), _profiles },
            };

            _browserHint = Hint(s.BrowserCodeHint);
            _code = Ui.Heading(string.Empty, 32);
            _code.Margin = new Thickness(0, 8);
            _pageAddress = new TextBox();
            var openPage = Ui.Button(s.OpenSignInPage, "accent");
            openPage.Click += (sender, e) => Open(_pageUrl);
            openPage.HorizontalAlignment = HorizontalAlignment.Left;
            _timeLeft = new ProgressBar { Minimum = 0, Maximum = 1, Value = 1, Foreground = Ui.Accent, Margin = new Thickness(0, 12, 0, 4) };
            _timeLeftText = Hint(string.Empty);
            _browserPanel = new StackPanel
            {
                IsVisible = false,
                Children = new Controls { _browserHint, _code, openPage, Ui.Label(s.OrOpenThisPage), _pageAddress, _timeLeft, _timeLeftText },
            };

            _status = Hint(string.Empty);
            _status.Margin = new Thickness(0, 12, 0, 0);

            _register = Ui.Button(s.Register);
            _register.IsVisible = false;
            _register.Click += (sender, e) => Open(_registerUrl);
            _browser = Ui.Button(s.SignInInBrowser);
            _browser.IsEnabled = false;
            _browser.Click += (sender, e) => SignInInBrowser();
            _signIn = Ui.Button(s.SignIn, "accent");
            _signIn.Click += (sender, e) => SignIn();
            _cancel = Ui.Button(s.Cancel);
            _cancel.Click += (sender, e) => Close();
            Closed += (sender, e) => CancelBrowserSignIn();

            var server = new StackPanel
            {
                Width = ColumnWidth,
                Children = new Controls
                {
                    Ui.Label(offerMicrosoft ? s.SignInWith : s.SkinServer),
                    new StackPanel { Gap = 4, Children = new Controls { _microsoft, _littleSkin, _other, _addressPanel } },
                },
            };
            var signIn = new StackPanel
            {
                Width = ColumnWidth,
                Margin = new Thickness(ColumnGap, 0, 0, 0),
                Children = new Controls { _passwordPanel, _profilePanel, _browserPanel, _status },
            };
            var hint = Hint(offerMicrosoft ? s.AddAnyAccountHint : s.AddAccountHint);
            hint.Width = ColumnWidth * 2 + ColumnGap;
            var body = new StackPanel
            {
                Children = new Controls
                {
                    Ui.Heading(s.AddAccount),
                    hint,
                    new StackPanel { Orientation = Orientation.Horizontal, Children = new Controls { server, signIn } },
                },
            };

            // A fixed size: the player list and the browser's code appear
            // later, and alpha2 doesn't grow a window to fit new content.
            Ui.Dialog(this, ColumnWidth * 2 + ColumnGap + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(_register, _signIn, _browser, _cancel), fills: true);

            CheckServer();
        }

        /// <summary>Completes with true if an account was added.</summary>
        public static async Task<bool> Run(BackendClient backend)
        {
            var features = (await backend.RequestAsync("features.list"))["features"] ?? new JArray();
            var microsoft = features.Any(f => (string?)f["id"] == "microsoft_accounts" && (bool?)f["available"] == true);
            var result = await new AddAccountDialog(backend, microsoft).ShowDialog<object?>();
            return result is bool added && added;
        }

        private static TextBlock Hint(string text, double width = ColumnWidth)
        {
            var hint = Ui.Hint(text);
            hint.Width = width;
            return hint;
        }

        private void ServerChosen()
        {
            _addressPanel.IsVisible = _other.IsChecked;
            _passwordPanel.IsVisible = !_microsoft.IsChecked;
            _profilePanel.IsVisible = false;
            _signIn.IsEnabled = !_busy && !_microsoft.IsChecked;
            CheckServer();
        }

        private string Server => _microsoft.IsChecked ? "microsoft" : _littleSkin.IsChecked ? "littleskin" : (_address.Text ?? string.Empty).Trim();

        // Says whether the chosen server lets players sign in through the
        // browser. With showStatus false, the message below stays as it is.
        private async void CheckServer(bool showStatus = true)
        {
            var server = Server;
            var s = Strings.Current;
            _browser.IsEnabled = false;
            _register.IsVisible = false;
            if (_microsoft.IsChecked)
            {
                _browser.IsEnabled = !_busy;
                if (showStatus)
                {
                    SetStatus(s.MicrosoftHint, false);
                }

                return;
            }

            if (server.Length == 0)
            {
                if (showStatus)
                {
                    SetStatus(string.Empty, false);
                }

                return;
            }

            if (showStatus)
            {
                SetStatus(s.CheckingSkinServer, false);
            }

            try
            {
                var info = await _backend.RequestAsync("accounts.check_server", new { server });
                if (server != Server)
                {
                    return; // the player chose another one meanwhile
                }

                _registerUrl = (string?)info["register_url"];
                _register.IsVisible = _registerUrl != null;
                _browser.IsEnabled = !_busy && (bool?)info["browser_login"] == true;
                var reason = (string?)info["browser_reason"];
                if (showStatus)
                {
                    SetStatus(reason == null ? s.SkinServerFound((string?)info["name"] ?? server) : s.BrowserSignInUnavailable, false);
                }
            }
            catch (BackendException e)
            {
                if (showStatus && server == Server)
                {
                    SetStatus(s.Describe(e), true);
                }
            }
        }

        private async void SignIn()
        {
            var s = Strings.Current;
            var username = (_username.Text ?? string.Empty).Trim();
            var password = _password.Text ?? string.Empty;
            if (Server.Length == 0)
            {
                SetStatus(s.EnterSkinServer, true);
                return;
            }

            if (username.Length == 0 || password.Length == 0)
            {
                SetStatus(s.EnterEmailAndPassword, true);
                return;
            }

            var profile = _profilePanel.IsVisible ? (_profiles.SelectedItem as Profile)?.Id : null;
            if (_profilePanel.IsVisible && profile == null)
            {
                SetStatus(s.PickPlayer, true);
                return;
            }

            SetBusy(true);
            SetStatus(s.SigningIn, false);
            try
            {
                var result = await _backend.RequestAsync("accounts.login", new { server = Server, username, password, profile });
                if (result["profiles"] is JArray profiles)
                {
                    _profiles.Items = profiles.Select(p => new Profile((string)p["id"]!, (string)p["name"]!)).ToList();
                    _profilePanel.IsVisible = true;
                    SetStatus(s.PickPlayer, false);
                    return;
                }

                Close(true);
            }
            catch (BackendException e)
            {
                SetStatus(s.Describe(e), true);
            }
            finally
            {
                SetBusy(false);
            }
        }

        private async void SignInInBrowser()
        {
            var s = Strings.Current;
            _login = Guid.NewGuid().ToString("N");
            var microsoft = _microsoft.IsChecked;
            _browserHint.Text = microsoft ? s.MicrosoftCodeHint : s.BrowserCodeHint;
            SetBusy(true);
            _passwordPanel.IsVisible = false;
            _profilePanel.IsVisible = false;
            SetStatus(microsoft ? s.SigningIn : s.CheckingSkinServer, false);
            try
            {
                await _backend.RequestAsync(
                    microsoft ? "accounts.login_microsoft" : "accounts.login_browser",
                    microsoft ? (object)new { login = _login } : new { server = Server, login = _login },
                    new Progress<BackendEvent>(ShowCode));
                Close(true);
            }
            catch (BackendException e)
            {
                if (e.Code != "cancelled")
                {
                    SetStatus(s.Describe(e), true);
                }
            }
            finally
            {
                _login = null;
                _timer?.Dispose();
                _timer = null;
                _browserPanel.IsVisible = false;
                _passwordPanel.IsVisible = !microsoft;
                SetBusy(false);
            }
        }

        private void ShowCode(BackendEvent e)
        {
            if (e.Name != "device_code")
            {
                return;
            }

            _code.Text = (string?)e.Data["user_code"] ?? string.Empty;
            _pageUrl = (string?)e.Data["verification_uri_complete"] ?? (string?)e.Data["verification_uri"];
            _pageAddress.Text = _pageUrl ?? string.Empty;
            _codeSeconds = (double?)e.Data["expires_in"] ?? 300;
            _codeExpires = DateTime.UtcNow.AddSeconds(_codeSeconds);
            _browserPanel.IsVisible = true;
            SetStatus(string.Empty, false);
            _timer?.Dispose();
            _timer = DispatcherTimer.Run(ShowTimeLeft, TimeSpan.FromSeconds(1));
            ShowTimeLeft();
        }

        // The bar empties as the code runs out.
        private bool ShowTimeLeft()
        {
            var left = Math.Max(0, (_codeExpires - DateTime.UtcNow).TotalSeconds);
            _timeLeft.Value = _codeSeconds > 0 ? left / _codeSeconds : 0;
            _timeLeftText.Text = Strings.Current.WaitingForBrowser((int)left / 60, (int)left % 60);
            return left > 0;
        }

        private async void Open(string? url)
        {
            if (url == null)
            {
                return;
            }

            try
            {
                await _backend.RequestAsync("browser.open", new { url });
            }
            catch (BackendException e)
            {
                SetStatus(Strings.Current.Describe(e), true);
            }
        }

        // Closing the dialog while it waits for the browser stops the sign-in.
        private async void CancelBrowserSignIn()
        {
            var login = _login;
            if (login == null)
            {
                return;
            }

            try
            {
                await _backend.RequestAsync("accounts.cancel_login", new { login });
            }
            catch (BackendException)
            {
                // The backend has gone; so has the sign-in.
            }
        }

        private void SetBusy(bool busy)
        {
            _busy = busy;
            _signIn.IsEnabled = !busy && !_microsoft.IsChecked;
            _browser.IsEnabled = !busy && _browser.IsEnabled;
            _microsoft.IsEnabled = _littleSkin.IsEnabled = _other.IsEnabled = _address.IsEnabled = !busy;
            _username.IsEnabled = _password.IsEnabled = !busy;
            if (!busy)
            {
                // The browser button comes back if the server offers it.
                CheckServer(showStatus: false);
            }
        }

        private void SetStatus(string text, bool error)
        {
            _status.Text = text;
            _status.Foreground = error ? Ui.Red : Ui.Muted;
        }

        /// <summary>A player to choose, shown by its name.</summary>
        private sealed class Profile
        {
            public Profile(string id, string name)
            {
                Id = id;
                Name = name;
            }

            public string Id { get; }

            public string Name { get; }

            public override string ToString() => Name;
        }
    }
}
