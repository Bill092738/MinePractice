# Mod loaders: design for 0.5

Status: released in 0.5.0 (steps 1 to 4 of the
[order of work](#order-of-work)). Designed by 圆头耄耋 at Bill's request on
2026-12-17, as the plan to argue with before anyone implemented M4 (see
[ROADMAP.md](ROADMAP.md)). The [Implementation](#implementation) section,
added the same day, says how to build it, file by file;
[What the real servers said](#what-the-real-servers-said) records where the
code differs from it, after checking against meta.fabricmc.net and
meta.quiltmc.org.

## The guiding constraint

The home screen and the install flow do not change at all. A first-time
player still opens the launcher and plays vanilla; nothing about mod
loaders is visible until the player goes looking for it.

Mod support is opt-in per instance, and it starts from one button in
Advanced options, next to the instance's folder setting:

> **为添加模组作准备** (Prepare for mods)

Only when the player clicks it does anything happen:

1. A dialog asks which loader framework and which loader version to
   install (Fabric / Quilt first; NeoForge / Forge later, see below).
2. Everything else is the launcher's job. In particular, the instance
   is switched to its own game folder automatically, and the
   shared-folder option becomes greyed out with a note explaining why
   it is unavailable (mods live in the game folder, so a modded
   instance must not share one with vanilla or with other instances).

So the product shape stays "open and play" for vanilla. Adding mods is
a deliberate second step, and the launcher absorbs the bookkeeping
that step creates. Actually adding mod files is out of scope for 0.5;
that is M5 (Modrinth). 0.5 only installs the framework.

## Why Fabric and Quilt first

Fabric's meta API (meta.fabricmc.net) returns a ready-made version
JSON: `inheritsFrom` points at the vanilla version, `mainClass`
becomes the Knot client, and `libraries` are a handful of jars from
Fabric's maven. It is not a new format; it is a patch layer over the
vanilla version JSON. Quilt's meta API is nearly isomorphic.

So the one genuinely new backend capability is **version JSON
merging**: overlay the loader JSON on the vanilla one (libraries
appended, `mainClass` replaced, arguments appended). The downloader,
the rules engine, Java management, and launch plumbing already exist.

NeoForge and Forge are a different magnitude: their installers run
"processors" (deobfuscation, patching) that differ between versions.
They should not hold up the milestone. Ship Fabric + Quilt as 0.5;
NeoForge/Forge follow in a later release, the same way 0.4 shipped
password sign-in while browser sign-in waits on LittleSkin.

## Backend plan

1. **Instance model first.** An instance is currently a name and a
   version (`instances.rb`). Add structured loader fields (loader type
   + loader version) rather than a synthetic version id like the
   official launcher's `fabric-loader-0.16.x-1.21.x`: structured
   fields are easier for the UI and will be needed again for Modrinth
   modpacks in M5. An instance with a loader also records that its
   folder is its own; the shared-folder choice is rejected by the
   backend, not just greyed out in the UI.
2. **Loader meta client.** A new backend file (working name
   `loaders.rb`) that lists loader versions for a Minecraft version
   and fetches the profile JSON. The download-source fallback in
   `download_source.rb` must cover the new hosts (Fabric/Quilt meta
   and maven; BMCLAPI mirrors both).
3. **Merge and launch.** Merged libraries go through the existing
   downloader; classpath assembly stays in `launch_command.rb`.
   Acceptance test, from the roadmap: a Fabric instance with Fabric
   API starts.
4. **Protocol.** `api.rb` grows methods to list loaders/versions for
   an instance's Minecraft version and to prepare an instance for
   mods (install loader, switch folder). PROTOCOL.md documents them
   like the rest.

## UI plan

UI work is with Opus 5.5; this is the shape it needs to fit. The UI is
code-built (no XAML), so a column that only exists for prepared
instances is just a conditional in the layout code; nothing about
Perspex blocks any of this.

- Home screen and instance creation: unchanged.
- Advanced options, per instance: the **为添加模组作准备** button.
  Clicking it opens the loader dialog, described next.

### The loader dialog

The default view is a row of framework blocks, like the More
features popup: each block shows the framework name on top and its
latest version below it. Clicking a block installs that framework at
that version. Most players never need anything else, so the common
path is one click and no version arithmetic.

At the bottom of the dialog is one underlined link, **more
versions**. Clicking it opens a list popup, styled like the home
screen's version list, containing every loader version of every
framework in a single table. The frameworks take turns, one row each,
in alphabetical order: the newest Fabric, the newest Forge, the newest
Quilt, then the second newest of each, and so on; a framework that runs
out of versions drops out and the others go on. (The loader APIs give
no release dates, so the list can't be sorted by them; and since most
players want the newest, the newest of every framework is at the top.)
Each row names its framework and version, and its number: 1 for that
framework's newest, 2 for the one before, which makes a version easy
to find by its place. Picking a row installs
that exact combination. This is the escape hatch for players who
need a specific older loader (a mod that has not updated, a server
that pins one), kept one click away instead of in everyone's face.
- After preparation, selecting that instance and opening Advanced
  options unlocks a **third column** on the right, which only
  prepared instances have. It holds the mod-side controls:
  - open the instance's `mods/` folder;
  - the installed loader and its version, shown plainly;
  - **卸载框架** (uninstall the loader).
- While a loader is installed, the folder setting shows the
  instance's own folder selected, with the shared option greyed out
  and a short explanation of why it is unavailable.

### Uninstalling the loader

Uninstalling only removes the loader; it does not move anything. The
folder choice stays on the instance's own folder, and the shared
option simply stops being greyed out next time Advanced options
opens. If the player wants the shared folder back, they switch it
themselves. This is deliberate: worlds and settings already live in
the own folder, and silently moving them back could overwrite or
strand data. The launcher never relocates a player's files without
being asked.

### Moving an instance folder, with progress

Switching folders (shared to own during preparation, own back to
shared after uninstall, or to a custom folder) can mean copying a
lot of data, so it is a real file operation, not a settings flip:

- The backend does the copy and reports progress through the
  protocol, the same way downloads already report progress
  (bytes copied / total bytes, current file). The copy must be
  cancellable, and the source is only removed after the copy
  finishes and verifies; a cancelled or failed move leaves the
  instance pointing at the original folder, untouched.
- Small moves (or same-volume renames, which are instant) just
  happen. For a large copy, the UI shows a small popup modelled on
  the Windows 8 file-transfer dialog: one progress bar, percentage,
  speed, time remaining, and a cancel button. No other interaction
  is blocked behind it than the instance being moved.
- What counts as "large" is decided up front from the copy plan
  (total bytes and file count are known before copying starts).
  The floor hardware is a 5400 rpm 2.5" laptop drive with a small
  cache, since the launcher is headed for Windows 7 era machines;
  anything slower (running from a USB stick) is out of scope. Such
  a drive copies sequentially at roughly 50-80 MB/s but far slower
  across the many small files a world contains, where seeks
  dominate. So the popup appears when the plan exceeds **64 MB or
  1,000 files**, whichever comes first: below both, even the floor
  drive finishes in about two seconds, which reads as instant;
  above either, the player deserves a progress bar and a cancel
  button. The numbers are a starting point to tune against real
  hardware, not a promise.
- Moving to a custom folder comes in a 0.5.x patch release, after
  0.5.0 has the rest; it uses the same copy, then removes the source.
- The popup is one reusable component for every folder operation
  (prepare, merge back, custom folder), not a one-off: it owns the
  progress display, cancellation, warnings, and conflict questions
  below, so each flow only supplies what is being copied where.

### Worlds follow the instance

Preparation copies the shared folder's worlds into the instance's
own folder, so the player's worlds come with them; from then on the
worlds belong to the instance and evolve independently of the shared
folder. (Copy, not move: the shared folder keeps its copies for the
instances still using it.)

Worlds are the only thing copied. Options, keybinds, screenshots,
resource packs, and the rest stay behind: the launcher offers no way
to edit those today (players use the in-game UI), so copying them
would be invisible state the player cannot inspect or manage from
the launcher. If the launcher grows settings surfaces later, this
can be revisited.

The reverse direction needs care. After uninstalling the loader, if
the player switches back to the shared folder, the instance's worlds
would merge into it, and two things can go wrong:

- A world that was played with mods may not open in vanilla, or may
  open damaged (missing blocks and items become air or vanish). The
  popup must warn about this before merging, in plain language, and
  let the player back out.
- A world name may already exist in the shared folder. The popup
  asks per conflict (or once for all): keep both under a new name,
  replace, or skip. Nothing is overwritten silently.

Both checks happen before any copying starts, so the player answers
every question up front and then just watches the progress bar.

## Implementation

This section turns the plan above into concrete changes, file by file,
written against `main` at 0.4.2. It was checked against the source of
Fabric's meta server (FabricMC/fabric-meta) and of HMCL, a launcher that
already installs Fabric and Quilt; meta.fabricmc.net and meta.quiltmc.org
themselves weren't reachable while writing it. Everything marked
**(verify)** needs one look at the real API before the code relies on it.

### What the loader APIs give us

**Fabric** (`https://meta.fabricmc.net`):

| Request | Answer |
| --- | --- |
| `GET /v2/versions/loader` | Every loader version, newest first: `{separator, build, maven, version, stable}`. Light. |
| `GET /v2/versions/loader/<mc>` | The same list with `intermediary` and `launcherMeta` for each entry. Heavy (hundreds of KB). Status 400 and `[]` if Fabric has no mappings for that Minecraft version. |
| `GET /v2/versions/loader/<mc>/<loader>/profile/json` | A ready-made version file, see below. Status 400 with a message if either version is unknown. |

The profile file (from `ProfileHandler.buildProfileJson`):

```json
{
  "id": "fabric-loader-0.16.9-1.21.4",
  "inheritsFrom": "1.21.4",
  "releaseTime": "<now>", "time": "<now>", "type": "release",
  "mainClass": "net.fabricmc.loader.impl.launch.knot.KnotClient",
  "arguments": {
    "game": [],
    "jvm": ["-XX:+UnlockDiagnosticVMOptions", "-XX:-UseBASE64Intrinsics",
            "-DFabricMcEmu= net.minecraft.client.main.Main "]
  },
  "libraries": [
    {"name": "org.ow2.asm:asm:9.7.1", "url": "https://maven.fabricmc.net/", "sha1": "...", "size": 123},
    {"name": "net.fabricmc:intermediary:1.21.4", "url": "https://maven.fabricmc.net/"},
    {"name": "net.fabricmc:fabric-loader:0.16.9", "url": "https://maven.fabricmc.net/"}
  ]
}
```

Things that matter for us:

- `releaseTime` is the time of the request, not of the loader. **Neither
  Fabric's nor Quilt's API says when a loader version came out.** The
  "more versions" list therefore takes turns between the frameworks
  instead (see "The loader dialog").
- The loader and intermediary entries have only `name` and `url`, no
  checksum. The other libraries come from the loader's own installer file
  and carry `sha1` and `size` at the top level of the entry, not under
  `downloads` **(verify)**. Maven serves a `.sha1` file next to every jar,
  so the missing checksums can be fetched.
- The intermediary entry is left out for Minecraft versions that aren't
  obfuscated (26.x onwards). The code must not expect it.
- The two `-XX` options are only there for 1.18 and newer.

**Quilt** (`https://meta.quiltmc.org`): `/v3/versions/loader`,
`/v3/versions/loader/<mc>`, and `/v3/versions/loader/<mc>/<loader>/profile/json`
**(verify the last one)**. Entries look like Fabric's. Quilt's libraries come
from `https://maven.quiltmc.org/repository/release/` (group `org.quiltmc`) and
Fabric's maven (`net.fabricmc`). Quilt's "hashed" mappings are no longer
used; HMCL ignores them and so do we. Quilt versions with `-beta` in them
are not "latest".

### What the real servers said

Checked on 2026-12-17, when both meta servers could be reached. The
fixtures in `backend/test/fixtures/loaders/` are their answers, trimmed.

- **Fabric's library checksums:** confirmed. `sha1` and `size` are at the
  top of the entry; the loader and intermediary have neither, and their
  maven has `.sha1` files.
- **Fabric's `stable`** marks only the newest release: 0.20.1 is stable,
  0.20.0 and everything older is not, although they were releases. So a
  Fabric version counts as stable when it is the stable one or older, and
  only versions newer than it are betas.
- **Quilt's profile** is at `/v3/versions/loader/<mc>/<loader>/profile/json`
  as expected, but none of its libraries has a checksum: all of them are
  fetched from the mavens' `.sha1` files (11 small requests, four at a
  time). It also lists `org.quiltmc:hashed`; it is kept, as Quilt's own
  installer does.
- **Quilt ignores `?limit=1`**: `/v3/versions/loader/1.21.4?limit=1` is 900
  KB. Whether a loader has a build for a Minecraft version therefore comes
  from `/versions/game` (about 30 KB, the versions it has mappings for),
  for both loaders. It is the same for every Minecraft version, so it is
  saved whole and the dialog works offline for any version.
- **No build** is status 400 and `[]` for Fabric, 404 for Quilt. Quilt has
  no build for 26.x yet; Fabric does, without intermediary.
- **BMCLAPI's maven has no `.sha1` files** (404) and its copy of Fabric's
  meta server was very slow. Both fall back to Fabric's own servers.
- An instance on a **custom folder** keeps it when prepared for mods: it is
  already not the shared folder, and the launcher doesn't move the player's
  own folder. Only shared becomes own.
- One more error code, `copy_failed`, for a copy that fails for another
  reason than a full disk (a file that can't be read, say).

What building the UI showed, in Perspex alpha2:

- A window is sized to its content once, when it opens. So Advanced
  options **opens again** at its new size after preparing for mods or
  uninstalling the loader (keeping what was typed), instead of growing a
  third column in place; and the loader dialog, the progress window and the
  error line keep fixed room for text that only arrives later.
- A window opened from a progress callback isn't drawn until the request
  ends. The copy's progress window therefore opens **before** the request,
  since the plan already says whether the copy is large; while preparing for
  mods it shows the download first, then the copy.
- Text that wraps needs a width to be measured with all its lines; radio
  buttons, labels and the confirm dialog's message get one.
- A disabled radio button looks like any other, so the shared folder is
  also drawn faded while a loader is installed.

**BMCLAPI** mirrors Fabric (HMCL's rules: `https://meta.fabricmc.net` to
`<root>/fabric-meta`, `https://maven.fabricmc.net` to `<root>/maven`). HMCL
has no rule for Quilt, so with the mirror on, Quilt's own files still come
from Quilt's servers. Intermediary comes from Fabric's maven and is
mirrored either way. The mirror stays an option, as it is today; how fast
each loader downloads in a given country is not something MinePractice
tries to solve.

### Backend

**1. Version files that inherit (`version_details.rb`)**

- `VersionDetails.merge(parent, child)` returns a new `VersionDetails` whose
  data is the parent's, with:
  - `id`: the child's;
  - `jar`: the parent's id (the official launcher's name for "use this
    version's client jar");
  - `mainClass`: the child's;
  - `arguments.game` and `arguments.jvm`: the parent's, then the child's;
  - `libraries`: the child's, then the parent's, leaving out a parent
    library whose `group:artifact[:classifier]` the child already has
    (the loader's copy wins);
  - everything else (`downloads`, `assetIndex`, `javaVersion`, `logging`):
    the parent's.
- If the parent has `minecraftArguments` instead of `arguments` (1.12.2 and
  older), `merge` raises `BadResponseError`. Fabric and Quilt start at 1.14,
  so this never happens with real data; it keeps the merge simple.
- New `VersionDetails#jar_id` (`data["jar"] || id`). `client_jar` uses it for
  the path, so a loader version uses the vanilla jar in
  `versions/<mc>/<mc>.jar`.
- `build_library`: when an entry has no `downloads`, take `sha1` and
  `size` from the entry itself, if it has them.

**2. Loader meta client (`loaders.rb`, new)**

```ruby
module MinePractice
  class Loaders
    Build = Data.define(:type, :version, :stable)
    TYPES = %w[fabric quilt].freeze

    def initialize(http:)              # a SourcedHttp
    def list(minecraft)                # => {loaders: [{type:, name:, available:, reason:, latest:, versions: [Build]}],
                                       #     all: [Build]}  (taking turns, see below)
    def profile(type, minecraft, loader)  # => Hash, the profile JSON
  end
end
```

- `list` asks `/versions/loader` (the light list) once per type, and
  `/versions/loader/<mc>?limit=1` to learn whether the type has a build for
  this Minecraft version (status 400 or an empty list means no). With no
  build, `available: false` and `reason` "Fabric has no build for 1.8.9
  yet." `latest` is the first `stable` entry (Quilt: the first without
  `-beta`).
- Fabric and Quilt loaders don't depend on the Minecraft version, so the
  light list is the full list of builds for every version they support.
- `all` is the "more versions" list in its final order, so the UI only
  shows it: the available loaders take turns in alphabetical order of
  their names (Fabric, Forge, NeoForge, Quilt once those exist), one
  build each, newest first within each loader, until every list runs
  out. Each entry also gets `rank`, its place in its own loader's list
  (1 is the newest). Unavailable loaders are left out.
- Both lists are saved to `versions/loaders-<type>.json` after each fetch,
  so the dialog works offline with `cached: true`, like `versions.list`.
- `profile` fetches the profile JSON, checks it has `id`, `inheritsFrom`
  equal to `minecraft`, `mainClass` and `libraries`, and fills in a `sha1`
  for every library without one by fetching `<url>/<maven path>.sha1`
  (about two small requests per install).
- Errors: `HttpError` / `BadResponseError` as usual. A Minecraft version
  with no build: `InvalidRequestError` with code `no_loader_build`.

**3. Where loader versions live (`paths.rb`)**

`Layout#loader_version_id(type, minecraft, loader)` returns our own id,
`"<mc>-<type>-<loader>"` (for example `1.21.4-fabric-0.16.9`). We don't use
the loader's own id: Fabric names obfuscated versions after the intermediary
version, and our name is always predictable, which the offline path below
needs. The profile is saved, with its checksums filled in, at
`versions/<that id>/<that id>.json`, like any version file. A given loader
version for a given Minecraft version never changes, so once saved it is
never fetched again.

**4. Installing and launching (`installer.rb`, `launch_command.rb`)**

- `Installer#install(version_id, loader: nil, ...)`. With `loader`
  (`{"type" => "fabric", "version" => "0.16.9"}`):
  1. install the vanilla version as today, up to having its
     `VersionDetails` (version file, asset index, Java);
  2. `progress.call(stage: "loader")`; read the saved profile, or fetch and
     save it through `Loaders#profile`;
  3. `details = VersionDetails.merge(vanilla, VersionDetails.new(profile))`
     and continue as today with the merged details: one `fetch_all` for the
     client jar, all libraries, assets and Java, so the progress bar covers
     everything once.
  4. write the installed marker for both the vanilla id and the loader id.
- Natives are unpacked into `versions/<loader id>/natives`, so a modded and
  a vanilla instance of the same version can run at the same time without
  one clearing the other's natives.
- `LaunchCommand#classpath` uses `layout.client_jar(details.jar_id)`. Nothing
  else changes: the main class, the arguments and `${version_name}` (which
  becomes the loader id and shows in F3, as in the official launcher) all
  come from the merged details.

**5. Download source (`download_source.rb`)**

Add to `BMCLAPI_RULES`:

```ruby
"https://meta.fabricmc.net" => "#{BMCLAPI_ROOT}/fabric-meta",
"https://maven.fabricmc.net" => "#{BMCLAPI_ROOT}/maven",
```

Quilt gets no rule (see above). The test in `downloader_test.rb` that
covers the rules gets two more cases.

**6. Instances (`instances.rb`)**

`Instance` gets two fields, saved in `instance.json`:

| Field | Type | Meaning |
| --- | --- | --- |
| `loader` | object or null | `{"type": "fabric", "version": "0.16.9"}` |
| `played_with_mods` | boolean | Set the first time the instance is played with a loader, and never cleared. Decides the "this world was played with mods" warning |

Rules in `Instances#update`, so the backend refuses what the UI greys out:

- `folder: "shared"` with a loader: refused, "Instances with mods need a
  game folder of their own".
- `version` with a loader: refused, "Remove the mod loader first, or
  prepare the instance again for the new version". Mods are made for one
  Minecraft version.
- `loader: null` removes the loader. Setting a loader through `update` is
  refused; that is `instances.prepare_mods`.

`instance_data` (in `api.rb`) adds `loader` (with a `name` for display,
"Fabric 0.16.9") and `played_with_mods`, and `installed` checks the loader
id's marker when there is a loader.

**7. Copying worlds (`world_copy.rb`, new)**

One class for every folder operation the UI's popup shows.

```ruby
class WorldCopy
  LARGE_BYTES = 64 * 1024 * 1024
  LARGE_FILES = 1000
  CHUNK = 1024 * 1024

  Plan = Data.define(:from, :to, :worlds, :bytes, :files, :large)
  World = Data.define(:name, :bytes, :files, :conflict, :played_with_mods)

  def self.plan(from_game_dir, to_game_dir, played_with_mods:)  # => Plan
  def run(plan, resolutions:, progress:, cancelled:)            # => {copied:, skipped:, renamed: {}, backups: [{world:, path:}]}
end
```

- `plan` lists the world folders in `<from>/saves` (folders with a
  `level.dat`), adds up their sizes and file counts, and marks a world as
  a `conflict` when `<to>/saves/<name>` exists. `large` is the 64 MB /
  1,000 files rule from the design; the backend decides it, so the UI
  and `mp` agree.
- `run` first makes a fresh plan and compares it: if the worlds or the
  conflicts changed, or a conflict has no resolution, it fails with
  `folder_conflict` and copies nothing.
- It copies into a staging folder on the destination,
  `<to>/saves/.minepractice-incoming-<random>/`, in 1 MB chunks (`read`
  and `write`), checking `cancelled` between chunks and reporting
  `progress(stage: "copying", files_done:, files_total:, bytes_done:,
  bytes_total:, current:)` at most four times a second, like the
  downloader. File times are kept (`File.utime`). Symbolic links are
  skipped, never followed.
- After the copy, each file's size is compared with the source's.
  Reading everything a second time to hash it would double the time on
  the slow drives the design is aimed at, and a size check plus no I/O
  errors is what file managers do.
- Only then are the worlds moved out of the staging folder into
  `<to>/saves`, one rename each (same folder, so instant and atomic):
  - `keep_both`: the copy gets a free name, "My World (2)". Only the
    folder name changes; the name in the game's list comes from
    `level.dat` and stays the same, which is fine for now (renaming it
    means writing NBT, which only mp-helper can, and that is optional);
  - `replace`: the existing world is first moved to
    `<to>/minepractice-backups/<name> <date time>/`, not deleted. That
    folder is next to `saves`, not in it, so the game doesn't list the
    backups, and its name says what it is to a player who finds it. The
    launcher never deletes backups; the player does, when they want;
  - `skip`: not copied (already left out while copying).
- Cancelled, failed or out of disk space: the staging folder is deleted
  and nothing in `<to>` has changed. Ruby's standard library can't ask
  for free disk space, so there is no check up front; `Errno::ENOSPC`
  while copying becomes the error `disk_full`.
- The source is never changed: this is a copy (the design's "Copy, not
  move").

**8. The API (`api.rb`) and protocol**

New methods, all compatible additions (protocol stays 2):

| Method | Params | Result |
| --- | --- | --- |
| `loaders.list` | `minecraft` | `{minecraft, loaders: [{type, name, available, reason, latest, versions: [{version, stable}]}], all: [{type, name, version, stable, rank}], cached}` |
| `instances.folder_plan` | `id`, `folder`, `custom_folder` (optional) | The `WorldCopy::Plan` for moving to that folder: `{worlds: [{name, bytes, files, conflict, played_with_mods}], bytes, files, large}` |
| `instances.change_folder` | `id`, `folder` (`"shared"` or `"own"` in 0.5.0; `"custom"` in a 0.5.x), `resolutions` (`{world name: "keep_both" / "replace" / "skip"}`), `operation` (optional name) | Copies the worlds, then saves the folder. Progress: `copying`. Returns `{instance, backups: [{world, path}]}` |
| `instances.prepare_mods` | `id`, `loader`, `loader_version` (optional: the latest), `resolutions`, `operation` | Installs the loader, copies the worlds if the instance used the shared folder, then saves `loader` and `folder: "own"`. Returns `{instance, backups}`, like `change_folder` |
| `operations.cancel` | `operation` | `{cancelled: true/false}`. Stops a `change_folder` or `prepare_mods` with that name (fails with `cancelled`) |

`instances.prepare_mods`, step by step, in an order where a failure at
any step leaves the instance as it was:

1. Check: the instance exists, isn't running or busy, and its version
   has a build of the loader. Mark it busy.
2. Install the loader version (progress: the install stages, with
   `loader` after `version`). Network problems end here, with nothing
   changed.
3. If the instance used the shared folder: copy the worlds into its own
   folder (progress: `copying`). Cancelling ends here, with nothing
   changed.
4. One `JsonFile.write` of `instance.json` with `loader` and
   `folder: "own"`.

On an instance that already has a loader, `prepare_mods` changes the
loader or its version; no worlds are copied, because the folder is
already its own.

Busy instances: long operations must not hold `@lock`. A new set,
`@busy`, works like `@running`: `game.launch`, `instances.delete`,
`change_folder` and `prepare_mods` refuse a busy instance with
`instance_running` and a message that says what is going on ("My Mods is
being prepared for mods"). A copy is also refused while any instance
that plays in its source or destination folder is running, because the
game holds `session.lock` and keeps writing.

`operations.cancel` works like `accounts.cancel_login`: a Hash of
operation names to a cancel flag, under `@lock`.

New error codes, each with a Chinese explanation in `Strings.Describe`:

| Code | Meaning |
| --- | --- |
| `no_loader_build` | The loader has no build for this Minecraft version (yet) |
| `folder_conflict` | The worlds to copy changed since the plan, or a conflict has no answer; ask again |
| `disk_full` | The disk ran out of space while copying; nothing was changed |

`cancelled` now also covers cancelled operations, not only sign-ins.

`game.launch` passes `loader: instance.loader` to `install` and sets
`played_with_mods` the first time.

Opening the `mods` folder needs a new method too, because `browser.open`
only opens web pages: `instances.open_folder` with `id` and `folder`
(`"game"`, `"mods"` or `"backups"`), which creates the folder if needed and opens it
with `xdg-open` / `explorer.exe` / `open`. The backend picks the path, so
the UI can't be used to open anything else.

**9. Command line (`cli.rb`)**

```text
mp loaders VERSION [--json]                         List Fabric and Quilt builds for a Minecraft version
mp instances prepare-mods INSTANCE [--loader fabric|quilt] [--loader-version V]
                         [--on-conflict keep-both|replace|skip]
mp instances remove-loader INSTANCE
```

`prepare-mods` without `--on-conflict` stops before copying when there
are conflicts and lists them. Ctrl+C sends `operations.cancel`.

### UI

New files and changes in `src/MinePractice/`:

- `Models/InstanceInfo.cs`: `Loader` (type, version, name, or null) and
  `PlayedWithMods`.
- `AdvancedOptionsDialog.cs`:
  - without a loader: a **为添加模组作准备** button under the folder
    choices, opening `LoaderDialog`;
  - with a loader: the shared choice is disabled with a hint, and a third
    column shows the loader's name and version, **打开模组文件夹**
    (`instances.open_folder`), **更改版本** (`LoaderDialog` again) and
    **卸载框架** (`ConfirmDialog`, then `instances.update` with
    `loader: null`);
  - Save: when the folder choice changed between shared and own, call
    `instances.folder_plan` first; with worlds to copy, show
    `FolderCopyDialog` and save through `instances.change_folder`;
    otherwise, and for a custom folder until the 0.5.x release that
    moves it, `instances.update` as today.
  - Three columns of today's 400 px make the window about 1,300 px wide,
    too wide for a 1,280 or 1,024 px screen of the Windows 7 era. Make
    each column 320 px when the third is shown. (0.5.1 changed this: the
    two columns stay 440 px and 16:10, and the mods column, 260 px, only
    makes the window wider.)
- `LoaderDialog.cs` (new): calls `loaders.list` for the instance's
  Minecraft version and shows one block per type, laid out like the
  entries of `MoreFeaturesDialog` (name above, latest version below,
  greyed out with `reason` when not available). A click runs
  `prepare_mods` through `FolderCopyDialog`. At the bottom, a **更多版本**
  link (a `Button` styled as underlined text; alpha2 has no hyperlink
  control) opens `LoaderVersionsDialog`.
- `LoaderVersionsDialog.cs` (new): a `ListBox` with a `DataTemplate`, like
  the version list in `NewInstanceDialog`, showing `all` from
  `loaders.list` in the order the backend sends it. One row per build:
  the loader's name, the version, its `rank` ("#1", "#2", ...) and
  "beta" when it isn't stable. Picking one returns it to `LoaderDialog`.
- `FolderCopyDialog.cs` (new), the reusable popup. It gets the plan and a
  function that sends the request (`prepare_mods` or `change_folder`)
  with given resolutions and operation name:
  1. warnings first: if any world has `played_with_mods` and the target
     is shared or another instance's folder, the plain-language warning,
     with Continue and Cancel;
  2. conflicts: one row per conflicting world with three choices (keep
     both, replace, skip) and an "apply to all" choice;
  3. then the request; if the plan is `large`, the window shows a
     `ProgressBar`, the percentage, speed and time left (worked out from
     `bytes_done` over time in the UI: that is display, not a decision)
     and Cancel, which sends `operations.cancel`. If not large, the
     dialog stays hidden and only the main window's progress bar moves;
  4. if the result has `backups`, a message saying which worlds were
     replaced and where the old ones are now, with the full path and an
     **打开备份文件夹** button (`instances.open_folder`, `"backups"`).
- `Strings.cs`: every new text in both languages. Suggested Chinese, in
  the UI's Microsoft style:

  | Key | English | 中文 |
  | --- | --- | --- |
  | `PrepareForMods` | Prepare for mods | 为添加模组作准备 |
  | `ChooseLoader` | Choose a mod loader | 选择模组加载器 |
  | `MoreVersions` | More versions | 更多版本 |
  | `NoBuildFor(v)` | No build for {v} yet | 尚无适用于 {v} 的版本 |
  | `OpenModsFolder` | Open the mods folder | 打开模组文件夹 |
  | `ChangeLoaderVersion` | Change version | 更改版本 |
  | `UninstallLoader` | Uninstall the loader | 卸载框架 |
  | `SharedNeedsNoMods` | Instances with mods need a folder of their own. | 具有模组的实例需要其自己的文件夹。 |
  | `CopyingWorlds` | Copying your worlds | 正在复制您的世界 |
  | `TimeLeft(t)` | About {t} left | 大约剩余 {t} |
  | `ModdedWorldWarning` | These worlds were played with mods. Without the mods, they may not open, or blocks and items from mods will be gone. | 这些世界曾在有模组的情况下游玩。如果没有这些模组，它们可能无法打开，或者来自模组的方块和物品将会消失。 |
  | `KeepBoth` / `Replace` / `Skip` | Keep both / Replace / Skip | 保留两者 / 替换 / 跳过 |
  | `BackupSaved(world, path)` | We replaced {world}. The old copy is saved in {path}. | 我们已替换 {world}。旧的副本已保存在 {path}。 |
  | `OpenBackupFolder` | Open the backup folder | 打开备份文件夹 |
  | `FolderHint(inUse)` (changed) | ... Now in use: {inUse}. When you change this, your worlds are copied to the new folder. | ……当前正在使用：{inUse}。当您更改此项时，您的世界将被复制到新的文件夹。 |

  The error codes above need their `Describe` entries too.

### Tests

Backend (minitest, offline, through `FakeHttp`):

- `version_details_test.rb`: merge order of libraries and arguments, the
  child's library winning, `jar_id`, no intermediary (26.x), legacy parent
  refused, `sha1` and `size` taken from the top of a library entry.
- `loaders_test.rb` (new): list with and without a build, `latest` for
  Fabric (`stable`) and Quilt (no `-beta`), the saved list when offline,
  missing `.sha1` filled in, a profile whose `inheritsFrom` doesn't match
  refused.
- `installer_test.rb`: a whole Fabric install and launch against faked
  servers, like the existing vanilla one: classpath has the loader
  libraries and the vanilla jar once, main class is Knot, the profile is
  saved and the second install is offline.
- `world_copy_test.rb` (new), in a temporary folder: plan sizes and
  conflicts; `keep_both`, `replace` (old world in `minepractice-backups`,
  and listed in `backups`),
  `skip`; cancel half way leaves the destination as it was; a changed
  plan fails with `folder_conflict`; symbolic links skipped; ENOSPC (by
  stubbing `write`) cleans up.
- `instances_and_settings_test.rb`: shared folder and version change
  refused with a loader, `loader: null` accepted, old `instance.json`
  files without the new fields still load.
- `server_test.rb`: the new methods' message shapes; `cli_and_paths_test.rb`:
  the new commands.

Fixtures: save real answers once, on a machine that can reach the servers:

```sh
mkdir -p backend/test/fixtures/loaders
curl -s https://meta.fabricmc.net/v2/versions/loader > backend/test/fixtures/loaders/fabric-loader.json
curl -s 'https://meta.fabricmc.net/v2/versions/loader/1.21.4?limit=1' > backend/test/fixtures/loaders/fabric-loader-1.21.4.json
curl -s https://meta.fabricmc.net/v2/versions/loader/1.21.4/0.16.9/profile/json > backend/test/fixtures/loaders/fabric-profile-1.21.4.json
curl -s https://meta.quiltmc.org/v3/versions/loader > backend/test/fixtures/loaders/quilt-loader.json
curl -s https://meta.quiltmc.org/v3/versions/loader/1.21.4/0.27.1/profile/json > backend/test/fixtures/loaders/quilt-profile-1.21.4.json
```

Use the newest loader versions at the time, and add one profile for a
26.x version (no intermediary). This is also when the **(verify)** points
above get checked.

By hand, before the release (the roadmap's "done when"):

- Fabric on 1.21.x with Fabric API dropped into `mods/`: starts, and
  Fabric API shows in the mod list.
- Quilt on the same version with Fabric API (Quilt runs Fabric mods).
- Fabric on 1.16.5 (Java 8, old-style natives) and on a 26.x version.
- Prepare with a few large worlds (over 64 MB): the popup, cancel half
  way, prepare again; merge back with a name conflict.
- With the BMCLAPI mirror on.
- Offline after installing: a prepared instance still starts.

### Order of work

One topic per pull request, as CONTRIBUTING.md asks:

1. **Backend: loaders.** Steps 1 to 6, `loaders.list`, `game.launch`
   with a loader, and a first `instances.prepare_mods` that refuses
   instances on the shared folder (no copying yet), with `mp loaders` and
   `mp instances prepare-mods`. Done when `mp` can prepare and start a
   Fabric instance with Fabric API in its own folder.
2. **Backend: copying worlds.** Step 7, `folder_plan`, `change_folder`,
   `prepare_mods`, `operations.cancel`, `open_folder`, the new error codes
   and PROTOCOL.md.
3. **UI.** Everything in the UI section.
4. **Release 0.5.0.** Changelog, README feature list, roadmap.
5. **0.5.x patch releases.** Moving to a custom folder with the copy
   (`change_folder` with `"custom"`, removing the source after the copy
   is checked). Until then, choosing a custom folder works as today and
   copies nothing.

NeoForge and Forge come after 0.5 and fit the same model (`loader.type`
`"neoforge"`, its own version id), but their installer's processors are a
separate design.

## Decisions

Made by Bill on 2026-12-17, and already worked into the plan above:

- **Order of "more versions":** the loaders take turns, one row each,
  newest first, rather than one loader after another. Most players are
  after the newest; everyone else opened Advanced options on purpose and
  knows what they're looking for, and the numbers make a version easy
  to find by its place.
- **Folder changes without mods copy worlds too.** Every folder switch in
  Advanced options goes through the copy and the popup. The `FolderHint`
  text changes to say so. `instances.update` keeps its old meaning (no
  copy) for other programs.
- **Replace keeps a backup,** in `minepractice-backups` next to `saves`,
  and the popup says where it is afterwards.
- **Moving to a custom folder** comes in a 0.5.x patch release.
- **Download speed is out of scope.** Quilt ships with Fabric in 0.5.0.
  The BMCLAPI mirror stays an option for what it mirrors; nothing more is
  done about how fast a loader downloads in any one country.

## Open questions

None blocking. Snapshot instances get loaders too: if the loader
meta API lists a build for that Minecraft version, it is offered;
if not, the dialog says so for that instance.
