# minepractice

A Minecraft launcher built from the ground up, for fun and for learning.
The name is **mine** (Minecraft, and "my own") + **practice**.

- **Backend:** Ruby. It does the launcher's work (Mojang APIs, downloads,
  starting the game) and also works on its own as a command-line tool.
- **UI:** C# on an early alpha of Perspex, the framework that later became
  Avalonia. It is vendored on purpose so the whole stack can be read and changed.
- The UI runs the backend as a child process and they exchange JSON lines
  ([protocol](docs/PROTOCOL.md)).

Targets: Linux (AppImage) and Windows (MSI). macOS is out of scope for now.
Progress and plans: [docs/ROADMAP.md](docs/ROADMAP.md).

## Layout

```
backend/            Ruby backend and `mp` CLI (see backend/README.md)
src/MinePractice/   C# UI
docs/               protocol and roadmap
build/              shared MSBuild settings (building net48 on Mono)
vendor/perspex/     Perspex 0.1.0-alpha2 UI framework (modified; see VENDOR.md)
vendor/nuget/       NuGet packages, so builds need no network
```

## Setup (Arch/Artix)

```sh
sudo pacman -S --needed mono dotnet-sdk gtk2 ruby
paru -S gtk-sharp-2                                  # GTK# 2 bindings, from the AUR
gem install --user-install bundler minitest rake     # backend test tools
```

`gem --user-install` puts commands in `~/.local/share/gem/ruby/3.4.0/bin`.
Add that to your `PATH` to run `bundle` and `rake` directly.

## Running

```sh
dotnet build src/MinePractice/MinePractice.csproj
mono src/MinePractice/bin/Debug/net48/MinePractice.exe
```

`MinePractice.slnx` lists the UI and Perspex projects, for IDEs.

The UI finds the backend in the source tree (`backend/bin/mp`) and runs it
with `ruby`. To use a different one, set `MINEPRACTICE_BACKEND` (and
`MINEPRACTICE_RUBY` for the Ruby interpreter).

The backend alone:

```sh
backend/bin/mp versions
cd backend && bundle exec rake test
```

The 2015 Perspex sample app, to see what the framework can do:

```sh
dotnet build vendor/perspex/samples/TestApplication/TestApplication.csproj
cd vendor/perspex/samples/TestApplication/bin/Debug/net48 && mono TestApplication.exe
```
