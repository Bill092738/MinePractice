# Building from source

For working on MinePractice. Players don't need any of this: they use the
packages on the Releases page.

Linux is the main development platform. Building on Windows is
**experimental**: the steps below are untested on Windows. The Windows MSI is
built on Linux.

## Requirements

| Tool | Version | Used for |
| --- | --- | --- |
| .NET SDK | 8 or newer (tested with 8 and 10) | Building the UI and Perspex |
| Mono (Linux only) | 6.8 or newer, with .NET Framework 4.x reference assemblies | Building against .NET Framework 4.8 and running the UI |
| GTK 2 and GTK# 2 (Linux only) | GTK 2.24, GTK# 2.12 | Perspex's Linux backend |
| Ruby | 3.4 (the backend itself runs on 3.2 or newer) | The backend |
| Bundler, minitest, rake | any recent | Backend tests |
| [LDC](https://github.com/ldc-developers/ldc) and dub | LDC 1.43 (the packages use the version pinned in `packaging/ldc.sh`) | mp-helper, the native helper for Server status ([D-HELPERS.md](D-HELPERS.md)). Optional: without it, the launcher works and shows Server status as unavailable |
| Docker | any recent | Only for building release packages (see [RELEASING.md](RELEASING.md)) |

NuGet packages come from `vendor/nuget/`, so building needs no network.

`gem install --user-install` (used below) puts `bundle` and `rake` in your
own gem folder. Add this line to `~/.bashrc` so they're on your `PATH`, on
any distribution:

```sh
export PATH="$(ruby -e 'print Gem.user_dir')/bin:$PATH"
```

If `bundle install` says it can't write to the system's gem folder, keep the
backend's gems in the project instead (`backend/vendor/bundle/`, ignored by
git), once:

```sh
cd backend && bundle config set --local path vendor/bundle
```

### Arch Linux / Artix

```sh
sudo pacman -S --needed mono dotnet-sdk gtk2 ruby ldc dub
paru -S gtk-sharp-2                                  # from the AUR
gem install --user-install bundler minitest rake
```

Then build as in [Build and run](#build-and-run).

### Ubuntu

Ubuntu **22.04** is the setup CI and the AppImage build use. Ubuntu 24.04
and newer no longer have GTK# 2: see [below](#ubuntu-2404-and-newer). Debian
is untested.

```sh
sudo apt-get install --no-install-recommends dotnet-sdk-8.0 mono-devel libgtk2.0-cil-dev
```

Ubuntu keeps each GTK# assembly in its own folder under `/usr/lib/cli/`. The
build expects them together, as on Arch, so link them once:

```sh
sudo mkdir -p /usr/lib/mono/gtk-sharp-2.0
sudo ln -sf /usr/lib/cli/*-sharp-2.0/*.dll /usr/lib/mono/gtk-sharp-2.0/
```

Ubuntu 22.04's Ruby is 3.0, which is too old. Install Ruby 3.4 with a Ruby
version manager such as [rbenv](https://github.com/rbenv/rbenv) (with
ruby-build) or [mise](https://mise.jdx.dev). Then
`gem install --user-install bundler minitest rake`.

Install LDC as described in [LDC without a package](#ldc-without-a-package).

#### Ubuntu 24.04 and newer

Tested on Ubuntu 26.04. Its .NET, Mono (with the 4.8 reference assemblies),
GTK 2 and Ruby (3.3, which runs the backend and its tests) work; only GTK# 2
is missing. Take Ubuntu 22.04's, with Docker, and put it where Mono and the
build look for it:

```sh
sudo apt-get install --no-install-recommends dotnet-sdk-10.0 mono-devel libgtk2.0-0t64 ruby
mkdir -p /tmp/gtk-sharp && cd /tmp/gtk-sharp
docker run --rm -v "$PWD:/out" ubuntu:22.04 sh -c \
  'apt-get update -qq && cd /out && apt-get download libglib2.0-cil libgtk2.0-cil && chown "$(stat -c %u:%g /out)" *.deb'
for deb in *.deb; do dpkg-deb -x "$deb" root; done
sudo cp -a root/usr/lib/cli/. /usr/lib/cli/
for dll in /usr/lib/cli/*-2.0/*.dll; do sudo gacutil -i "$dll"; done
sudo mkdir -p /usr/lib/mono/gtk-sharp-2.0
sudo ln -sf /usr/lib/cli/*-sharp-2.0/*.dll /usr/lib/mono/gtk-sharp-2.0/
```

GTK#'s assemblies are plain .NET code, and its small glue libraries only
need GTK 2, so 22.04's run on newer releases. apt doesn't know about them:
to remove them, `sudo gacutil -u` each assembly (`atk-sharp`, `gdk-sharp`,
`glib-sharp`, `gtk-dotnet`, `gtk-sharp`, `pango-sharp`) and delete
`/usr/lib/cli/*-2.0/` and `/usr/lib/mono/gtk-sharp-2.0/`.

### Fedora

Tested on Fedora 45.

```sh
sudo dnf install mono-devel gtk-sharp2-devel dotnet-sdk-10.0 ruby rubygem-json
gem install --user-install bundler minitest rake
```

Fedora splits `json` out of Ruby, hence `rubygem-json`. For LDC, see
[LDC without a package](#ldc-without-a-package).

Fedora's Mono has no 4.8 reference assemblies, only up to 4.7.1, and those
lack the facades Perspex needs. Build against Mono's own 4.5 assemblies
instead, which Mono uses for every 4.x target:

```sh
dotnet build -p:FrameworkPathOverride=/usr/lib/mono/4.5 src/MinePractice/MinePractice.csproj
```

This works for the Linux (GTK) build only. The Windows build
(`-p:PerspexBackend=win32`), and so `packaging/build-msi.sh`, fail on Fedora:
the facade versions there don't match the ones the Windows build ships (see
`build/windows-facades.targets`). Build the MSI on Ubuntu 22.04 or Arch.

### Other distributions

Install the tools from the table above. If Mono lives somewhere other than
`/usr`, pass `-p:MonoPrefix=/your/prefix` to `dotnet build`. If Mono has no
`lib/mono/4.8-api`, use `-p:FrameworkPathOverride=<prefix>/lib/mono/4.5`, as
on Fedora.

### LDC without a package

On any Linux distribution, `packaging/ldc.sh` can unpack the LDC release the
packages are built with (checksum-checked, about 100 MB) into your home
folder. It includes dub:

```sh
LDC_CACHE=~/.cache/ldc LDC_DIR=~/.local/ldc2-1.43.0 bash -c 'source packaging/ldc.sh && ldc_install'
export PATH="$HOME/.local/ldc2-1.43.0/bin:$PATH"     # add this to ~/.bashrc
```

### Windows (experimental, untested)

No Mono or GTK is needed: on Windows the UI builds with Perspex's Win32 and
Direct2D backend and runs on the .NET Framework 4.8 that comes with Windows
10/11.

1. Install the [.NET SDK](https://dotnet.microsoft.com/download) (8 or newer)
   and the **.NET Framework 4.8 Developer Pack** (its reference assemblies).
   The SDK can't download them by itself here, because `nuget.config` only
   allows the packages in `vendor/nuget/`.
2. Install Ruby 3.4 from [RubyInstaller](https://rubyinstaller.org) (no
   Devkit needed), then `gem install bundler minitest rake`. For Server
   status, also install [LDC](https://github.com/ldc-developers/ldc/releases)
   (it includes dub) and Visual Studio's C++ build tools, and run
   `dub build` in `helpers\d`.
3. Build and run, in PowerShell:

   ```powershell
   dotnet build src\MinePractice\MinePractice.csproj
   src\MinePractice\bin\Debug\net48\MinePractice.exe
   ```

   The UI finds `backend\bin\mp` in the source tree and runs it with `ruby`,
   which must be on `PATH` (or set `MINEPRACTICE_RUBY`).

Things that don't work on Windows yet:

- The packaging scripts. They need bash and Docker; build the AppImage and
  the MSI on Linux.
- The backend tests may not all pass. Some use symlinks and POSIX process
  groups.

## Build and run

```sh
dotnet build MinePractice.slnx                        # or just src/MinePractice/MinePractice.csproj
(cd helpers/d && dub build)                           # mp-helper, for Server status
mono src/MinePractice/bin/Debug/net48/MinePractice.exe
```

The UI finds the backend in the source tree (`backend/bin/mp`) and runs it with
`ruby`. The backend finds mp-helper in `helpers/d/bin/`. The backend's stderr
shows up in the UI's terminal with a `[backend]` prefix.

## Development

| Task | Command |
| --- | --- |
| Build everything | `dotnet build MinePractice.slnx` (the app plus the Perspex projects it doesn't use, such as HtmlRenderer for the sample) |
| Run the UI | `mono src/MinePractice/bin/Debug/net48/MinePractice.exe` |
| Backend tests | `cd backend && bundle exec rake test` (with mp-helper built, this also tests the real helper) |
| Helper tests | `cd helpers/d && dub test` |
| Build the helper | `cd helpers/d && dub build` (`bin/mp-helper`) |
| Use the backend directly | `backend/bin/mp versions`, `backend/bin/mp help` |
| Install and play without the UI | `backend/bin/mp instances create 1.21.4`, then `backend/bin/mp launch 1.21.4 --name Steve` |
| Talk the protocol by hand | `echo '{"id":1,"method":"hello"}' \| backend/bin/mp serve` |
| Perspex's 2015 sample app | see below |
| Build and test the release packages | `packaging/build-appimage.sh`, `packaging/build-msi.sh`, `packaging/test-appimage.sh` (see [RELEASING.md](RELEASING.md)) |
| Build the UI for Windows (on Linux) | `dotnet build -p:PerspexBackend=win32 src/MinePractice/MinePractice.csproj` |

The backend tests run offline: they use a fake HTTP client and fixtures. See
[backend/README.md](../backend/README.md) for how the backend is organized.

### Perspex's sample app

It shows what the vendored framework can do, so it's handy to check before
building a new screen:

```sh
dotnet build vendor/perspex/samples/TestApplication/TestApplication.csproj
cd vendor/perspex/samples/TestApplication/bin/Debug/net48
mono TestApplication.exe        # from this folder: it loads images by relative path
```

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `MINEPRACTICE_HOME` | per OS, see the README | Where the launcher keeps its data |
| `MINEPRACTICE_BACKEND` | found automatically | Backend to run: a packaged executable, or a script starting with `#!` (run with Ruby) |
| `MINEPRACTICE_RUBY` | `ruby` | Ruby interpreter used for backend scripts |
| `MINEPRACTICE_BUNDLED_JAVA` | `backend/java` (the MSI); the AppImage sets it | A Java home (with a `release` file) to use as the bundled Java. From the source tree there is none, and every Java is downloaded from Mojang |
| `MINEPRACTICE_HELPER` | found automatically | mp-helper to use. Otherwise the backend looks in `backend/helper/` (the packages), then `helpers/d/bin/` (the source tree) |
| `MINEPRACTICE_CLI_DIR` | the MSI's `mp.cmd` sets it | The folder `mp` is in, which `mp` offers to put on PATH on its first run in a terminal. Unset in a source checkout, so nothing is offered there |
| `MINEPRACTICE_APPIMAGE_MP` | AppRun sets it for `MinePractice.AppImage mp` | Tells `mp` it runs from the AppImage (`APPIMAGE`), so it offers a `~/.local/bin/mp` that starts it |
| `NO_COLOR` | unset | Set to anything: `mp` prints no colors ([no-color.org](https://no-color.org)); so does `--no-color` |
| `LANG`, `LC_ALL`, `LC_MESSAGES` | the system's | `mp` speaks Chinese for `zh*` locales; without one, the language chosen in the window; `--lang` overrides both |
| `MINEPRACTICE_MP` | `mp` on PATH | The Python package: the `mp` command to start |

Without `MINEPRACTICE_BACKEND`, the UI looks for a packaged `backend/mp(.exe)`
next to itself, then for `backend/bin/mp` in any folder above it.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| `DllNotFoundException: libglib-2.0-0.dll` | GTK# was copied into `bin/` without its `.dll.config`. The projects load it from Mono's GAC; check that `gtk-sharp-2` is installed. |
| `Could not find the backend` in the window | Run the UI from inside the repository, or set `MINEPRACTICE_BACKEND`. |
| `Could not start the backend` | `ruby` isn't on `PATH`; set `MINEPRACTICE_RUBY`. |
| More features shows Server status as not available | mp-helper isn't built (`cd helpers/d && dub build`), or was built before a version change; the reason says which. |
