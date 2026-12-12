# Roadmap

Each milestone ends with something that works end to end: you can run it and
see the new feature. Milestones are done roughly in order, but anything in
"Side quests" can be picked up at any time.

Targets: **Linux** (AppImage) and **Windows** (MSI). macOS is out of scope:
Perspex 0.1.0-alpha2 has no macOS backend.

## M0: Skeleton ✅

The two halves exist and talk to each other.

- [x] Ruby backend: `mp` CLI, JSON-lines server (`mp serve`), minitest suite.
- [x] `versions.list`: Mojang's version manifest.
- [x] C# UI on Perspex: starts the backend, lists versions, reports errors.
- [x] Protocol written down in [PROTOCOL.md](PROTOCOL.md).

**Done when:** the UI shows Mojang's version list fetched by the backend. ✔

## M1: Launch vanilla Minecraft (offline account)

The core of any launcher.

- [ ] Version details: download and parse a version's JSON (client jar,
      libraries, asset index, Java version, launch arguments).
- [ ] Downloader: parallel downloads, SHA-1 checks, retries, resume, and
      progress reported through the protocol.
- [ ] Libraries: apply OS/architecture `rules`; extract natives for old
      versions (before 1.19).
- [ ] Assets: asset index plus objects (`resources.download.minecraft.net`).
- [ ] Java: find an installed Java, or download Mojang's runtime for the
      version's `javaVersion` (from Mojang's Java runtime manifest).
- [ ] Launch arguments: modern `arguments` (with rules and `${...}`
      placeholders) and legacy `minecraftArguments`.
- [ ] Launch: start the game, stream its log to the UI, report exit/crash.
- [ ] UI: offline player name, Play button, progress bar, log view.

**Done when:** both the latest release and 1.8.9 can be installed and started
from the UI, offline, on Linux.

## M2: Instances and settings

- [ ] Instances: name + version + their own game folder, so saves and mods don't mix.
- [ ] Settings file in the data dir: memory, extra JVM arguments, Java path.
- [ ] Download source: Mojang, or the BMCLAPI mirror (faster in mainland China).
- [ ] Cache the version manifest so the list still works offline.

**Done when:** two instances of different versions can be created, launched
and deleted from the UI.

## M3: Microsoft account login

- [ ] Device code flow: the UI shows a code and a link, and the user signs in
      with their browser. No embedded browser is needed.
- [ ] Token chain: Microsoft → Xbox Live → XSTS → Minecraft services → profile.
- [ ] Store and refresh tokens safely; support signing out.
- [ ] Before starting: register an Azure app (free). New third-party apps must
      also be approved by Mojang to use the Minecraft API, which can take a while.

**Done when:** a real account can sign in and play online.

## M4: Mod loaders

- [ ] Fabric and Quilt (simple: their meta APIs give a ready-made version JSON).
- [ ] NeoForge, then Forge (hard: their installers run "processors" that differ
      between versions).

**Done when:** a Fabric instance with Fabric API starts.

## M5: Content

- [ ] Search and install mods from Modrinth (open API), including dependencies.
- [ ] Import `.mrpack` modpacks.
- [ ] (Optional) CurseForge: needs an API key.

**Done when:** a Modrinth modpack can be imported and launched.

## M6: Packaging

- [ ] Backend as a single binary with Tebako (built on each OS).
- [ ] Linux: AppImage containing Mono, GTK2, the UI and the backend.
- [ ] Windows: convert Perspex's Win32 and Direct2D backends to the SDK build
      and test them on Windows.
- [ ] Windows: per-user MSI (`wixl` from msitools, or WiX in CI). Data in
      `%APPDATA%\.minepractice`.
- [ ] GitHub Actions: build both packages on every tag.

**Done when:** someone without Ruby, Mono or .NET installed can install and run it.

## Side quests

Improvements to the vendored Perspex, done as they're needed:

- [ ] Chinese input: the GTK backend commits text from the input method, but
      doesn't show what's being typed (preedit). Check fcitx.
- [ ] File/folder picker: alpha2 has none. Wrap GTK's `FileChooserDialog`.
- [ ] "Cairo.Pattern is leaking" warnings: the Cairo backend never disposes
      its patterns.
- [ ] Port the upstream unit tests to the SDK build (would catch regressions
      in framework fixes).
