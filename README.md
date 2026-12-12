<div align="center">

# MinePractice

**A Minecraft launcher you can just open and play. No "install Java first".**

![Status](https://img.shields.io/badge/status-early%20development-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Ruby](https://img.shields.io/badge/backend-Ruby%203.4-cc342d)
![C#](https://img.shields.io/badge/UI-C%23%20%C2%B7%20Perspex%200.1-512bd4)
![Platforms](https://img.shields.io/badge/platforms-Linux%20%C2%B7%20Windows-2e7d32)

</div>

MinePractice is a launcher for Minecraft: Java Edition on Linux and Windows. It
is meant for players who don't want to learn how their computer works before
they can play: download it, open it, pick a version, press Play. It brings its
own Java and fetches the right one for older versions by itself, so there is
nothing else to install.

The name is *mine* (Minecraft, and "my own") + *practice*. It is also a
learning project: the UI runs on an early version of the framework that later
became Avalonia, which lives in this repository and gets fixed as needed.

> **Status: early development.** Nothing is released yet. Today the launcher
> can download and start any vanilla Minecraft version with an offline
> account, fetching the right Java by itself (milestone M1). Instances and
> settings are next (M2). See the [roadmap](docs/ROADMAP.md).

## Contents

- [Features](#features)
- [Download](#download)
- [Where your data goes](#where-your-data-goes)
- [Architecture](#architecture)
- [Building from source](#building-from-source)
- [Project structure](#project-structure)
- [Limitations](#limitations)
- [Documentation](#documentation)
- [License](#license)

## Features

Planned features. Checked ones work today.

- [x] **Version list.** Every Minecraft release, snapshot and old beta/alpha, straight from Mojang.
- [ ] **No Java setup.** Java 25 is built in for current Minecraft. Older versions need Java 8, 17 or 21, and the launcher downloads the right one the first time you play them.
- [ ] **Offline and LittleSkin accounts.** Play offline under any name, or sign in to [LittleSkin](https://littleskin.cn) (or another Yggdrasil-compatible skin server) for skins. Microsoft accounts come later.
- [ ] **Instances.** Each instance has its own version, saves, mods and settings.
- [ ] **Reliable downloads.** Parallel downloads with checksum checks and resume, and an optional [BMCLAPI](https://bmclapidoc.bangbang93.com) mirror for faster downloads in mainland China.
- [ ] **Mods and modpacks.** Fabric, Quilt, NeoForge and Forge; mods and `.mrpack` modpacks from [Modrinth](https://modrinth.com).
- [ ] **Simple packages.** An AppImage on Linux. An MSI on Windows that installs for your user only, so it needs no admin rights.

## Download

No release yet. Once there is one, it will be on the [Releases](https://github.com/Bill092738/MinePractice/releases) page:

| Platform | Package | How to start |
| --- | --- | --- |
| Linux (x86-64) | `MinePractice-x86_64.AppImage` | Mark it executable (`chmod +x`), then double-click it |
| Windows 10/11 | `MinePractice.msi` | Double-click to install, then use the Start menu |

The packages aren't code-signed. Windows SmartScreen may say "Windows protected
your PC": choose **More info → Run anyway**.

## Where your data goes

Game versions, Java runtimes, instances and settings all live in one folder:

| Platform | Folder |
| --- | --- |
| Linux | `~/.local/share/minepractice` (or `$XDG_DATA_HOME/minepractice`) |
| Windows | `%APPDATA%\.minepractice` |

Set `MINEPRACTICE_HOME` to use another folder.

## Architecture

```text
┌──────────────────────┐   JSON lines over stdin/stdout   ┌───────────────────┐
│  UI                  │ ───────────────────────────────▶ │  Backend          │ ──▶ Mojang, LittleSkin, mirrors
│  C#, Perspex         │ ◀─────────────────────────────── │  Ruby (`mp`)      │ ──▶ Java ──▶ Minecraft
└──────────────────────┘                                  └───────────────────┘
```

The UI only displays things. The backend does the work, and it's also a
command-line tool (`mp versions`, ...). The UI starts it as a child process.

| Layer | Technology |
| --- | --- |
| UI | C# on .NET Framework 4.8 (Mono on Linux), [Perspex 0.1.0-alpha2](VENDOR.md) (vendored and patched) |
| Backend | Ruby 3.4, standard library only |
| Protocol | JSON lines, documented in [PROTOCOL.md](docs/PROTOCOL.md) |
| Java | A bundled Java 25 runtime, plus Java 8/17/21 downloaded on demand (planned) |
| Packaging | AppImage and MSI; the backend becomes a single binary with Tebako (planned) |

## Building from source

You only need this to work on MinePractice itself. In short, on Linux:

```sh
dotnet build src/MinePractice/MinePractice.csproj
mono src/MinePractice/bin/Debug/net48/MinePractice.exe
```

See [BUILDING.md](docs/BUILDING.md) for the requirements, tests and configuration.

## Project structure

```text
.
├── backend/               # Ruby backend and the `mp` command line
│   ├── bin/mp             # Entry point
│   ├── lib/minepractice/  # API, JSON-lines server, Mojang client, paths
│   └── test/              # minitest suite (offline)
├── src/MinePractice/      # C# UI: windows, backend client, models
├── docs/                  # Roadmap, protocol, build instructions
├── build/                 # Shared MSBuild settings (net48 on Mono)
└── vendor/
    ├── perspex/           # Perspex 0.1.0-alpha2 UI framework (patched)
    └── nuget/             # NuGet packages, so builds need no network
```

## Limitations

- **No macOS.** Perspex 0.1.0-alpha2 has no macOS backend.
- **No Windows build yet.** Perspex's Windows backends still have to be ported to the new build (milestone M6).
- **Chinese input** may not show the text being typed (preedit) in the GTK backend.
- **No Microsoft accounts yet.** They need an Azure app and Mojang's approval, so they come after offline and LittleSkin accounts.

## Documentation

| Document | Contents |
| --- | --- |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Milestones and progress |
| [docs/BUILDING.md](docs/BUILDING.md) | Building, running and testing from source |
| [docs/PROTOCOL.md](docs/PROTOCOL.md) | The protocol between UI and backend |
| [backend/README.md](backend/README.md) | The backend and its command line |
| [VENDOR.md](VENDOR.md) | Third-party code, its licenses and our changes to it |

## License

MinePractice's own code is released under the [MIT License](LICENSE) © 2026 Bill Zhao.

Third-party code under `vendor/` keeps its own licenses: MIT (Perspex, Newtonsoft.Json, Splat), Ms-PL (the ReactiveUI files), BSD-3-Clause (HTML-Renderer) and Apache 2.0 (Rx, Serilog). [VENDOR.md](VENDOR.md) lists each component, its license and the changes made to it.

MinePractice is not an official Minecraft product and is not affiliated with Mojang or Microsoft.
