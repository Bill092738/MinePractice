# Contributing to MinePractice

Thanks for helping. MinePractice is a Minecraft launcher for people who don't
want to learn how their computer works before they can play, so every change
is judged by one question first: **does a first-time player still never have
to install or configure anything?**

This guide says where each kind of change goes and what it needs. How to set
up the tools is in [docs/BUILDING.md](docs/BUILDING.md).

## Contents

- [Before you start](#before-you-start)
- [Where a change goes](#where-a-change-goes)
- [Backend: Ruby](#backend-ruby), the core
- [Protocol: UI ↔ backend ↔ helper](#protocol-ui--backend--helper)
- [Helper: D](#helper-d), extra features
- [UI: C# and Perspex](#ui-c-and-perspex)
- [The vendored Perspex](#the-vendored-perspex)
- [Packaging and CI](#packaging-and-ci)
- [Landing page](#landing-page)
- [Docs, changelog and translations](#docs-changelog-and-translations)
- [Commits and pull requests](#commits-and-pull-requests)
- [Licensing](#licensing)

## Before you start

- **Small fixes** (a bug, a typo, a clearer message): open a pull request.
- **Anything bigger** (a new feature, a protocol change, a new dependency,
  something that changes the packages): open an issue first and say what
  you want to do. The [roadmap](docs/ROADMAP.md) shows what's planned and in
  which release; work that fits a milestone is easiest to take in.
- **Out of scope:** macOS (Perspex 0.1.0-alpha2 has no macOS backend),
  rewriting the backend or the UI in another language, and anything that
  needs the player to install something first.

## Where a change goes

```text
UI (C#, Perspex) ──JSON lines──▶ backend (Ruby, `mp serve`) ──one request──▶ mp-helper (D)
     displays                       does the work                         optional extras
```

| Layer | Language | What belongs there |
| --- | --- | --- |
| **Backend** (`backend/`) | Ruby 3.4, standard library only | Everything the launcher *does*: Mojang's data, downloads, installing, Java, instances, settings, starting the game. Every feature the UI shows is a backend method first, and usually a `mp` command too |
| **Helper** (`helpers/d/`) | D (LDC), Phobos only | Optional extras that suit a compiled language: binary file formats, raw network protocols, heavy number crunching. Today: the server list, Server List Ping and the faces of skins |
| **UI** (`src/MinePractice/`) | C# on .NET Framework 4.8 / Mono | Showing things and asking the backend. No launcher logic |
| **Protocol** (`docs/PROTOCOL.md`, `helpers/d/README.md`) | JSON lines | The contract between the three |

Rules of thumb:

- **If in doubt, it goes in the backend.** The UI can then be thin, and the
  command line gets the feature for free.
- **The helper is for extras only.** Nothing needed to *play* may depend on
  it: if mp-helper is missing or broken, the launcher must still install and
  start every version. Core features stay in Ruby, even when D would be
  faster.
- **The UI never decides anything a player could get wrong.** Validation,
  paths, versions and Java choice are the backend's job; the UI shows the
  backend's answer or its error.

## Backend: Ruby

The backend is the launcher's core. Read
[backend/README.md](backend/README.md) for how it's organized.

**Setup and tests**

```sh
cd backend
bundle install
bundle exec rake test          # offline, a few seconds
bin/mp help                    # the command line
echo '{"id":1,"method":"hello"}' | bin/mp serve
```

**Rules**

- **Standard library only** at run time. The packages bring their own Ruby
  and nothing else; gems are for development (minitest, rake).
- **Runs on Ruby 3.2 or newer**, though the packages use 3.4. Don't use
  newer syntax or methods than 3.2 has.
- **Tests never touch the network.** Use `FakeHttp` and the fixtures in
  `test/fixtures/` (`test/test_helper.rb`). `installer_test.rb` shows a whole
  install and launch against faked servers. Run the tests with a few seeds
  (`SEED=1234 bundle exec rake test`): they run in random order, and an
  order-dependent test once broke CI.
- **No warnings.** The test task runs with `-w`.
- **Errors have stable codes.** Raise a subclass of `MinePractice::Error`
  (`errors.rb`); its `code` reaches the UI, which may explain it in the
  player's language. A plain Ruby exception becomes `internal_error`, which
  means "a bug".
- **Requests run on several threads.** Changes to settings and instances go
  through the `Api`'s lock; JSON files are written with `JsonFile.write`
  (temporary file, then rename) so a crash never leaves half a file.
- **Messages are for players.** Say what happened and what to do, in plain
  English; the UI shows them as they are (with a Chinese explanation of the
  code in front).
- **Windows exists.** Use `Gem.win_platform?` or `Platform` for differences;
  paths go through `File.join`; child processes' pipes are binary and decoded
  as UTF-8 yourself (a Windows code page or `LANG=C` otherwise breaks
  non-ASCII text, see `helper.rb`).

**Adding a backend method**

1. Write it in `lib/minepractice/api.rb` (or a class it calls), taking the
   request's `params` (String keys) and a context for progress events, and
   returning JSON-friendly data. Add it to `METHODS`.
2. Add tests, through `Api#call` like the existing ones.
3. Document it in [docs/PROTOCOL.md](docs/PROTOCOL.md) (see
   [Protocol](#protocol-ui--backend--helper)).
4. If a player could want it in a terminal, add a `mp` command: describe it
   in `cli/commands.rb`, which the help, the suggestions and the tab
   completions are made from, and give it a handler in `cli.rb`, with
   tests. Follow [docs/CLI-UX.md](docs/CLI-UX.md): results on stdout, talk on
   stderr, one line for success, `--json` for anything a script reads,
   never a question when stdin or stdout isn't a terminal, and a flag for
   every question. Its words go in `cli/text.rb`, in English and Chinese.

**Adding a setting:** add it to `Settings::DEFAULTS` with a check in
`Settings#valid?`, test that bad values are refused, add it to the settings
table in PROTOCOL.md, and only then give it a place in the UI (usually
Advanced options).

## Protocol: UI ↔ backend ↔ helper

There are two protocols, both JSON lines (one object per line on stdin and
stdout, diagnostics on stderr):

- **UI ↔ backend**: [docs/PROTOCOL.md](docs/PROTOCOL.md). Version **2.1**
  (`protocol` and `protocol_minor`), reported in the `ready` event and by
  `hello`.
- **Backend ↔ helper**: [helpers/d/README.md](helpers/d/README.md#protocol).
  It has no number of its own; the backend only uses a helper of exactly its
  own version.

Contributions to the protocol itself are welcome: new methods, new events,
clearer documentation, or tests for corners that aren't covered.

**Compatible changes** bump `PROTOCOL_MINOR` in
`backend/lib/minepractice/version.rb` (once per release, however many
there are), with a sentence at the top of PROTOCOL.md saying what was
added:

- a new method, event, error code, result field or optional parameter;
- a new value for something that a reader already has to handle as
  "unknown" (for example a new `progress` stage, which the UI ignores).

They are compatible because every reader ignores what it doesn't know:
unknown fields, unknown events and unknown values (PROTOCOL.md, "Reading
tolerantly"). Keep it that way on both sides, the UI's and the Python
package's included.

**Breaking changes** bump `PROTOCOL_VERSION` and set `PROTOCOL_MINOR` back
to 0, with a sentence at the top of PROTOCOL.md saying what changed (as for
version 2). Raise `PROTOCOL_OLDEST` only when the backend stops serving the
old version:

- removing or renaming a method, field or parameter;
- changing a field's type or meaning, or making an optional parameter
  required.

Avoid breaking changes: add a new field or method next to the old one
instead. The UI and the backend ship together, but other programs speak the
protocol too (`mp serve` is public), the Python package in `python/` first:
it is released on its own, and a newer launcher has to serve an older one.

**Every protocol change:**

1. Is written down first, in PROTOCOL.md (or the helper's README): params
   with types and defaults, the result with an example, the progress events,
   the error codes it can fail with. A new error code goes in the error
   table, and the UI's `Strings.Describe` gets a Chinese explanation for it.
2. Is tested on the side that speaks it: `test/server_test.rb` for the
   message shapes, the method's own tests for its behaviour; for the helper,
   `unittest` blocks in `protocol.d` and `RealHelperTest` in
   `backend/test/helper_test.rb`.
3. Keeps the rules that hold for every message: exactly one result or error
   per request, events before their result, `id` echoed as sent, nothing but
   protocol messages on stdout.

## Helper: D

`mp-helper` (in `helpers/d/`) is for features that are nice to have and
suit a native program. Read [docs/D-HELPERS.md](docs/D-HELPERS.md) for the
design and [helpers/d/README.md](helpers/d/README.md) for its methods.

**Setup and tests**

```sh
cd helpers/d
dub test                       # unit tests
dub build                      # bin/mp-helper, where the backend finds it
cd ../../backend && MINEPRACTICE_REQUIRE_HELPER=1 bundle exec rake test   # the backend against the real helper
```

**Is D the right place?** Yes for parsing binary formats (NBT, region
files), raw sockets (Server List Ping) and CPU-heavy work. No for anything
the game needs to start, anything that talks HTTP (the backend has a tested
HTTP client, mirrors and retries), or anything a few lines of Ruby do as
well.

**Rules**

- **Optional, always.** The backend reports the helper as unavailable when
  it's missing, won't start or has another version, and the feature is
  greyed out in the UI with the reason. Keep it that way: a new feature that
  needs the helper reports its availability in `features.list`.
- **Phobos only**, no dub dependencies. Release builds keep bounds checks
  (`requireBoundsCheck` in `dub.json`).
- **Treat all input as hostile.** Files come from a game folder other
  programs write to, and answers from servers on the internet. Check every
  length against the data left, limit nesting and sizes, use one deadline
  for network work, and make text valid UTF-8 before it goes into JSON. Add
  a test that feeds the parser truncated or garbage data.
- **One request per process.** The backend starts the helper, sends one
  line, closes stdin and reads the answer. Don't keep state between
  requests.
- **Errors** use the codes in `errors.d`; a new one is documented in the
  helper's README and, if the UI can see it, in PROTOCOL.md.
- **Linux and Windows.** Platform code goes in `version (Posix)` /
  `version (Windows)` blocks; the Windows build is cross-compiled
  (`dub build --arch=x86_64-windows-msvc`), so at least check that it links.

**Adding a helper method:** follow "Adding a method" in
[docs/D-HELPERS.md](docs/D-HELPERS.md#adding-a-method): a module with
`unittest` blocks, an entry in `protocol.d`'s `dispatch`, the helper's
README, then a backend method that calls it through `Helper#call` and a UI
entry in the More features menu if players should see it.

## UI: C# and Perspex

The UI (`src/MinePractice/`) shows what the backend says. It's built in
code (the vendored Perspex has no XAML) with the look in `Ui.cs`.

**Setup and checks**

```sh
dotnet build --no-incremental -warnaserror src/MinePractice/MinePractice.csproj
dotnet build --no-incremental -warnaserror -p:PerspexBackend=win32 src/MinePractice/MinePractice.csproj
mono src/MinePractice/bin/Debug/net48/MinePractice.exe
```

Both builds must have **no warnings**; CI builds both. There are no UI unit
tests, so test by hand on Linux, and for layout changes also in the Fedora
smoke-test container (`packaging/test-appimage.sh` shows how), with
screenshots in the pull request.

**Rules**

- **Keep the main window simple.** It has instances, the player name, Play,
  progress and the log. Settings go in **Advanced options**; extras go in
  **More features** (`MoreFeaturesDialog.cs`: add an entry to `All`, with a
  dialog of its own). A new button on the main window needs a good reason.
- **Talk to the backend only through `BackendClient.RequestAsync`.** Handle
  `BackendException` and show `Strings.Current.Describe(e)`; never let one
  escape (the app runs GTK callbacks, where an exception ends it).
- **Every text is in `Strings.cs`**, in English and in Chinese. A missing
  translation is a compile error, on purpose. See
  [translations](#docs-changelog-and-translations).
- **C# for .NET Framework 4.8**, with `Nullable` on. Don't use APIs Mono 6.8
  or .NET Framework 4.8 lack.
- **Perspex 0.1.0-alpha2 is from 2015.** Things that look odd in the code
  are usually on purpose:
  - text only wraps when it has a finite `Width`;
  - windows are sized with `SetValue(ClientSizeProperty, ...)`. Dialogs go
    through `Ui.Dialog`, which makes them 16:10 like the main window (wider
    with more to show, never taller), and put their buttons in `Ui.Footer`,
    the Windows way: the main button first, Cancel or Close last. Check a
    new dialog in both languages: Chinese lines are taller;
  - `TextBox` marks the keys it handles, Enter included, as handled: listen
    with `handledEventsToo` (see `ServerStatusDialog.cs`);
  - a fix that is really the framework's goes in the vendored Perspex, not
    around it in the UI (see below).

## The vendored Perspex

`vendor/perspex/` is a patched copy of the framework. Fix it when the
launcher needs it, not otherwise.

- Keep the change small and in the framework's own style.
- Document it in [VENDOR.md](VENDOR.md) as the next numbered change: what
  was wrong, how it showed, what changed.
- If players could notice it, add it to the changelog under "Fixed (in the
  bundled UI framework, Perspex 0.1.0-alpha2)".
- Build both backends (`gtk` and `win32`): a change in a shared project
  reaches both.

## Packaging and CI

Packaging is in `packaging/`, CI in `.github/workflows/`. See
[docs/RELEASING.md](docs/RELEASING.md).

- **Everything the packages download is pinned**, with its SHA-256 (Ruby,
  RubyInstaller, LDC, Temurin, the Visual C++ runtime). Updating one means
  changing the version and the checksums together, and the table in
  RELEASING.md if it's new.
- **Linux binaries are built in the Ubuntu 22.04 container**, so the
  AppImage keeps running on glibc 2.35 and newer. Never put something built
  on a newer system into it.
- **Anything new in a package** needs its license text in the package and
  a line in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
- Check a packaging change with `packaging/build-appimage.sh`,
  `packaging/build-msi.sh` and `packaging/test-appimage.sh` (which must
  print `PASS`).
- Workflow changes are hard to test before they run; say in the pull request
  which steps only run on a tag.

## Landing page

`site/` is the page on GitHub Pages, in TypeScript with Carbon. See
[site/README.md](site/README.md): `npm ci`, `npm run dev`, `npm run build`.
English lives in `index.html`, Chinese in `src/strings.ts`; a new text needs
both. Keep what the page promises true for the latest release.

## Docs, changelog and translations

- **Docs change with the code** in the same pull request: PROTOCOL.md for the
  protocol, BUILDING.md for tools and environment variables, the README's
  feature list for what players get, the backend's and helper's READMEs for
  their layout.
- **Changelog:** add player-facing changes under "Unreleased" in
  [CHANGELOG.md](CHANGELOG.md), written for players ("The version list
  works offline"), not developers ("cache the manifest"). Internal changes
  need no entry.
- **Writing style:** short, plain sentences; say what happens and what to do.
- **Chinese:** the UI's Chinese is deliberately written in the style of
  Microsoft's machine translations (微软式中文): literal, with 您 and 我们,
  for example 请坐和放宽. Standard terms stay standard (实例, 高级选项, 启动游戏),
  and anything about deleting files says exactly what happens. The landing
  page uses plain, normal Chinese instead. The `mp` command line speaks the
  UI's Chinese too: its words are in `backend/lib/minepractice/cli/text.rb`,
  and a missing translation fails a test. The game's log, `--json` and the
  backend's own messages stay in English; `mp`, like the UI, puts a Chinese
  explanation of the error code in front of them.

## Commits and pull requests

- **One topic per pull request.** A feature, its tests and its docs belong
  together; an unrelated fix goes in a pull request of its own.
- **Commits:** a short subject that says what changed ("Perspex TextBox: keep
  the caret inside text set from code"), and a body that says why, when it
  isn't obvious. Split a large change into commits that each make sense.
- **The pull request description** says what players get, how it works, what
  you tested (commands and results, screenshots for the UI) and what you
  couldn't test (Windows, usually). Problems found along the way are worth a
  section of their own.
- **CI must pass:** helper and backend tests, and both UI builds. The
  landing page is built when `site/` changes.
- **Versions and releases** are done by the maintainer
  ([RELEASING.md](docs/RELEASING.md)); leave the version numbers alone.

## Licensing

MinePractice's own code is under the [MIT License](LICENSE); by
contributing, you agree that your contribution is released under it.
Third-party code goes under `vendor/` with its license and an entry in
[VENDOR.md](VENDOR.md); third-party software in the packages needs its
license text and a line in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
Don't copy code from projects whose license doesn't allow it, including
other launchers.
