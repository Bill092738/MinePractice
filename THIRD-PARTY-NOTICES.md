# Third-party notices

MinePractice's own code is under the [MIT License](LICENSE). The release
packages also contain the software below, each under its own license. Every
package includes these texts in its `licenses` folder: `licenses\` next to
`MinePractice.exe` on Windows, and `usr/share/doc/minepractice/licenses/`
inside the AppImage on Linux.

Minecraft itself is not part of these packages, and neither are Java 8, 17
and 21, which older versions need: the launcher downloads them from Mojang when
you play. Nor is [authlib-injector](https://github.com/yushijinhun/authlib-injector)
(AGPL 3.0 or later, with an exception for loading it as a Java agent), which
the launcher downloads the first time a skin-server account plays.

## In both packages

| Component | Version | License | License text |
| --- | --- | --- | --- |
| [Perspex](https://github.com/AvaloniaUI/Avalonia) (the UI framework; now Avalonia), with our changes listed in [VENDOR.md](VENDOR.md) | 0.1.0-alpha2 | MIT | `Perspex.txt` |
| [Reactive Extensions (Rx)](https://github.com/dotnet/reactive) | 2.2.5 | Apache 2.0 | `Rx.txt` |
| [Serilog](https://github.com/serilog/serilog) | 1.5.9 | Apache 2.0 | `Serilog.txt` |
| [Splat](https://github.com/reactiveui/splat) | 1.6.2 | MIT | `Splat.txt` |
| [Newtonsoft.Json](https://www.newtonsoft.com/json) | 13.0.3 | MIT | `Newtonsoft.Json.txt` |
| [Ruby](https://www.ruby-lang.org) (runs the backend) | 3.4.13 | Ruby License or BSD-2-Clause | `Ruby/` |
| [Eclipse Temurin](https://adoptium.net) JRE (the Java runtime for current Minecraft; OpenJDK, built by Adoptium) | 25.0.5.1+2 | GPL 2.0 with the Classpath Exception, and the licenses of the libraries OpenJDK includes | `Temurin/` (its `NOTICE` and `legal/` folder) |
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

## Source code of the Java runtime

Temurin is OpenJDK under the GPL 2.0 with the Classpath Exception. Its source
code, for the version in the packages, is at
<https://github.com/adoptium/jdk25u/tree/jdk-25.0.5.1+2>, and the build scripts
at <https://github.com/adoptium/temurin-build>. The packages contain it as
released by Adoptium, unchanged.
