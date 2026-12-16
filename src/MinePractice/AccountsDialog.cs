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
    /// The accounts Play can use: offline, under the name on the main window,
    /// or a skin-server account (LittleSkin or another Yggdrasil server),
    /// with the face of its skin. Accounts are added in
    /// <see cref="AddAccountDialog"/>. The faces are drawn by mp-helper
    /// ("accounts.avatar"); without it, each account shows a lettered tile.
    /// </summary>
    public sealed class AccountsDialog : Window
    {
        // Fixed widths: alpha2 only wraps text that is given a finite width.
        private const double RowWidth = 600;
        private const double TextWidth = 360;
        private const double AvatarSize = 48;

        private readonly BackendClient _backend;
        private readonly string _playerName;
        private readonly StackPanel _rows;
        private readonly TextBlock _message;
        private readonly Button _add;
        private readonly Dictionary<string, Decorator> _avatars = new Dictionary<string, Decorator>();
        private List<AccountInfo> _accounts = new List<AccountInfo>();
        private string? _selected;

        private AccountsDialog(BackendClient backend, JToken list, string playerName)
        {
            _backend = backend;
            _playerName = playerName;
            var s = Strings.Current;
            Title = s.Accounts;
            FontFamily = s.FontFamily;
            SetValue(ClientSizeProperty, new Size(RowWidth + 48, 520));

            _rows = new StackPanel { Gap = 4 };
            _message = Ui.Hint(string.Empty);
            _message.Width = RowWidth;

            _add = Ui.Button(s.AddAccount, "accent");
            _add.Click += (sender, e) => Add();
            var close = Ui.Button(s.Close);
            close.Click += (sender, e) => Close();

            var hint = Ui.Hint(s.AccountsHint);
            hint.Width = RowWidth;

            Content = new Grid
            {
                Margin = new Thickness(24, 20),
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    Ui.Heading(s.Accounts),
                    Ui.At(hint, 1),
                    Ui.At(new Decorator { Child = _message, Margin = new Thickness(0, 8, 0, 4) }, 2),
                    Ui.At(new ScrollViewer { Content = _rows, CanScrollHorizontally = false }, 3),
                    Ui.At(new StackPanel
                    {
                        Orientation = Orientation.Horizontal,
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Gap = 8,
                        Margin = new Thickness(0, 12, 0, 0),
                        Children = new Controls { _add, close },
                    }, 4),
                },
            };

            Show(list);
            LoadAvatars();
        }

        /// <summary>Shows the accounts.</summary>
        public static async Task Run(BackendClient backend)
        {
            var settings = await backend.RequestAsync("settings.get");
            var list = await backend.RequestAsync("accounts.list");
            await new AccountsDialog(backend, list, (string?)settings["player_name"] ?? "Player").ShowDialog<object?>();
        }

        private void Show(JToken list)
        {
            _accounts = (list["accounts"] ?? new JArray()).Select(AccountInfo.FromJson).ToList();
            _selected = (string?)list["selected"];
            var s = Strings.Current;

            _rows.Children.Clear();
            _avatars.Clear();
            _rows.Children.Add(Row(Ui.Avatar(_playerName, null, AvatarSize), s.Offline, s.OfflineDetail(_playerName),
                _selected == null, () => Select("offline"), null));
            foreach (var account in _accounts)
            {
                var detail = account.Method == "browser"
                    ? s.SignedInThroughBrowser(account.ServerName)
                    : s.SignedInAs(account.ServerName, account.Username ?? string.Empty);
                var avatar = new Decorator { Child = Ui.Avatar(account.Name, account.Avatar, AvatarSize) };
                _avatars[account.Id] = avatar;
                _rows.Children.Add(Row(avatar, account.Name, detail, account.IsSelected, () => Select(account.Id), () => Remove(account)));
            }
        }

        private Control Row(Control avatar, string name, string detail, bool selected, System.Action use, System.Action? remove)
        {
            var s = Strings.Current;
            var actions = new StackPanel { Orientation = Orientation.Horizontal, Gap = 8, VerticalAlignment = VerticalAlignment.Center };
            if (selected)
            {
                actions.Children.Add(new TextBlock { Text = s.PlaysNow, Foreground = Ui.Green, VerticalAlignment = VerticalAlignment.Center });
            }
            else
            {
                var useButton = Ui.Button(s.Use);
                useButton.Click += (sender, e) => use();
                actions.Children.Add(useButton);
            }

            if (remove != null)
            {
                var removeButton = Ui.Button(s.Remove);
                removeButton.Click += (sender, e) => remove();
                actions.Children.Add(removeButton);
            }

            return new Grid
            {
                Margin = new Thickness(0, 6),
                ColumnDefinitions = new ColumnDefinitions
                {
                    new ColumnDefinition(AvatarSize + 16, GridUnitType.Pixel),
                    new ColumnDefinition(1, GridUnitType.Star),
                    new ColumnDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    avatar,
                    Ui.At(new StackPanel
                    {
                        VerticalAlignment = VerticalAlignment.Center,
                        Children = new Controls
                        {
                            new TextBlock { Text = name, FontSize = 15, Width = TextWidth, TextWrapping = TextWrapping.Wrap },
                            new TextBlock { Text = detail, Foreground = Ui.Muted, FontSize = 12, Width = TextWidth, TextWrapping = TextWrapping.Wrap },
                        },
                    }, 0, 1),
                    Ui.At(actions, 0, 2),
                },
            };
        }

        // Asks for each account's face; a tile stays where there is none.
        private async void LoadAvatars()
        {
            foreach (var account in _accounts.ToList())
            {
                try
                {
                    var result = await _backend.RequestAsync("accounts.avatar", new { id = account.Id });
                    if (_avatars.TryGetValue(account.Id, out var holder))
                    {
                        holder.Child = Ui.Avatar(account.Name, (string?)result["path"], AvatarSize);
                    }
                }
                catch (BackendException)
                {
                    // No connection or no mp-helper: keep the picture from
                    // last time, or the tile. Nothing else depends on it.
                }
            }
        }

        private async void Select(string id)
        {
            try
            {
                Show(await _backend.RequestAsync("accounts.select", new { id }));
                SetMessage(string.Empty, false);
            }
            catch (BackendException e)
            {
                SetMessage(Strings.Current.CouldNotChangeAccount(Strings.Current.Describe(e)), true);
            }
        }

        private async void Remove(AccountInfo account)
        {
            var s = Strings.Current;
            if (!await ConfirmDialog.Ask(s.RemoveTitle(account.Name), s.RemoveMessage(account.Name, account.ServerName), s.Remove, "danger"))
            {
                return;
            }

            try
            {
                Show(await _backend.RequestAsync("accounts.remove", new { id = account.Id }));
                SetMessage(string.Empty, false);
            }
            catch (BackendException e)
            {
                SetMessage(s.CouldNotChangeAccount(s.Describe(e)), true);
            }
        }

        private async void Add()
        {
            _add.IsEnabled = false;
            try
            {
                if (await AddAccountDialog.Run(_backend))
                {
                    Show(await _backend.RequestAsync("accounts.list"));
                    LoadAvatars();
                }
            }
            catch (BackendException e)
            {
                SetMessage(Strings.Current.CouldNotChangeAccount(Strings.Current.Describe(e)), true);
            }
            finally
            {
                _add.IsEnabled = true;
            }
        }

        private void SetMessage(string text, bool error)
        {
            _message.Text = text;
            _message.Foreground = error ? Ui.Red : Ui.Muted;
        }
    }
}
