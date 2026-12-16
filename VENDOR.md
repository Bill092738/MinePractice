# Vendored code

Everything under `vendor/` was written by other people. This file records where
each part came from and what we changed, so it can be checked against upstream.

## `vendor/perspex/`: the UI framework

Perspex (renamed Avalonia in 2016) at tag **0.1.0-alpha2**, commit
`65be2d9290ff01492c801ae3149af71d65c62579` (2015-09-21), from
<https://github.com/AvaloniaUI/Avalonia>. License: MIT, see `vendor/perspex/licence.md`.

Two of its three git submodules are copied in as plain files at the commits
alpha2 pinned. They are trimmed to the folders the `.csproj` files compile. The
third, OmniXAML, was removed along with XAML support (see change 2).

| Path in `vendor/perspex/` | Upstream | Commit | Kept | License |
|---|---|---|---|---|
| `src/Perspex.ReactiveUI/src/` | reactiveui/ReactiveUI | `3f725c808b1d` (2015-07-19) | `ReactiveUI/` | **Ms-PL**, `COPYING` |
| `src/Perspex.HtmlRenderer/external/` | ArthurHub/HTML-Renderer (the original `Perspex/HTML-Renderer` fork is gone; the commit still exists upstream) | `9b58697e1cba` (2015-09-10) | `Source/HtmlRenderer`, `Source/HtmlRenderer.Pcl` | BSD-3-Clause, `LICENSE` |

### Changes from upstream

The first commit in this repo is the unmodified import, so `git diff` against it
shows every change.

1. **NGenerics removed** (it was LGPL). It was used in two places:
   - `src/Perspex.Base/Threading/MainLoop.cs`: its `PriorityQueue` was
     replaced by a private `JobQueue`, which keeps the same order (highest
     priority first, first-in first-out within one priority).
   - `src/Perspex.Layout/LayoutManager.cs`: its `Heap` was replaced by a
     `List` that is sorted before each layout pass. The heap's enumeration
     was only partly sorted, so controls are now visited strictly from the
     root down.

   The project, its references in the `.csproj` and `.sln` files, and the
   NuGet packaging line were removed too.

2. **XAML support removed.** It compiled the source of OmniXAML
   (SuperJMN/OmniXAML `586e2e521c85`), which is **GPLv3** at that commit.
   Removed: `src/Markup/` (Perspex.Markup.Xaml with OmniXAML inside), the
   `Perspex.Markup.Xaml.UnitTests` tests, the `XamlTestApplication` sample, and
   `src/Windows/Perspex.Designer` (a Visual Studio XAML previewer that does
   nothing without XAML). Their `.sln` entries, NuGet packaging lines and the
   `Sprache` dependency (a parser library only the XAML code used) went with
   them. Interfaces are now written in C#, as in `samples/TestApplication`.
   The upstream `docs/` and `readme.md` still mention XAML and were left as
   they are.

3. **Builds with the modern .NET SDK** instead of 2015 Visual Studio. The 15
   framework projects and `samples/TestApplication` were converted from
   PCL/.NET 4.5 project files to SDK-style projects targeting `net48`:
   - Each project still lists its own source files (`EnableDefaultItems` is
     off in `Directory.Build.props`), so exactly the same files are compiled.
   - `packages.config` was replaced by `PackageReference`.
   - `nuget.config` at the repo root restores only from `vendor/nuget/`.
   - On Linux, the build uses Mono's 4.8 reference assemblies and facades
     (`build/net48-mono.props`, shared with minepractice's own projects).
     GTK# is referenced from the Mono GAC and isn't copied into `bin/`,
     because the GAC copy carries the `.dll.config` maps to the native
     libraries.
   - Other project-file fixes: HtmlRenderer references `System.Net.Http`, and
     Perspex.Gtk turns off deterministic builds for its `1.0.*` version.
   - The sample references the backend for its OS and defines `PERSPEX_GTK`
     off Windows.
   - The broken `TestApplication-Mono.csproj` was removed; its paths no longer
     matched the tree even upstream.
   - Not converted yet: `tests/`. (The Windows backends followed in change 6.)

4. **GTK windows can be sized.** In `src/Gtk/Perspex.Gtk/WindowImpl.cs`,
   `ClientSize` was an empty auto-property: setting a window's size did
   nothing, and every window opened at the default 900×480. It now reads the
   real GTK window size and calls `Resize` when set. The configure handler
   compared against a cached `_clientSize` but never updated it, so it reported
   a "resize" on every move too. It now updates the cache.

5. **No more Cairo leaks or GTK warnings.**
   - `src/Gtk/Perspex.Cairo/Media/DrawingContext.cs`: every draw call created a
     brush (a Cairo pattern) and never disposed it, so Mono's finalizer printed
     "Cairo.Pattern is leaking" hundreds of times a minute. The brush is now
     disposed when its drawing scope ends (Cairo keeps its own reference while
     it needs the pattern).
   - `src/Gtk/Perspex.Cairo/Media/TileBrushes.cs`: image brushes now dispose
     their intermediate surface, like visual brushes already did.
   - `src/Gtk/Perspex.Cairo/Media/FormattedTextImpl.cs`: a `TextBlock` with
     no text passed `null` to `pango_layout_set_text`, which printed
     "Pango-CRITICAL: assertion 'length == 0 || text != NULL' failed". It now
     passes an empty string, as the Direct2D backend already did.
   - `src/Gtk/Perspex.Gtk`: the two compiler warnings are gone.
     `GtkKeyboardDevice.Instance` is marked `new`, since it deliberately hides
     the base class's `Instance`. `WindowImpl.PointToScreen` uses
     `GdkWindow.GetOrigin` instead of `GetDeskrelativeOrigin`, which has been
     deprecated since GTK 2.22.

6. **Windows backends build too.** `src/Windows/Perspex.Win32` and
   `src/Windows/Perspex.Direct2D1` were converted to SDK-style projects like
   the rest (their `packages.config` removed). Direct2D's SharpDX comes from
   `vendor/sharpdx/` (below). `build/perspex-backend.props` picks the backend
   an app references: `gtk` or `win32`, by default whichever matches the
   build machine; `-p:PerspexBackend=win32` builds for Windows on Linux.
   `EmbeddedWindowImpl.Handle` is marked `new`, as in change 5. The unedited
   ReactiveUI source that Win32 pulls in (through Perspex.Diagnostics) has its
   two warnings silenced in `Perspex.ReactiveUI.csproj` instead. Likewise
   `Perspex.HtmlRenderer.csproj` silences HtmlRenderer's 59 warnings, nearly
   all CS0436: its PCL stand-ins for `System.IO.File`, `WebClient` and
   `ThreadPool` shadow the real .NET Framework types, by design. Only the
   sample app uses HtmlRenderer, so building the whole solution is now warning-free too.
   These backends compile, but haven't been run on Windows yet.

7. **GTK windows close, and dialogs sit on their owner.** In
   `src/Gtk/Perspex.Gtk/WindowImpl.cs`, `Window.Close()` disposes the platform
   window, but `Gtk.Window`'s `Dispose` only drops the managed handle: the
   window stayed on screen and `Closed` never fired, so `ShowDialog` never
   finished. `WindowImpl` now implements `IDisposable.Dispose` by destroying
   the window (which raises `Closed`, as closing it by hand already did).
   `ShowDialog` also makes the dialog transient for the active window and
   centres it there.

8. **Moving the pointer out of a window doesn't crash.** In
   `src/Perspex.Input/MouseDevice.cs`, `MouseMove` raised `PointerMoved` on
   whatever hit testing found, without checking for nothing. As the pointer
   leaves a window, GTK reports one last motion at the window's far edge (y
   equal to its height). `Rect.Contains` excludes that edge, so nothing is hit,
   and the `NullReferenceException` in the GTK callback ended the app. Seen
   when leaving the language dialog through its bottom edge. `MouseMove` now
   skips such events, as `MouseDown`, `MouseUp` and `MouseWheel` already did.

9. **Typing after the text was changed from code doesn't crash.** In
   `src/Perspex.Controls/TextBox.cs`, setting `Text` from code left the caret
   and the selection where they were, even past the end of a shorter text. The
   next key typed then threw `ArgumentOutOfRangeException` in `Substring`,
   inside a GTK callback, which ended the app. Seen when typing a second
   address in Server status after the box had been cleared. `TextBox` now
   moves the caret and the selection back inside the text whenever it changes.

10. **Text boxes can hide passwords.** Alpha2's `TextBox` had no
    `PasswordChar`, so a password typed into the account dialog would have
    been readable on screen. `src/Perspex.Controls/TextBox.cs` gains a
    `PasswordChar` property (`'\0'`, the default, shows the text), passed to
    `TextPresenter` by the default theme (`TextBoxStyle.cs`).
    `src/Perspex.Controls/Presenters/TextPresenter.cs` lays out that
    character once for each character of the text, so the caret, the
    selection and clicks still land where they should. While it is set,
    Ctrl+C copies nothing, and Ctrl+Left/Right jump to the start or end
    rather than showing where the words are.

11. **Windows show the program's icon.** In
    `src/Windows/Perspex.Win32/WindowImpl.cs`, the window class had no icon,
    so on Windows every window would have shown the system's blank one. It
    now uses the icon built into the running exe, as WPF does, through
    `ExtractIconEx` (added to `Interop/UnmanagedMethods.cs`). On GTK nothing
    changed in Perspex: the launcher sets GTK's default icon (`App.cs`).

## `vendor/sharpdx/`: SharpDX

The three DLLs Perspex's Direct2D backend needs, from SharpDX **2.6.3**
(`Bin/DirectX11-net40` in the `SharpDX` NuGet package, the profile the
original project used): `SharpDX.dll`, `SharpDX.Direct2D1.dll`,
`SharpDX.DXGI.dll`. MIT license, see `vendor/sharpdx/LICENSE`. The package
itself is 49 MB, mostly builds for other platforms, so only these 870 KB are
kept.

## `vendor/nuget/`: NuGet packages

These are the runtime packages the projects reference, as downloaded from
nuget.org, so the build doesn't depend on 2015 package versions staying online.

| Package | Version | License |
|---|---|---|
| Rx-Core, Rx-Interfaces, Rx-Linq, Rx-Main, Rx-PlatformServices, Rx-XAML | 2.2.5 | Rx.NET (Apache 2.0 at the time; dotnet/reactive is MIT today) |
| Serilog | 1.5.9 | Apache 2.0 |
| Splat | 1.6.2 | MIT |
| Newtonsoft.Json | 13.0.3 | MIT. Used by minepractice's UI, not by Perspex |

Some packages are deliberately not vendored. They can still be restored from
nuget.org if needed:

- `Microsoft.Bcl`, `Microsoft.Bcl.Build`: Microsoft's proprietary library
  license. They only add async support to the old PCL profiles and aren't
  needed once the projects target .NET Framework 4.8.
- Test-only packages: xunit, Moq, AutoFixture, Magick.NET.
