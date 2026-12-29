# Roadmap

Each milestone ends with something that works end to end: you can run it and
see the new feature. Milestones are done roughly in order, but anything in
"Side quests" can be picked up at any time.

The guiding goal: **a first-time player never has to install or configure
anything**, Java included.

Targets: **Linux** (AppImage) and **Windows** (MSI). macOS is out of scope:
Perspex 0.1.0-alpha2 has no macOS backend.

## Releases

Work ships in small releases (see [RELEASING.md](RELEASING.md)). Each one
finishes one or two milestones below and goes all the way to the packages:

| Release | Contents | Status |
| --- | --- | --- |
| 0.1 | M0 + M1: pick a version and play, offline. First AppImage; MSI experimental | Released |
| 0.2 | M2: instances and settings. MSI still experimental | Released |
| 0.2.2 | Side quest: 简体中文 UI | Released |
| 0.2.3 | Side quest: More features menu, with server status (mp-helper, in D) | Released |
| 0.3 | M6: Java 25 comes with the launcher, so current Minecraft needs no Java download | Released |
| 0.4 | M3: Optional Third party accounts. Signing in to LittleSkin with a password works; through the browser waits for LittleSkin's approval | Pending |
| 0.4.2 | Side quest: new logo, and About MinePractice in Advanced options | Released |
| 0.5 | M4: Fabric and Quilt, then NeoForge and Forge | 0.5.0 released with Fabric and Quilt |
| 0.5.3 | Side quest: the `mp` command line to the standard in [CLI-UX.md](CLI-UX.md), and the Python package | Released |
| 0.5.4 | Side quest: shader loaders (Iris + Sodium and OptiFine) | Released |
| 0.6 | M4 complete: custom folder world copy, NeoForge and Forge (modern + legacy) | Released |
| 0.7 | M5: Modrinth mods and modpacks | Released |
| 0.7.1 | Groundwork for M7: signing in with Microsoft, switched off until it is approved | Released |
| later | M7: Microsoft accounts | Waits for the application |

M6 was moved up to 0.3, before M3: the launcher's own page and README say it
brings its own Java, and until 0.3 it downloaded even Java 25 on first play.

Between milestones, patch releases (0.2.2, ...) ship fixes and side quests;
see [RELEASING.md](RELEASING.md#versions). The order can change between
releases; that's the point of releasing often.

## M0: Skeleton ✅

The two halves exist and talk to each other.

- [x] Ruby backend: `mp` CLI, JSON-lines server (`mp serve`), minitest suite.
- [x] `versions.list`: Mojang's version manifest.
- [x] C# UI on Perspex: starts the backend, lists versions, reports errors.
- [x] Protocol written down in [PROTOCOL.md](PROTOCOL.md).

**Done when:** the UI shows Mojang's version list fetched by the backend. ✔

## M1: Launch vanilla Minecraft (offline account) ✅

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
- [x] UI: player name, Play button, progress bar, log view; the version list
      shows which versions are installed and has a loading bar.
- [x] Installed versions launch offline (the version file and Java are reused).

**Done when:** both the latest release and 1.8.9 can be installed and started
from the UI, offline, on a machine without Java installed. ✔ (26.4 on Java 25
and 1.8.9 on Java 8, using only the launcher's own runtimes; checked on Linux.)

## M2: Instances and settings ✅

Simple by default: everything a player doesn't need sits in one Advanced
options dialog.

- [x] Instances: a name and a version. They share one game folder by default
      (0.1's `game/`, so existing worlds carry over). In Advanced options an
      instance can get a folder of its own, for mods or worlds kept apart, or
      any folder the player names. A first-time player gets an instance of
      the latest release, so Play works right away.
- [x] Settings file in the data dir (`settings.json`): player name, memory,
      extra JVM arguments and download source. Each instance can name its
      own Java for advanced users; by default the launcher still picks and
      downloads the Java each version needs.
- [x] Download source: Mojang, or the BMCLAPI mirror (faster in mainland
      China), with Mojang as the fallback for any file the mirror can't serve.
- [x] Cache the version manifest so the list still works offline.

**Done when:** two instances of different versions can be created, launched
and deleted from the UI. ✔ (Checked on Linux in the smoke-test container.)

## M6: Packaging ✅

Done out of order, as 0.3: everything a first-time player needs is in the
package.

- [x] Bundle a Java 25 runtime (a JRE, not a full JDK) from Eclipse Temurin,
      which may be redistributed, so current Minecraft starts on first launch
      without downloading Java. Java 8, 17 and 21 still download on demand
      (M1). The game runs a copy in the data dir, so it keeps running when the
      launcher (and the AppImage's files) go away.
- [x] Backend shipped with a bundled Ruby: built from source for the
      AppImage, RubyInstaller's portable build for the MSI. (Tebako, which
      makes a single binary but must build Ruby on each OS, stays an option.)
- [x] Linux: AppImage containing Mono, GTK2, the UI and the backend, built on
      Ubuntu 22.04 and smoke-tested in a clean Fedora (`packaging/test-appimage.sh`).
- [x] Windows: port Perspex's Win32 and Direct2D backends to the SDK build.
- [x] Windows: per-user MSI built with `wixl`. Installs without admin rights;
      data in `%APPDATA%\.minepractice`. Experimental until tested on Windows
      (M3).
- [x] Third-party notices: `THIRD-PARTY-NOTICES.md` and the license texts of
      everything bundled ship in both packages, Temurin's included.
- [x] GitHub Actions: build, test and publish both packages on every tag
      (`release.yml`, since 0.2).

**Done when:** someone with nothing installed (no Java, Ruby, Mono or .NET
SDK) can install and play current Minecraft without the launcher downloading
a Java first.

## M3: LittleSkin and other skin servers

Accounts with skins, without needing Microsoft or Mojang.

- [x] Yggdrasil login (the protocol LittleSkin and similar skin servers
      speak): sign in, pick a profile, refresh and sign out. The password is
      used once to sign in and never stored.
- [x] Signing in through the browser (Yggdrasil Connect, OAuth device
      code), where the server offers it.
- [ ] **Pending:** signing in to LittleSkin through the browser. The OAuth
      app is registered (client id 1811, in `Yggdrasil::CLIENT_IDS`), but
      LittleSkin still has to put it on its device code flow whitelist, which
      is asked for by email, and later take it out of test mode. Until then
      the launcher offers the password only there; the browser button turns on
      by itself once LittleSkin allows it. Then test it for real.
- [x] authlib-injector: download it (with a checksum check) and add it as a
      Java agent at launch, so the game uses the skin server. License: AGPL
      3.0 with an exception for loading it as a Java agent; it is downloaded,
      not shipped.
- [x] LittleSkin as a built-in preset, plus any server by URL.
- [x] UI: account list, add/remove accounts, choose the one Play uses (in
      More features, with skin faces from mp-helper).
- [ ] Windows: test the MSI and the Win32/Direct2D UI on Windows by hand, and
      drop "experimental" (moved here from M6).

**Done when:** a LittleSkin account can sign in and its skin shows in game.

## M4: Mod loaders ✅

- [x] Fabric and Quilt (simple: their meta APIs give a ready-made version JSON).
      Opt-in per instance (**为添加模组作准备** in Advanced options), with
      the instance's worlds copied into a game folder of its own. Design and
      plan: [MOD-LOADERS.md](MOD-LOADERS.md).
- [x] Shader loaders: Iris (+ Sodium) and OptiFine (**为添加光影作准备**, 0.5.4).
- [x] Copying an instance's worlds to or from a custom folder (0.6.0).
- [x] NeoForge and Forge (modern `1.13+` processors and legacy `<= 1.12.2`
      `versionInfo`, 0.6.0).

**Done when:** a Fabric instance with Fabric API starts.

## M5: Content ✅

Design: [CONTENT.md](CONTENT.md).

- [x] Search and install mods from Modrinth (open API), including dependencies.
- [x] Import `.mrpack` modpacks.
- [ ] (Optional) CurseForge: needs an API key.

**Done when:** a Modrinth modpack can be imported and launched. ✔ (Fabulously
Optimized 6.5.0, checked on Linux with software rendering.)

## M7: Microsoft accounts

Deliberately last: it needs paperwork, not just code. The code is ready since
0.7.1; [MICROSOFT.md](MICROSOFT.md) says what to apply for and how to turn it on.

- [ ] Register an Azure app (free), and get Mojang's approval for the
      Minecraft API. New third-party apps must apply, and that can take a while.
- [x] Device code flow: the UI shows a code and a link, and the user signs in
      with their browser. No embedded browser is needed.
- [x] Token chain: Microsoft → Xbox Live → XSTS → Minecraft services → profile.
- [x] Store and refresh tokens safely; support signing out.
- [ ] Try it with a real account.

**Done when:** a real Microsoft account can sign in and play on online servers.

## Side quests

Anything here can be picked up between milestones:

- [x] Simplified Chinese UI (in the style of "微软式中文"), switched with the 文
      button in the corner. All UI text lives in `src/MinePractice/Strings.cs`.
- [x] The `mp` command line, made pleasant to use ([CLI-UX.md](CLI-UX.md)):
      help per command, suggestions, confirmations, arrow-key lists,
      Chinese, completions and PATH setup; and `minepractice` for Python,
      over the protocol's 2.1 handshake.
- [x] More features menu, for extras kept off the main window. First entry:
      server status (the instance's multiplayer list, or any address), done
      by mp-helper, a native helper in D ([D-HELPERS.md](D-HELPERS.md)).

Improvements to the vendored Perspex, done as they're needed:

- [ ] Chinese input: the GTK backend commits text from the input method, but
      doesn't show what's being typed (preedit). Check fcitx.
- [x] File picker: alpha2 has none, so `FilePicker.cs` wraps GTK's
      `FileChooserDialog` and Windows' common dialog (untested there).
- [ ] Folder picker, for custom game folders.
- [x] "Cairo.Pattern is leaking" warnings: the Cairo backend never disposed
      its patterns. Fixed (VENDOR.md, change 5).
- [ ] Port the upstream unit tests to the SDK build (would catch regressions
      in framework fixes).
