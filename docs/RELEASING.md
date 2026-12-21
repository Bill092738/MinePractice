# Releasing

MinePractice ships in small, frequent releases. Each release is a vertical
slice: something a player can notice, taken from the [roadmap](ROADMAP.md)
through to a package someone can download. The roadmap lists which milestones
go into which release.

## Versions

[Semantic Versioning](https://semver.org/), with a rule of our own until 1.0:

- The **minor** number goes up when a release finishes a roadmap milestone
  (0.1.0, 0.2.0, ...): a new thing the launcher can do.
- The **patch** number goes up for everything between milestones (0.2.1,
  0.2.2, ...): fixes, and small additions that don't change what the launcher
  does, such as a translation, a side quest or a new option.

So the minor number tracks the milestones in the [roadmap](ROADMAP.md), and
patch releases can still bring something new.

The version lives in these places, which must agree; `packaging/version.sh`
checks it and every build script calls it:

- `backend/lib/minepractice/version.rb` (`VERSION`)
- `src/MinePractice/MinePractice.csproj` (`<Version>`)
- `helpers/d/source/minepractice/version_.d` (`VERSION`); the backend only
  uses a helper of its own version
- `python/pyproject.toml` (`version`) and `python/src/minepractice/__init__.py`
  (`__version__`), the Python package

## Checklist

1. **Changelog.** Move the entries under "Unreleased" in
   [CHANGELOG.md](../CHANGELOG.md) to a new section for the version and date.
   Write them for players, not developers.
2. **Version.** Bump all the places above.
3. **Tests.** `cd helpers/d && dub test && dub build`, then
   `cd backend && MINEPRACTICE_REQUIRE_HELPER=1 bundle exec rake test` pass, and clean builds
   of the app have no warnings for either backend:
   `dotnet build --no-incremental src/MinePractice/MinePractice.csproj`, and
   the same with `-p:PerspexBackend=win32`.
4. **Packages.**
   ```sh
   packaging/build-appimage.sh    # dist/MinePractice-<version>-x86_64.AppImage
   packaging/build-msi.sh         # dist/MinePractice-<version>-x64.msi
   ```
5. **Smoke test.** `packaging/test-appimage.sh` must print `PASS`. It runs the
   AppImage in a clean Fedora container on a virtual screen, presses Play on a
   1.8.9 instance and waits for Minecraft to load (current versions can't
   start on the container's software-rendered virtual screen); screenshots land in `dist/smoke-test/`. Test
   the MSI on Windows when possible (install, Play, uninstall). Until that has
   happened, mark the MSI as experimental in the release notes.
6. **Checksums.** `cd dist && sha256sum *.AppImage *.msi > SHA256SUMS`
7. **Commit, tag, push.** Commit with "Release <version>", then
   `git tag <version>` (no `v`, e.g. `0.2.0`) and push the commit and the tag.
8. **GitHub release.** Create a release for the tag, with the notes from
   `packaging/release-notes.sh` (it needs `dist/SHA256SUMS`), and attach the
   AppImage, the MSI and `SHA256SUMS`. The notes are an intro, the download
   table, the version's changelog section and the checksums. The script marks
   the MSI as experimental until `msi_experimental` in it is set to 0.

Pushing the tag runs `.github/workflows/release.yml`, which repeats steps 3
(backend tests only) to 6 and does step 8 for you, so the changelog section
(step 1) must be in the tagged commit. It also install-tests the
MSI on a Windows runner, and publishes the release only if everything passes.
After publishing, it starts `pages.yml`, which rebuilds the
[landing page](../site/README.md) with the new version's download links.
Steps 1 to 5 by hand are still the way to catch problems before tagging.

The tag also runs `.github/workflows/pypi.yml`, which tests the Python
package, builds it and publishes it to
[PyPI](https://pypi.org/project/minepractice/) as `minepractice`. It needs
no token: PyPI trusts that workflow file ("trusted publishing", set up on
PyPI for owner Bill092738, repository MinePractice, workflow `pypi.yml`,
environment `pypi`), so don't rename it. PyPI takes each version only once,
ever: a bad upload needs the next version.
9. **Start the next round.** Add an empty "Unreleased" section to the
   changelog again.

## How the packages are built

Both packages carry everything they need: players install nothing else.
Minecraft and its Java are downloaded by the launcher when needed.

The containers' base images come from Docker Hub, or from Amazon's public copy
of its official images when Docker Hub fails (`packaging/docker.sh`).

### Linux: AppImage

`packaging/build-appimage.sh` builds the UI in Release mode, then assembles
the AppImage in an **Ubuntu 22.04** container (`packaging/linux/`). An
AppImage runs on systems whose glibc is at least as new as the build
system's, so building on an older distro makes it run on more systems.

Inside the AppImage:

| Part | Where it comes from |
| --- | --- |
| Mono 6.8 runtime and class libraries | Ubuntu's packages; Mono finds its files relative to its own binary |
| GTK 2 and GTK# | Ubuntu's packages; GTK#'s glue libraries are remapped from absolute paths to plain names |
| Ruby 3.4 | Built from source in the container, with `--enable-load-relative` so it can live anywhere |
| mp-helper | Built in the container with LDC, so it needs no newer glibc than the rest |
| Java 25 | Eclipse Temurin's JRE, unchanged, in `usr/share/minepractice/java` (outside `usr/lib`, so linuxdeploy leaves it alone); AppRun sets `MINEPRACTICE_BUNDLED_JAVA` to it |
| Other native libraries | Collected by [linuxdeploy](https://github.com/linuxdeploy/linuxdeploy), minus its excludelist (glibc, libGL, ...) |
| License texts | `usr/share/doc/minepractice/`, including every bundled Ubuntu package's copyright file |

`packaging/linux/AppRun` starts it. It puts the bundled libraries on
`LD_LIBRARY_PATH` (the backend restores the original value for the game),
and points Ruby at the system's CA certificates.

### Windows: MSI (experimental)

`packaging/build-msi.sh` builds the UI with Perspex's Windows backends
(`-p:PerspexBackend=win32`, possible on Linux), then makes the MSI with
[wixl](https://gitlab.gnome.org/GNOME/msitools) in a container
(`packaging/windows/`). It contains the UI, the backend's code,
[RubyInstaller](https://rubyinstaller.org)'s portable Ruby, and mp-helper,
cross-compiled in the container with LDC's Windows libraries, with the
`vcruntime140.dll` it needs next to it, and Eclipse Temurin's JRE in
`backend\java`. The UI uses the
.NET Framework 4.8 that comes with Windows 10/11.

The MSI installs for the current user only, into
`%LOCALAPPDATA%\Programs\MinePractice`, without asking for admin rights, and
adds a Start menu shortcut. `UpgradeCode` in `packaging/windows/MinePractice.wxs`
must never change: it is how a new version replaces an old one.

### The logo

The pictures in `packaging/icons/source/` are the logo: the blue tile, the
mark without it, and a pixel art version. `packaging/icons/make-icons.sh`
makes every size from them, for both packages, the launcher and the landing
page (`site/public/`). The results are committed, so builds don't need it:
run it by hand after changing a picture.

### Pinned downloads

Updated by hand, with the new checksum:

| What | Where it's pinned |
| --- | --- |
| Ruby source (AppImage) | `RUBY_VERSION`, `RUBY_SHA256` in `packaging/linux/make-appimage.sh` |
| Eclipse Temurin JRE (both packages) | `TEMURIN_*` in `packaging/temurin.sh`; its major version must be the one current Minecraft asks for |
| LDC, for mp-helper (both packages and CI) | `LDC_VERSION`, `LDC_SHA256`, `LDC_WINDOWS_SHA256` in `packaging/ldc.sh` |
| RubyInstaller (MSI) | `RUBY_RELEASE`, `RUBY_SHA256` in `packaging/windows/make-msi.sh` |
| Visual C++ Redistributable, for `vcruntime140.dll` (MSI) | `VCREDIST_*`, `VCRUNTIME_SHA256` in `packaging/windows/make-msi.sh`; the versioned URL is where <https://aka.ms/vc14/vc_redist.x64.exe> redirects |
| linuxdeploy | Its "continuous" build; the build log prints its SHA-256 |

Downloads and the Ruby build are cached in `.cache/packaging/`; delete it to
start fresh.
