# Third-party notices

MinePractice's own code is under the [MIT License](LICENSE). The release
packages also contain the software below, each under its own license. Every
package includes these texts in its `licenses` folder: `licenses\` next to
`MinePractice.exe` on Windows, and `usr/share/doc/minepractice/licenses/`
inside the AppImage on Linux.

Minecraft itself, and the Java runtime it runs on, are not part of these
packages. The launcher downloads them from Mojang when you play.

## In both packages

| Component | Version | License | License text |
| --- | --- | --- | --- |
| [Perspex](https://github.com/AvaloniaUI/Avalonia) (the UI framework; now Avalonia), with our changes listed in [VENDOR.md](VENDOR.md) | 0.1.0-alpha2 | MIT | `Perspex.txt` |
| [Reactive Extensions (Rx)](https://github.com/dotnet/reactive) | 2.2.5 | Apache 2.0 | `Rx.txt` |
| [Serilog](https://github.com/serilog/serilog) | 1.5.9 | Apache 2.0 | `Serilog.txt` |
| [Splat](https://github.com/reactiveui/splat) | 1.6.2 | MIT | `Splat.txt` |
| [Newtonsoft.Json](https://www.newtonsoft.com/json) | 13.0.3 | MIT | `Newtonsoft.Json.txt` |
| [Ruby](https://www.ruby-lang.org) (runs the backend) | 3.4.13 | Ruby License or BSD-2-Clause | `Ruby/` |
| D runtime and standard library (druntime and Phobos, with the zlib inside Phobos), as built by [LDC](https://github.com/ldc-developers/ldc), compiled into `mp-helper` | LDC 1.43.0 | Boost Software License 1.0 (zlib: zlib License) | `LDC.txt` |

## Windows package only

| Component | Version | License | License text |
| --- | --- | --- | --- |
| [ReactiveUI](https://github.com/reactiveui/ReactiveUI) (part of Perspex's Windows backend) | 2015 snapshot | Ms-PL | `ReactiveUI.txt` |
| [SharpDX](https://github.com/sharpdx/SharpDX) (Direct2D for Perspex) | 2.6.3 | MIT | `SharpDX.txt` |
| [.NET Standard facades](https://github.com/dotnet/standard) (`System.Runtime.dll`, `System.IO.dll` and other `System.*.dll` files next to `MinePractice.exe`, from the .NET SDK) | 4.6.25714 | MIT | `dotnet-facades.txt` |
| [RubyInstaller](https://rubyinstaller.org) (the portable Windows build of Ruby, including the libraries it ships, such as OpenSSL) | 3.4.13-1 | BSD-3-Clause, and those libraries' own licenses | `RubyInstaller/` |
| Microsoft Visual C++ runtime (`vcruntime140.dll` in `backend\helper\`, used by `mp-helper.exe`), from the [Visual C++ Redistributable](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist) | 14.52.37025 | Microsoft Visual C++ Redistributable license terms: redistributable with applications | <https://aka.ms/VCRedistLicense> |

`mp-helper.exe` is linked against LDC's Windows system libraries, which are
made from [MinGW-w64](https://www.mingw-w64.org)'s definitions.

The UI runs on the .NET Framework 4.8 that comes with Windows; the facades
let it load libraries built against newer versions of its assemblies.

## Linux package (AppImage) only

The AppImage bundles the Mono runtime (which runs the UI), GTK 2, GTK#
(the C# bindings for GTK) and the libraries they and Ruby need, such as
OpenSSL, as built by Ubuntu 22.04. Their licenses include MIT, LGPL 2.1
(GTK, GLib, Pango, Cairo and friends) and Apache 2.0 (OpenSSL). Each one's
Debian copyright file, which names its license and authors, is included as
`ubuntu/<package>/copyright`. The source code of every one of these packages
is available from Ubuntu: `apt-get source <package>`, or
<https://packages.ubuntu.com> (release "jammy"). The LGPL libraries are
ordinary shared libraries in `usr/lib` inside the AppImage and can be replaced.
