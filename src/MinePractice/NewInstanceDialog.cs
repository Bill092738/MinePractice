using System;
using System.Linq;
using System.Threading.Tasks;
using MinePractice.Backend;
using MinePractice.Models;
using Newtonsoft.Json.Linq;
using Perspex;
using Perspex.Controls;
using Perspex.Controls.Primitives;
using Perspex.Controls.Templates;
using Perspex.Layout;

namespace MinePractice
{
    /// <summary>
    /// Creates an instance: pick a Minecraft version, optionally rename it, or
    /// go on to <see cref="ModpackDialog"/>.
    /// Completes with the new instance's id, or null if cancelled.
    /// </summary>
    public sealed class NewInstanceDialog : Window
    {
        // alpha2 only wraps text that is given a finite width.
        private const double TextWidth = 848;

        private readonly BackendClient _backend;
        private readonly ListBox _versions;
        private readonly CheckBox _showAll;
        private readonly TextBox _name;
        private readonly TextBlock _status;
        private readonly Button _create;
        private string _autoName = string.Empty;
        private bool _busy;

        private NewInstanceDialog(BackendClient backend)
        {
            _backend = backend;
            var s = Strings.Current;
            Title = s.NewInstance;
            FontFamily = s.FontFamily;

            _showAll = new CheckBox { Content = s.ShowAllVersions };
            _showAll.Click += (s, e) => LoadVersions();

            _versions = new ListBox
            {
                Margin = new Thickness(0, 8),
                DataTemplates = new DataTemplates { new DataTemplate<VersionInfo>(VersionRow) },
            };

            _name = new TextBox();
            _status = Ui.Hint(string.Empty);
            _status.Width = TextWidth;

            _create = Ui.Button(s.Create, "accent");
            _create.Click += (s, e) => Create();
            var cancel = Ui.Button(s.Cancel);
            cancel.Click += (s, e) => Close();
            var modpack = Ui.Button(s.FromModpack + "…");
            modpack.Click += async (sender, e) =>
            {
                var id = await ModpackDialog.Run(_backend);
                if (id != null)
                {
                    Close(id);
                }
            };

            var body = new Grid
            {
                RowDefinitions = new RowDefinitions
                {
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(1, GridUnitType.Star),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                    new RowDefinition(GridLength.Auto),
                },
                Children = new Controls
                {
                    Ui.Heading(s.NewInstance),
                    Ui.At(Ui.Hint(s.NewInstanceHint), 1),
                    Ui.At(new Decorator { Child = _showAll, Margin = new Thickness(0, 12, 0, 0) }, 2),
                    Ui.At(_versions, 3),
                    Ui.At(Ui.Label(s.Name), 4),
                    Ui.At(_name, 5),
                    Ui.At(new Decorator { Child = _status, Margin = new Thickness(0, 8, 0, 0) }, 6),
                },
            };
            Ui.Dialog(this, TextWidth + Ui.DialogMargin.Left + Ui.DialogMargin.Right, body, Ui.Footer(modpack, _create, cancel), fills: true);

            // Subscribing reports the current value at once, so the controls must exist by now.
            _versions.GetObservable(SelectingItemsControl.SelectedItemProperty).Subscribe(OnVersionSelected);
            LoadVersions();
        }

        /// <summary>Completes with the created instance's id, or null.</summary>
        public static Task<string?> Run(BackendClient backend) => new NewInstanceDialog(backend).ShowDialog<string?>();

        private static Control VersionRow(VersionInfo version) => new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Gap = 12,
            Children = new Controls
            {
                new TextBlock { Text = version.Id, FontSize = 15, Width = 200 },
                new TextBlock { Text = Strings.Current.VersionType(version.Type), Foreground = Ui.Muted, Width = 80 },
                new TextBlock { Text = version.ReleaseTime.ToString("yyyy-MM-dd"), Foreground = Ui.Muted, Width = 90 },
                new TextBlock { Text = version.IsInstalled ? Strings.Current.Downloaded : string.Empty, Foreground = Ui.Green, Width = 100 },
                new TextBlock { Text = version.IsLatest ? Strings.Current.Latest : string.Empty, Foreground = Ui.Accent },
            },
        };

        // Fill in the version as the name, unless the player typed one.
        private void OnVersionSelected(object? item)
        {
            if (item is VersionInfo version && ((_name.Text ?? string.Empty) == _autoName))
            {
                _autoName = version.Id;
                _name.Text = version.Id;
            }
        }

        private void SetBusy(bool busy)
        {
            _busy = busy;
            _create.IsEnabled = !busy;
            _showAll.IsEnabled = !busy;
        }

        private async void LoadVersions()
        {
            SetBusy(true);
            _status.Foreground = Ui.Muted;
            _status.Text = Strings.Current.LoadingVersions;
            try
            {
                var type = _showAll.IsChecked ? null : "release";
                var result = await _backend.RequestAsync("versions.list", new { type });
                var latest = result["latest"]!;
                var versions = result["versions"]!.Select(v => VersionInfo.FromJson(v, latest)).ToList();
                _versions.Items = versions;
                _versions.SelectedItem = versions.FirstOrDefault(v => v.IsLatest) ?? versions.FirstOrDefault();
                _status.Text = (bool?)result["cached"] == true
                    ? Strings.Current.OfflineVersionList
                    : string.Empty;
            }
            catch (BackendException e)
            {
                ShowError(Strings.Current.CouldNotLoadVersions(Strings.Current.Describe(e)));
            }
            finally
            {
                SetBusy(false);
            }
        }

        private async void Create()
        {
            if (_busy)
            {
                return;
            }

            if (!(_versions.SelectedItem is VersionInfo version))
            {
                ShowError(Strings.Current.PickVersionFirst);
                return;
            }

            SetBusy(true);
            _status.Foreground = Ui.Muted;
            _status.Text = Strings.Current.Creating;
            try
            {
                var name = (_name.Text ?? string.Empty).Trim();
                var created = await _backend.RequestAsync(
                    "instances.create", new { version = version.Id, name = name.Length > 0 ? name : version.Id });
                Close((string)created["id"]!);
            }
            catch (BackendException e)
            {
                ShowError(Strings.Current.Describe(e));
                SetBusy(false);
            }
        }

        private void ShowError(string message)
        {
            _status.Foreground = Ui.Red;
            _status.Text = message;
        }
    }
}
