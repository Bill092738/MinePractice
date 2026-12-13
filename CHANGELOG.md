# Changelog

Notable changes to MinePractice, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/): while the version starts with 0,
anything may still change between releases.

## [Unreleased]

### Fixed

- Windows: the launcher crashed at startup with `FileNotFoundException` for
  `System.Runtime`. The MSI now ships the .NET Standard facade DLLs
  (`System.Runtime.dll` and others) that `MinePractice.exe.config` redirects to.

## [0.1.0] - not released yet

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
- The player name isn't remembered between runs; settings arrive in 0.2.
- Chinese input methods may not show the text being typed in the Linux build.
- The packages aren't code-signed, so Windows SmartScreen warns about them.

[Unreleased]: https://github.com/Bill092738/MinePractice/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/Bill092738/MinePractice/releases/tag/v0.1.0
