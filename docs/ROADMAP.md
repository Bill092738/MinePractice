# Roadmap

Each milestone ends with something that works end to end: you can run it and
see the new feature. Milestones are done roughly in order, but anything in
"Side quests" can be picked up at any time.

The guiding goal: **a first-time player never has to install or configure
anything**, Java included.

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

- [x] Version details: download and parse a version's JSON (client jar,
      libraries, asset index, Java version, launch arguments).
- [x] Downloader: parallel downloads over kept-alive connections, SHA-1
      checks, retries, resume, and progress reported through the protocol.
- [x] Libraries: apply OS/architecture `rules`; extract natives for old
      versions (before 1.19) with a small ZIP reader of our own.
- [x] Assets: asset index plus objects (`resources.download.minecraft.net`),
      including the "virtual" layout of very old versions.
- [x] Java, managed by the launcher: each version's JSON names the Java it
      needs (`javaVersion`). Today that is 25 for 26.x, 21 for 1.20.5–1.21.x,
      17 for 1.17–1.20.4 and 8 for 1.16 and older. Missing runtimes are
      downloaded into the data dir from Mojang's Java runtime manifest, the
      same source the official launcher uses. The system's Java isn't used, so
      a wrong Java version can't break a launch.
- [x] Offline account: any player name, with the standard offline UUID
      (derived from `OfflinePlayer:<name>`).
- [x] Launch arguments: modern `arguments` (with rules and `${...}`
      placeholders) and legacy `minecraftArguments`, plus Mojang's log4j
      configuration (which also guards against Log4Shell).
- [x] Launch: the game runs in its own process group and logs to a file, so
      it survives the launcher closing; its XML log is parsed and streamed to
      the UI, and the exit code is reported.
- [x] CLI: `mp install VERSION`, `mp launch VERSION --name NAME`.
- [x] UI: player name, Play button, progress bar, log view.
- [x] Installed versions launch offline (the version file and Java are reused).

**Done when:** both the latest release and 1.8.9 can be installed and started
from the UI, offline, on a machine without Java installed.

Status: installing and launching 26.4 (Java 25) and 1.8.9 (Java 8) works from
the CLI, using only the launcher's own Java runtimes, and the UI's backend
client was tested against the real backend. Still to do: a full click-through
of Play in the UI.

## M2: Instances and settings

- [ ] Instances: name + version + their own game folder, so saves and mods don't mix.
- [ ] Settings file in the data dir: memory, extra JVM arguments, and an
      optional custom Java for advanced users.
- [ ] Download source: Mojang, or the BMCLAPI mirror (faster in mainland China).
- [ ] Cache the version manifest so the list still works offline.

**Done when:** two instances of different versions can be created, launched
and deleted from the UI.

## M3: LittleSkin and other skin servers

Accounts with skins, without needing Microsoft or Mojang.

- [ ] Yggdrasil login (the protocol LittleSkin and similar skin servers
      speak): sign in, pick a profile, refresh and sign out. The password is
      used once to sign in and never stored.
- [ ] authlib-injector: download it (with a checksum check) and add it as a
      Java agent at launch, so the game uses the skin server. Check its
      license before shipping.
- [ ] LittleSkin as a built-in preset, plus any server by URL.
- [ ] UI: account list, add/remove accounts, choose one per launch.

**Done when:** a LittleSkin account can sign in and its skin shows in game.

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

- [ ] Bundle a Java 25 runtime (a JRE, not a full JDK) from Eclipse Temurin,
      which may be redistributed, so current Minecraft starts on first launch
      without downloading Java. Java 8, 17 and 21 still download on demand
      (M1).
- [ ] Backend as a single binary with Tebako (built on each OS).
- [ ] Linux: AppImage containing Mono, GTK2, the UI, the backend and Java.
- [ ] Windows: port Perspex's Win32 and Direct2D backends to the SDK build
      and test them on Windows.
- [ ] Windows: per-user MSI (`wixl` from msitools, or WiX in CI). Installs
      without admin rights; data in `%APPDATA%\.minepractice`.
- [ ] Third-party notices: ship a `THIRD-PARTY-NOTICES` file in both packages
      with the license texts of everything bundled (Perspex and its
      dependencies, Mono and GTK in the AppImage, the Temurin Java runtime).
- [ ] GitHub Actions: build both packages on every tag.

**Done when:** someone with nothing installed (no Java, Ruby, Mono or .NET
SDK) can install and play.

## M7: Microsoft accounts

Deliberately last: it needs paperwork, not just code.

- [ ] Register an Azure app (free), and get Mojang's approval for the
      Minecraft API. New third-party apps must apply, and that can take a while.
- [ ] Device code flow: the UI shows a code and a link, and the user signs in
      with their browser. No embedded browser is needed.
- [ ] Token chain: Microsoft → Xbox Live → XSTS → Minecraft services → profile.
- [ ] Store and refresh tokens safely; support signing out.

**Done when:** a real Microsoft account can sign in and play on online servers.

## Side quests

Improvements to the vendored Perspex, done as they're needed:

- [ ] Chinese input: the GTK backend commits text from the input method, but
      doesn't show what's being typed (preedit). Check fcitx.
- [ ] File/folder picker: alpha2 has none. Wrap GTK's `FileChooserDialog`.
- [ ] "Cairo.Pattern is leaking" warnings: the Cairo backend never disposes
      its patterns.
- [ ] Port the upstream unit tests to the SDK build (would catch regressions
      in framework fixes).
