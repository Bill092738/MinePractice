# Changelog

Notable changes to MinePractice, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/): while the version starts with 0,
anything may still change between releases. Minor versions finish a roadmap
milestone; patch versions bring fixes and smaller additions
([RELEASING.md](docs/RELEASING.md#versions)).

## [Unreleased]

## [0.7.1] - 2026-12-29

Groundwork for Microsoft accounts. Nothing changes for players yet.

### Added

- Signing in with a Microsoft account is built in but switched off: Microsoft
  and Mojang have to approve MinePractice first. What is ready and what is
  missing is in [docs/MICROSOFT.md](docs/MICROSOFT.md).
- Protocol version 2.4 (`accounts.login_microsoft`, and `microsoft_accounts`
  in `features.list`), and `accounts.login_microsoft` in the Python package.

## [0.7.0] - 2026-12-29

Mods and modpacks from Modrinth (M5).

### Added

- **Modpacks**: **From a modpack** in New instance finds one on Modrinth or
  opens a `.mrpack` file, and makes a new instance of it, with its mod loader,
  mods and settings. Optional files are yours to tick. Cancelling or a failed
  download leaves nothing behind.
- **Mods**: **Manage mods** in Advanced options lists an instance's mods, also
  ones you added by hand, turns them on and off and removes them. **Add mods**
  searches Modrinth for mods that fit, and brings what they need.
- `mp mods` and `mp modpacks` on the command line, and `mods` and `modpacks`
  in the Python package.
- Protocol version 2.3 (`content.*`, `modpack.*`).

### Changed

- **Prepare for shaders** uses the Iris and Sodium an instance already has as
  mods, instead of adding second copies the game won't start with.
- Changing the game folder of an instance with mods says first that the mods
  stay behind.

### Fixed

- A large download whose connection ends early goes on from where it stopped,
  instead of starting over and giving up after three tries.

### Known limits

- Files from Modrinth have no mirror; the speed from mainland China is
  untested. So is everything here on Windows.

## [0.6.0] - 2026-12-28

Mod loaders complete (M4): NeoForge, Forge (modern and legacy), and copying
worlds to or from custom folders.

### Added

- **Forge** mod loader support (modern `1.13+` via `install_profile.json`
  processors and legacy `<= 1.12.2` via `versionInfo` universal jars) in
  Prepare for mods (now a 2×2 grid for Fabric, Forge, NeoForge and Quilt) and
  `mp instances prepare-mods --loader forge`.
- **NeoForge** mod loader support in Prepare for mods and `mp loaders` /
  `mp instances prepare-mods --loader neoforge` (downloads from NeoForge's
  Maven or the BMCLAPI mirror, runs client `processors` automatically, and
  supports Iris + Sodium shaders on NeoForge instances).
- Changing an instance to or from a **custom folder** now copies its worlds
  along with the same progress, conflict handling and cancel support as
  switching between the shared folder and its own folder (leaving the source
  worlds intact).

### Fixed

- Modern Forge and NeoForge now name the vanilla client jar correctly in JVM
  arguments (`${version_name}.jar`), preventing startup crashes
  (`ResolutionException`).

## [0.5.4] - 2026-12-27

Shader loaders: Iris (with Sodium) and OptiFine.

### Added

- **Prepare for shaders**, next to Prepare for mods in Advanced options:
  install **Iris** (with Sodium, adding Fabric automatically when the instance
  has no mod loader yet) or **OptiFine** (for vanilla instances, downloaded
  through BMCLAPI without ad redirect pages). Put shader packs in the
  instance's `shaderpacks` folder (**Open shaderpacks**). Instances on the
  shared folder move to their own folder with their worlds copied, just like
  preparing for mods.
- `mp shaders`, `mp instances prepare-shaders` and `mp instances remove-shader`
  on the command line.
- Protocol version 2.2 (`shaders.list`, `instances.prepare_shaders`,
  `shaderpacks` in `instances.open_folder`).

## [0.5.3] - 2026-12-18

The command line grows up, and Python can drive the launcher. (0.5.2 was
never released: the work for it was set aside.)

### Added

- **`mp` from the packages.** Run `MinePractice.AppImage mp` on Linux; the
  Windows package installs `mp` too. The first time `mp` runs in a terminal,
  it offers to set itself up so that typing `mp` works in every new
  terminal: add it for you, show you the command, or not now. On Linux the
  AppImage's `mp` follows the AppImage when you move it or download a new
  one. See [docs/CLI.md](docs/CLI.md).
- **Set up mp** in Advanced options, under Command line, does the same
  without a terminal.
- Help for every command: `mp help launch`, `mp launch --help`, with the
  options that matter and examples to copy.
- "Did you mean `mp launch`?" for mistyped commands, options and values.
- `mp instances delete` says what goes, the instance's own folder and the
  worlds in it, and asks before deleting. Scripts add `--yes`.
- In a terminal, leave out the instance or account and choose it from a list
  with the arrow keys. `mp` also asks this way which player to sign in as,
  and what to do with worlds of the same name when preparing for mods.
- Colors in the terminal, which `NO_COLOR` or `--no-color` turn off. Older
  consoles get plain text.
- `mp` speaks Chinese when your system does, or when you chose 中文 in the
  window; `--lang en` or `--lang zh` for one command.
- Tab completion for bash, zsh, fish and PowerShell: `mp completions`.
- Downloads in the terminal show their speed.
- **The `minepractice` package for Python**: drive the launcher from a
  Python program or the REPL ([python/README.md](python/README.md)).

### Changed

- `mp instances delete` in a script needs `--yes` now.

## [0.5.1] - 2026-12-18

A tidier look, the way Windows Setup does it.

### Changed

- Every window has the main window's 16:10 shape, and none gets tall and
  narrow. A window with more to show gets wider instead: About now shows
  the license next to the rest, and Add an account puts how you sign in
  next to the skin server.
- Advanced options keeps its two columns as they are; an instance with a
  mod loader only makes the window wider, for the mods column. **Prepare for
  mods** moved under the instance's Java, and the subtitle sits next to the
  title.
- Buttons are in the Windows order: the main button (Save, OK, Delete)
  first, then Cancel or Close, in the bottom right corner.
- When something goes wrong in Advanced options, a message box says what,
  so a long message with a folder in it fits.

### Fixed

- Copying worlds into another folder failed when you chose **Keep both**
  for a world and a world named like its copy ("My World (2)") came along
  too. The copy now gets the next free name.

## [0.5.0] - 2026-12-17

Mods: Fabric and Quilt.

### Added

- **Prepare for mods**, in Advanced options: choose Fabric or Quilt, and the
  launcher installs it for that instance. Most players just click the
  loader, which installs its latest version; **More versions** lists every
  version of every loader, for a mod or server that needs an older one.
  Put your mods in the instance's mods folder (**Open the mods folder**); a
  Fabric instance with Fabric API starts. Change the loader's version or
  uninstall it from the same place.
- An instance with mods plays in a game folder of its own, so its mods
  don't reach your other instances. When you prepare an instance that
  shared your worlds, the launcher copies them into its own folder; the
  shared folder keeps its copies. Only worlds are copied.
- Changing an instance's folder between shared and its own copies your
  worlds too, with a progress window and a Cancel button for large copies.
  If a world of the same name is already there, you choose: keep both,
  replace (the old world is kept in `minepractice-backups`) or skip.
  Nothing is overwritten without asking, and a cancelled copy changes
  nothing. Worlds played with mods come with a warning before they go to
  the shared folder.
- `mp loaders`, `mp instances prepare-mods` and `mp instances remove-loader`
  on the command line.
- With the BMCLAPI mirror on, Fabric comes from the mirror too.

### Fixed

- Minecraft 1.13 to 1.18 start on Linux and Windows: their native
  libraries weren't unpacked, so the game stopped with "Failed to locate
  library".
- A long question in a confirmation window (deleting an instance with its
  own folder, for one) no longer runs under its buttons.

## [0.4.2] - 2026-12-16

A new logo, and a page about the launcher. (0.4.1 was never released: building
its packages failed.)

### Added

- **About MinePractice**, in Advanced options: the launcher's version, who
  makes it, the project's address, and its license.

### Changed

- MinePractice has a new logo: two interlocking peaks, white on a blue tile.
  It's on the app's icon, next to the name in the main window and on the
  website. Very small icons use a pixel art version.
- The launcher's windows show the logo in the title bar and the taskbar,
  where they had no icon of their own.

## [0.4.0] - 2026-12-15

Play with your own skin: sign in to LittleSkin or another skin server.

### Added

- **Accounts**, in More features: sign in to [LittleSkin](https://littleskin.cn)
  or another skin server (Yggdrasil) and play with your skin, on servers that
  use that skin server too. Your password only goes to the skin server and is
  never saved. Where a skin server offers it, you can sign in in the browser
  with a code instead. LittleSkin hasn't approved MinePractice for that yet,
  so sign in with your password there for now.
- Each account shows the face of its skin. The main window shows the account
  that plays in place of the player name. Offline play under any name is
  still there, and is still what a new launcher uses.
- The first time a skin-server account plays, the launcher downloads
  [authlib-injector](https://github.com/yushijinhun/authlib-injector), which
  connects the game to the skin server (from the BMCLAPI mirror if you chose
  it). Without a connection, the account plays with what was saved last time.
- `mp accounts`, `mp accounts add`, `mp accounts use`, `mp accounts remove`
  and `mp launch --account` on the command line.

### Fixed (in the bundled UI framework, Perspex 0.1.0-alpha2)

- Text boxes can hide what is typed, so passwords show as dots.

## [0.3.0] - 2026-12-14

Java comes in the box: current Minecraft starts the first time you press
Play, without the launcher downloading a Java first.

### Added

- The packages bring Java 25 ([Eclipse Temurin](https://adoptium.net)), the
  Java current Minecraft needs. Older versions still get Java 8, 17 or 21,
  downloaded the first time you play them, and an instance can still use a
  Java of your own (Advanced options).

### Changed

- The packages are bigger, because of Java: about 120 MB for the AppImage and
  80 MB for the Windows installer. The first time current Minecraft starts,
  the launcher copies its Java into its data folder (about 190 MB), so the game
  keeps running when you close the launcher, and an update can replace the
  launcher while you play.

## [0.2.3] - 2026-12-14

### Added

- **More features**, a new button next to Advanced options. It keeps extras
  that you don't need to play off the main window.
- **Server status**, the first thing in More features: see which servers in
  the selected instance's multiplayer list are online, how many players they
  have, their version, their message of the day and how fast they answer.
  You can also type any address to check it (it isn't saved; add servers in
  the game to keep them). Addresses work as in the game, including servers
  that are found through their DNS (SRV) record.
- `mp servers INSTANCE` and `mp ping ADDRESS` on the command line.

### Fixed (in the bundled UI framework, Perspex 0.1.0-alpha2)

- On Linux, typing into a text box right after the launcher had shortened
  its text could crash the launcher.

### Known issues

- Servers older than Minecraft 1.7 show as unreachable.

## [0.2.2] - 2026-12-14

### Added

- 简体中文. Press the small 文 in the bottom-left corner to choose English or
  Simplified Chinese; the launcher switches at once and remembers it. English
  stays the default. The Chinese is written in the style of Microsoft's
  machine translations for fun. The game's log, the `mp`
  command line and the details of error messages stay in English.

### Fixed

- On Linux, the launcher could crash when the mouse left a dialog, for
  example the language dialog, through its bottom edge.

### Known issues

- On Linux, Chinese needs a Chinese font on the system, such as Noto Sans CJK
  (most Chinese desktops have one). The launcher doesn't bring its own.
- Chinese input methods may not show the text being typed in the Linux build.

## [0.2.1] - 2026-12-13

Instances and settings: keep several Minecraft versions side by side, and a
launcher that remembers you. Updating from 0.1 keeps your worlds.

This is the first 0.2 release: 0.2.0 was tagged, but its release build
failed in a test step before anything was published.

### Added

- Instances: give each Minecraft version you play a name, create and delete
  them from the main window. They share your worlds by default, so the
  worlds you played in 0.1 are still there. The first time you open the
  launcher it makes an instance of the latest release for you, so you can
  press Play right away.
- Your player name is remembered.
- **Advanced options**, for things you don't need to touch to play:
  - Download from the BMCLAPI mirror, much faster in mainland China. Files
    are still checked against Mojang's checksums, and Mojang is used for any
    file the mirror can't serve.
  - Memory for the game, and extra Java arguments.
  - Give an instance a game folder of its own (for mods, or worlds you keep
    apart), or any folder you choose.
  - Use your own Java for an instance instead of the one the launcher picks.
- The version list works without an internet connection: the launcher shows
  the list it saved last time.
- `mp instances` and `mp settings` on the command line. `mp launch` now takes
  an instance (`mp instances create 1.21.4`, then `mp launch 1.21.4`).

### Changed

- The game's output is saved per instance, in `logs/<instance>.log`.
- Protocol version 2 between the UI and the backend (see `docs/PROTOCOL.md`).

### Fixed

- Windows: the launcher crashed at startup with `FileNotFoundException` for
  `System.Runtime`. The MSI now ships the .NET Standard facade DLLs
  (`System.Runtime.dll` and others) that `MinePractice.exe.config` redirects to.

### Fixed (in the bundled UI framework, Perspex 0.1.0-alpha2)

- On Linux, closing a window from code left it on the screen. Dialogs now
  close, and open centred on the window that opened them.

### Known issues

- Chinese input methods may not show the text being typed in the Linux build.
- The packages aren't code-signed, so Windows SmartScreen warns about them.

## [0.1.0] - 2026-12-12

The first release: pick a version, press Play.

### Added

- Version list straight from Mojang: releases, or everything including
  snapshots and old betas/alphas, with installed versions marked.
- Play any vanilla version with an offline account (any player name).
- Java is handled for you: each version gets the Java it needs (8, 17, 21 or
  25), downloaded automatically into the launcher's own folder. Nothing has to
  be installed first.
- Fast, checked downloads: parallel, with SHA-1 checks, retries and resume.
- The game's log in the launcher. The game keeps running if the launcher
  closes, and installed versions also start without an internet connection.
- `mp`, a command-line version of the launcher (`mp install`, `mp launch`).
- Packages: an AppImage for Linux, and an **experimental** per-user MSI for
  Windows (no admin rights needed).

### Fixed (in the bundled UI framework, Perspex 0.1.0-alpha2)

- On Linux, windows can be sized; they used to always open at 900×480.
- Thousands of "Cairo.Pattern is leaking" warnings: brushes are now disposed.
- Compiler warnings in the GTK and Win32 backends.

### Known issues

- The Windows MSI has not been tested on Windows yet.
- Chinese input methods may not show the text being typed in the Linux build.
- The packages aren't code-signed, so Windows SmartScreen warns about them.

[Unreleased]: https://github.com/Bill092738/MinePractice/compare/0.7.1...HEAD
[0.7.1]: https://github.com/Bill092738/MinePractice/compare/0.7.0...0.7.1
[0.7.0]: https://github.com/Bill092738/MinePractice/compare/0.6.0...0.7.0
[0.6.0]: https://github.com/Bill092738/MinePractice/compare/0.5.4...0.6.0
[0.5.4]: https://github.com/Bill092738/MinePractice/compare/0.5.3...0.5.4
[0.5.3]: https://github.com/Bill092738/MinePractice/compare/0.5.1...0.5.3
[0.5.1]: https://github.com/Bill092738/MinePractice/compare/0.5.0...0.5.1
[0.5.0]: https://github.com/Bill092738/MinePractice/compare/0.4.2...0.5.0
[0.4.2]: https://github.com/Bill092738/MinePractice/compare/0.4.0...0.4.2
[0.4.0]: https://github.com/Bill092738/MinePractice/compare/0.3.0...0.4.0
[0.3.0]: https://github.com/Bill092738/MinePractice/compare/0.2.3...0.3.0
[0.2.3]: https://github.com/Bill092738/MinePractice/compare/0.2.2...0.2.3
[0.2.2]: https://github.com/Bill092738/MinePractice/compare/0.2.1...0.2.2
[0.2.1]: https://github.com/Bill092738/MinePractice/compare/0.1.0...0.2.1
[0.1.0]: https://github.com/Bill092738/MinePractice/releases/tag/0.1.0
