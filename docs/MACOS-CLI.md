# Proposal: the `mp` command line on macOS (no GUI)

Status: proposal only. Nothing here is implemented, and no release is
committed to it. It exists so the idea can be picked up later without
re-deriving the analysis. Written 2026-12-16 against 0.4.0; updated
2026-12-30 against 0.7.1 (see "What changed since 0.4.0").

## Idea

Ship the Ruby backend alone for macOS, as the `mp` command line tool,
installed by a shell script:

```sh
curl -fsSL https://bill092738.github.io/MinePractice/install.sh | sh
mp launch 1.21.4
```

No GUI. The Perspex UI has no macOS backend, and running the GTK backend
under XQuartz was considered and rejected as not deliverable (a separate
system install, pixel-doubled Retina rendering, weak IME). This proposal
does not reopen that. It asks a narrower question: the backend does all
the work and the UI only displays it, so can macOS users who are happy in
a terminal get a working launcher anyway?

This would be a deliberate carve-out from "macOS is out of scope" in
CONTRIBUTING.md and docs/ROADMAP.md, which are about the GUI. If this is
ever adopted, those wordings need a sentence saying the command line is
the exception, and the landing page's "There is no macOS version" line
needs the same treatment.

## What changed since 0.4.0 (updated 2026-12-30, against 0.7.1)

The proposal's premise got stronger, because `mp` is no longer just the
backend with a thin CLI on top:

- **0.5.3 made `mp` a real command line** to the standard in
  docs/CLI-UX.md: per-command help, did-you-mean, delete confirmation,
  arrow-key pickers, Chinese, shell completions, and a first-run PATH
  setup offer. A macOS tarball would ship that finished tool, not a
  prototype. The PATH-setup work also answers part of the install
  location question below: `mp` already knows how to offer fixing PATH
  per shell.
- **The Python package is on PyPI** (`minepractice`, since 0.5.3). It
  drives `mp serve` and does not bundle the backend, so on macOS it
  currently has nothing to drive. This proposal is the missing half:
  with `mp` installed, the Python package works on macOS unchanged.
- **Feature surface grew, all backend-side:** shader loaders (0.5.4),
  NeoForge and Forge including legacy (0.6), Modrinth mods and modpacks
  (0.7). None of it is UI-bound, so a macOS CLI would inherit the whole
  feature set, not a subset.
- **Microsoft sign-in groundwork landed in 0.7.1**, switched off until
  approved. When it turns on it is backend work (device-code flow), so
  it should carry to macOS the same way LittleSkin does; verify during
  the manual pass.
- Roadmap state: M4 and M5 are done, M7 waits for the Microsoft
  application. macOS remains out of scope for the GUI in
  docs/ROADMAP.md, unchanged.

Nothing since 0.4.0 has removed the main unknown: a relocatable Ruby
build for macOS is still the piece to prototype first.

## Why the backend is already close

The backend is Ruby standard library only, with no native gems, and it
already knows about macOS in the places that matter:

- `backend/lib/minepractice/platform.rb` detects `osx` and `arm64`, and
  maps them to Mojang's runtime keys `mac-os-arm64` / `mac-os`.
- `backend/lib/minepractice/paths.rb` puts data in
  `~/Library/Application Support/minepractice`.
- `backend/lib/minepractice/java_runtime.rb` knows Mojang's macOS runtime
  layout (`jre.bundle/Contents/Home/bin/java`), so Java 8/17/21 downloads
  should work as they do on Linux.
- `backend/lib/minepractice/bundled_java.rb` finds the bundled Java 25 at
  `backend/java` or `$MINEPRACTICE_BUNDLED_JAVA`, either of which a macOS
  package can provide.
- Game launching is driven by Mojang's version files (libraries, natives
  and JVM arguments per OS, including `-XstartOnFirstThread`), and
  authlib-injector is a javaagent, so LittleSkin accounts should carry
  over unchanged.
- `mp-helper` is optional by design: without it, `mp servers` and
  `mp ping` report `helper_unavailable` and everything else works.

None of this has been run on a real Mac. "Should work" is a reading of
the code, not a test result.

## What is missing

### 1. A Ruby to run on

macOS ships Ruby 2.6 and has deprecated it; the backend uses
`Data.define` (Ruby 3.2+) and targets 3.4. Options, in rough order of
preference:

- Build Ruby from source in CI, as the AppImage does, and bundle it.
  The macOS-specific work is making it relocatable: dylib install names
  rewritten to `@rpath`/`@loader_path` with `install_name_tool`, so the
  tree runs from wherever the installer put it. This is the main
  unknown and should be prototyped first.
- Require Homebrew's Ruby. Much less packaging work, but it breaks
  "nothing else to install" and couples us to whatever Ruby version the
  user has.
- Tebako single binary (already noted in the roadmap as an option for
  the backend generally). It must build on each OS, which CI can do.

### 2. Bundled Java 25 for macOS

Temurin publishes macOS arm64 and x64 JREs. The macOS tarball nests the
runtime under `jdk-25…/Contents/Home/`; the package should install that
`Home` content as `backend/java` (where `BundledJava.locate` looks for
the `release` file and `bin/java`), or point
`MINEPRACTICE_BUNDLED_JAVA` at it. `packaging/temurin.sh` grows two more
pinned, checksummed downloads. Two architectures means two tarballs, or
one fat download; two tarballs keep each download near the AppImage's
size (~115 MB).

Known limit, inherited from Mojang: the Java 8 runtime for macOS is
x86_64 only, so very old versions on Apple Silicon run under Rosetta.
The official launcher has the same limit.

### 3. mp-helper (optional, later)

LDC targets macOS arm64 and x64, and `srv.d`'s `res_query` exists in
macOS's libresolv, so a universal `mp-helper` is plausible. It needs a
macOS CI job to build and test, and the DNS path needs verifying on a
real system. Not required for a first version: servers/ping degrade
gracefully without it.

### 4. Verification on macOS

- A `macos-*` CI job running the backend test suite, so macOS breakage
  is caught by CI rather than by users.
- A smoke test in the spirit of `packaging/test-appimage.sh`: install
  from the script in a clean environment, run `mp version`,
  `mp versions`, and install (not launch) a current version, checking
  the bundled Java is the one used.
- One manual pass on real hardware before calling it supported:
  first launch of a current version, an old version (Java 8/Rosetta),
  LittleSkin sign-in and skin, and `mp ping` if the helper ships.

## Distribution

### install.sh (proposed)

A small POSIX shell script, hosted with the release or the landing
page, that:

1. detects the architecture (`uname -m`),
2. downloads the matching tarball from the GitHub release and checks
   its SHA-256 against the release's SHA256SUMS,
3. unpacks it to a per-user location (e.g.
   `~/.local/share/minepractice/` or `~/Library/Application Support/`
   next to the data dir — to decide),
4. puts an `mp` launcher on the PATH (`~/.local/bin/mp`, creating the
   directory and telling the user if it is not on their PATH).

A useful property: files downloaded with `curl` do not get the
quarantine attribute, so Gatekeeper does not block the unsigned
binaries. No Apple developer account or notarization is needed for
this route, unlike a browser-downloaded `.pkg` or `.dmg`.

Updates are re-running the script (or a future `mp update`); uninstall
is deleting the install directory and the `mp` launcher. The data dir
is shared with nothing else on macOS, so no migration concerns.

Release plumbing: `release.yml` gains a macOS packaging job producing
the two tarballs as release assets. Mind the landing page:
`site/scripts/release-info.ts` requires the AppImage and MSI assets and
ignores others, so extra assets are safe, but the page copy would need
a macOS command-line section if this becomes a supported download.

### Alternatives considered

- **Homebrew tap** (`brew install bill092738/tap/minepractice`): best
  update story, but requires Homebrew and a maintained formula; could
  come later, built on the same tarballs.
- **.pkg installer**: most product-like, worst fit — unsigned and
  unnotarized packages are blocked by Gatekeeper, which is exactly the
  first-run friction MinePractice exists to remove.

## Costs and risks

- **A third support surface.** macOS game-launch failures (graphics
  drivers, Rosetta, old Java) would arrive as issues, and debugging
  them without a Mac at hand is slow. The CLI-only framing sets
  expectations, but does not eliminate the reports.
- **Positioning.** The audience is terminal users, not the first-time
  player the rest of the project is built for. Docs and the landing
  page must keep that distinction sharp so nobody downloads a tarball
  expecting a window.
- **Ruby packaging is the real work.** Everything else is wiring;
  a relocatable Ruby on macOS is the piece that could turn out fiddly.
  Prototype it before committing to the rest.
- **Security updates.** Bundling Ruby and Java on a third platform
  extends the existing obligation: when Temurin or Ruby ship fixes, a
  MinePractice release is how macOS CLI users get them.

## Suggested order, if picked up

1. Prototype the relocatable Ruby build on a macOS CI runner; run the
   backend test suite with it. Go/no-go on the whole idea rests here.
2. Temurin macOS downloads in `packaging/temurin.sh`; assemble the
   tarball; `install.sh`; smoke test in CI.
3. Manual verification on real hardware (checklist above).
4. Docs: README/ROADMAP/CONTRIBUTING scope carve-out, landing page
   section, CHANGELOG. Ship as a side quest in a patch release.
5. Later, optionally: universal mp-helper, Homebrew tap, `mp update`.

## Open questions

- Install location and PATH handling: `~/.local` (Unix convention, not
  on the default macOS PATH) versus somewhere macOS-native.
- One tarball per architecture, or a universal one at double size?
- Does the CLI get the same version number as the GUI releases, or its
  own? Same number is simpler and the backend already reports it.
- Is `mp serve` (the JSON-lines protocol) part of the macOS offering?
  It would let third parties build a macOS front end against the
  backend. That is a feature, but also a support commitment. Since
  0.5.3 the Python package already depends on `mp serve`, so in
  practice the answer is probably yes by default.

