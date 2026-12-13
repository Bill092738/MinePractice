# Building from source

For working on MinePractice. Players don't need any of this: they use the
packages on the Releases page.

Only Linux is supported for development right now. Windows builds need
Perspex's Windows backends ported first (roadmap milestone M6).

## Requirements

| Tool | Version | Used for |
| --- | --- | --- |
| .NET SDK | 8 or newer (tested with 10) | Building the UI and Perspex |
| Mono | 6.12, with its 4.8 reference assemblies | Building against .NET Framework 4.8 and running the UI |
| GTK 2 and GTK# 2 | GTK 2.24, GTK# 2.12 | Perspex's Linux backend |
| Ruby | 3.4 | The backend |
| Bundler, minitest, rake | any recent | Backend tests |
| Docker | any recent | Only for building release packages (see [RELEASING.md](RELEASING.md)) |

NuGet packages come from `vendor/nuget/`, so building needs no network.

### Arch Linux / Artix

This is the tested setup.

```sh
sudo pacman -S --needed mono dotnet-sdk gtk2 ruby
paru -S gtk-sharp-2                                  # from the AUR
gem install --user-install bundler minitest rake
```

`gem --user-install` puts commands in `~/.local/share/gem/ruby/3.4.0/bin`. Add
it to your `PATH` so `bundle` and `rake` work:

```sh
echo 'export PATH="$HOME/.local/share/gem/ruby/3.4.0/bin:$PATH"' >> ~/.bashrc
```

### Other distributions

Install the same tools from the table above. Only Arch and Artix are tested.
If Mono lives somewhere other than `/usr`, pass `-p:MonoPrefix=/your/prefix` to
`dotnet build`.

Debian and Ubuntu (22.04; GTK# 2 is gone from 24.04) keep each GTK# assembly
in its own folder under `/usr/lib/cli/`. The build expects them together, as
on Arch, so link them once (this is what CI does):

```sh
sudo apt-get install --no-install-recommends mono-devel libgtk2.0-cil-dev
sudo mkdir -p /usr/lib/mono/gtk-sharp-2.0
sudo ln -sf /usr/lib/cli/*-sharp-2.0/*.dll /usr/lib/mono/gtk-sharp-2.0/
```

## Build and run

```sh
dotnet build MinePractice.slnx                        # or just src/MinePractice/MinePractice.csproj
mono src/MinePractice/bin/Debug/net48/MinePractice.exe
```

The UI finds the backend in the source tree (`backend/bin/mp`) and runs it with
`ruby`. The backend's stderr shows up in the UI's terminal with a `[backend]`
prefix.

## Development

| Task | Command |
| --- | --- |
| Build everything | `dotnet build MinePractice.slnx` |
| Run the UI | `mono src/MinePractice/bin/Debug/net48/MinePractice.exe` |
| Backend tests | `cd backend && bundle exec rake test` |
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

Without `MINEPRACTICE_BACKEND`, the UI looks for a packaged `backend/mp(.exe)`
next to itself, then for `backend/bin/mp` in any folder above it.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| `DllNotFoundException: libglib-2.0-0.dll` | GTK# was copied into `bin/` without its `.dll.config`. The projects load it from Mono's GAC; check that `gtk-sharp-2` is installed. |
| `Could not find the backend` in the window | Run the UI from inside the repository, or set `MINEPRACTICE_BACKEND`. |
| `Could not start the backend` | `ruby` isn't on `PATH`; set `MINEPRACTICE_RUBY`. |
