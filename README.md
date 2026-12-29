<div align="center">

<img src="packaging/icons/minepractice.png" alt="" width="112" height="112">

# MinePractice

**A Minecraft launcher you can just open and play.**

![Status](https://img.shields.io/badge/status-early%20development-orange)
[![CI](https://github.com/Bill092738/MinePractice/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Bill092738/MinePractice/actions/workflows/ci.yml)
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

> **Status: early development.** It can download and start any Minecraft
> version, vanilla or with Fabric, Forge, NeoForge or Quilt, offline or with a
> LittleSkin account, and it installs mods and modpacks from Modrinth. It keeps several instances side by side, each with its
> own game folder if you want, and brings Java 25 for current Minecraft (older
> versions get their Java downloaded by the launcher). Microsoft accounts come
> later. See the
> [changelog](CHANGELOG.md) and the
> [roadmap](docs/ROADMAP.md).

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
- [x] **No Java setup.** Java 25 is built in for current Minecraft. Older versions need Java 8, 17 or 21, and the launcher downloads the right one the first time you play them.
- [x] **English and 简体中文.** Switch with the 文 button in the corner.
- [x] **Offline and LittleSkin accounts.** Play offline under any name, or sign in to [LittleSkin](https://littleskin.cn) (or another Yggdrasil-compatible skin server) for your skin, with [authlib-injector](https://github.com/yushijinhun/authlib-injector) downloaded the first time. In **More features**. Microsoft accounts come later.
- [x] **Instances.** Each instance has its own version. They share your worlds, or get a game folder of their own for mods.
- [x] **Server status.** See which of your multiplayer servers are online, with their players and message of the day, or check any address. In **More features**.
- [x] **Reliable downloads.** Parallel downloads with checksum checks and resume, and an optional [BMCLAPI](https://bmclapidoc.bangbang93.com) mirror for faster downloads in mainland China.
- [x] **Mod loaders.** Fabric, Forge, NeoForge or Quilt for an instance, from **Prepare for mods** in Advanced options. The instance gets a game folder of its own, and your worlds are copied there.
- [x] **A command line.** `mp` does what the window does, from a terminal: help for every command, suggestions for typos, lists to choose from with the arrow keys, Chinese, and tab completion for bash, zsh, fish and PowerShell. It offers to put itself on your PATH the first time. See [docs/CLI.md](docs/CLI.md).
- [x] **From Python.** The [`minepractice` package](python/README.md) drives the launcher from a Python program or the REPL.
- [x] **Mods and modpacks.** Search [Modrinth](https://modrinth.com) and add mods with everything they need, or turn a modpack (from Modrinth or a `.mrpack` file) into a new instance. These files come from Modrinth's own servers; how fast that is from mainland China is untested.
- [ ] **Simple packages.** An AppImage on Linux. An MSI on Windows that installs for your user only, so it needs no admin rights.

## Download

Get the latest version from the [website](https://bill092738.github.io/MinePractice/) or the [Releases](https://github.com/Bill092738/MinePractice/releases) page:

| Platform | Package | How to start |
| --- | --- | --- |
| Linux (x86-64) | `MinePractice-<version>-x86_64.AppImage` | Mark it executable (`chmod +x`), then double-click it |
| Windows 10/11 (x64) | `MinePractice-<version>-x64.msi` | Double-click to install, then use the Start menu. **Experimental**: not yet tested on Windows |

Nothing else needs to be installed: the packages bring their own runtimes,
and the launcher downloads Minecraft and the right Java when you play.

The packages aren't code-signed. Windows SmartScreen may say "Windows protected
your PC": choose **More info → Run anyway**.

## Where your data goes

Game versions, Java runtimes, instances, settings and your worlds (in its
`game` folder) all live in one folder:

| Platform | Folder |
| --- | --- |
| Linux | `~/.local/share/minepractice` (or `$XDG_DATA_HOME/minepractice`) |
| Windows | `%APPDATA%\.minepractice` |

Set `MINEPRACTICE_HOME` to use another folder. An instance can keep its worlds
somewhere else: see **Advanced options** in the launcher.

## Architecture

```text
┌──────────────────────┐   JSON lines over stdin/stdout   ┌───────────────────┐
│  UI                  │ ──────────────────────────────▶ │  Backend          │ ──▶ Mojang, LittleSkin, mirrors
│  C#, Perspex         │ ◀────────────────────────────── │  Ruby (`mp`)      │ ──▶ Java ──▶ Minecraft
└──────────────────────┘                                  └─────────┬─────────┘
                                                                    │ one request per run
                                                          ┌─────────▼─────────┐
                                                          │  mp-helper        │ ──▶ Minecraft servers (status)
                                                          │  D, native        │
                                                          └───────────────────┘
```

The UI only displays things. The backend does the work, and it's also a
command-line tool (`mp versions`, ...). The UI starts it as a child process.
For server status and the faces of skins the backend runs mp-helper, a small
native program in D ([D-HELPERS.md](docs/D-HELPERS.md)); without it,
everything else still works.

| Layer | Technology |
| --- | --- |
| UI | C# on .NET Framework 4.8 (Mono on Linux), [Perspex 0.1.0-alpha2](VENDOR.md) (vendored and patched) |
| Backend | Ruby 3.4, standard library only |
| Helper | D, built with [LDC](https://github.com/ldc-developers/ldc); standard library only. Server status, skin faces |
| Protocol | JSON lines, documented in [PROTOCOL.md](docs/PROTOCOL.md) |
| Java | A bundled Java 25 runtime ([Eclipse Temurin](https://adoptium.net)), plus Java 8/17/21 from Mojang, downloaded on demand |
| Packaging | AppImage (built on Ubuntu 22.04) and a per-user MSI, each with a bundled Ruby; see [RELEASING.md](docs/RELEASING.md) |

## Building from source

You only need this to work on MinePractice itself. In short, on Linux:

```sh
dotnet build src/MinePractice/MinePractice.csproj
mono src/MinePractice/bin/Debug/net48/MinePractice.exe
```

See [BUILDING.md](docs/BUILDING.md) for the requirements, tests and configuration,
and [CONTRIBUTING.md](CONTRIBUTING.md) for where each kind of change goes.

## Project structure

```text
.
├── backend/               # Ruby backend and the `mp` command line
│   ├── bin/mp             # Entry point
│   ├── lib/minepractice/  # API, JSON-lines server, Mojang client, paths
│   └── test/              # minitest suite (offline)
├── python/                # the minepractice package for Python, a client of `mp serve`
├── helpers/d/             # mp-helper, the native helper in D (server list and status, skin faces)
├── site/                  # the landing page on GitHub Pages (TypeScript, Carbon)
├── src/MinePractice/      # C# UI: windows, backend client, models
├── docs/                  # Roadmap, protocol, build instructions
├── build/                 # Shared MSBuild settings (net48 on Mono)
└── vendor/
    ├── perspex/           # Perspex 0.1.0-alpha2 UI framework (patched)
    └── nuget/             # NuGet packages, so builds need no network
```

## Limitations

- **No macOS.** Perspex 0.1.0-alpha2 has no macOS backend.
- **Windows is experimental.** The MSI is built on Linux and hasn't been tested on Windows yet.
- **Chinese input** may not show the text being typed (preedit) in the GTK backend.
- **LittleSkin: password only for now.** Signing in through the browser is built in, but waits for LittleSkin's approval.
- **No Microsoft accounts yet.** They need an Azure app and Mojang's approval, so they come after offline and LittleSkin accounts.

## Documentation

| Document | Contents |
| --- | --- |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to contribute: where each kind of change goes (Ruby backend, D helper, C# UI, protocol) |
| [CHANGELOG.md](CHANGELOG.md) | What changed in each release |
| [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) | How we treat each other, and how to report a problem |
| [SECURITY.md](SECURITY.md) | Which versions get security fixes, and how to report a vulnerability privately |
| [ACCESSIBILITY.md](ACCESSIBILITY.md) | What works with assistive technology today, and how to report a barrier |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Releases, milestones and progress |
| [docs/RELEASING.md](docs/RELEASING.md) | How releases and packages are made |
| [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) | Third-party software in the packages, and its licenses |
| [docs/BUILDING.md](docs/BUILDING.md) | Building, running and testing from source |
| [docs/PROTOCOL.md](docs/PROTOCOL.md) | The protocol between UI and backend |
| [docs/D-HELPERS.md](docs/D-HELPERS.md) | mp-helper, the native helper in D |
| [site/README.md](site/README.md) | The landing page and how it is deployed |
| [docs/CLI.md](docs/CLI.md) | Playing from a terminal with `mp` |
| [docs/CLI-UX.md](docs/CLI-UX.md) | How the command line is designed to behave |
| [python/README.md](python/README.md) | The Python package |
| [backend/README.md](backend/README.md) | The backend and its command line |
| [VENDOR.md](VENDOR.md) | Third-party code, its licenses and our changes to it |

## License

MinePractice's own code is released under the [MIT License](LICENSE) © 2026 Bill Zhao.

Third-party code under `vendor/` keeps its own licenses: MIT (Perspex, Newtonsoft.Json, Splat), Ms-PL (the ReactiveUI files), BSD-3-Clause (HTML-Renderer) and Apache 2.0 (Rx, Serilog). [VENDOR.md](VENDOR.md) lists each component, its license and the changes made to it.

MinePractice is not an official Minecraft product and is not affiliated with Mojang or Microsoft.
