# Vendored code

Everything under `vendor/` was written by other people. This file records where
each part came from and what we changed, so it can be checked against upstream.

## `vendor/perspex/`: the UI framework

Perspex (renamed Avalonia in 2016) at tag **0.1.0-alpha2**, commit
`65be2d9290ff01492c801ae3149af71d65c62579` (2015-09-21), from
<https://github.com/AvaloniaUI/Avalonia>. License: MIT, see `vendor/perspex/licence.md`.

Its three git submodules are copied in as plain files at the commits alpha2
pinned. They are trimmed to the folders the `.csproj` files compile:

| Path in `vendor/perspex/` | Upstream | Commit | Kept | License |
|---|---|---|---|---|
| `src/Perspex.ReactiveUI/src/` | reactiveui/ReactiveUI | `3f725c808b1d` (2015-07-19) | `ReactiveUI/` | **Ms-PL**, `COPYING` |
| `src/Perspex.HtmlRenderer/external/` | ArthurHub/HTML-Renderer (the original `Perspex/HTML-Renderer` fork is gone; the commit still exists upstream) | `9b58697e1cba` (2015-09-10) | `Source/HtmlRenderer`, `Source/HtmlRenderer.Pcl` | BSD-3-Clause, `LICENSE` |
| `src/Markup/Perspex.Markup.Xaml/OmniXAML/` | SuperJMN/OmniXAML | `586e2e521c85` (2015-09-16) | `Source/Glass`, `Source/OmniXaml` | **GPLv3**, `LICENSE` |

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

### Open license question: OmniXAML is GPLv3

`Perspex.Markup.Xaml` compiles OmniXAML's source into itself. Any binary that
includes the XAML support is therefore covered by GPLv3. The rest of the
framework doesn't depend on it: only `Perspex.Markup.Xaml`, its unit tests and
the `XamlTestApplication` sample use it. Either remove it or accept GPLv3 for
builds that include it. This is still undecided.

## `vendor/nuget/`: NuGet packages

These are the runtime packages the projects reference, as downloaded from
nuget.org, so the build doesn't depend on 2015 package versions staying online.

| Package | Version | License |
|---|---|---|
| Rx-Core, Rx-Interfaces, Rx-Linq, Rx-Main, Rx-PlatformServices, Rx-XAML | 2.2.5 | Rx.NET (Apache 2.0 at the time; dotnet/reactive is MIT today) |
| Serilog | 1.5.9 | Apache 2.0 |
| Splat | 1.6.2 | MIT |
| Sprache | 2.0.0.47 | MIT |

Some packages are deliberately not vendored. They can still be restored from
nuget.org if needed:

- `Microsoft.Bcl`, `Microsoft.Bcl.Build`: Microsoft's proprietary library
  license. They only add async support to the old PCL profiles and aren't
  needed once the projects target .NET Framework 4.8.
- `SharpDX*` 2.6.3 (49 MB), `JetBrains.Annotations` 9.2.0: used only by the
  Windows Direct2D backend and the Visual Studio designer.
- Test-only packages: xunit, Moq, AutoFixture, Magick.NET.
- `Splat` 1.6.1: only `Perspex.Markup.Xaml.UnitTests` uses it; it should be
  moved to 1.6.2.
