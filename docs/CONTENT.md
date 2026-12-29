# Modrinth mods and modpacks: design for 0.7

Status: approved by Bill on 2026-12-29 and implemented, for 0.7.0. This is the plan
for M5 (see [ROADMAP.md](ROADMAP.md)); [Decisions](#decisions) has the
points Bill settled. What was checked against the real
Modrinth is in [What the real servers said](#what-the-real-servers-said).

## Goal and scope

M5 is done when **a Modrinth modpack can be imported and launched**. 0.7 has:

- importing a modpack, from Modrinth or from a `.mrpack` file;
- searching Modrinth for mods and installing them with what they need;
- listing, turning off and removing an instance's mods.

Not in 0.7: CurseForge, resource packs, shader packs and data packs as
search results, exporting packs, updating an imported pack in place, and
updating mods in bulk. The records kept from the start (see
[What is remembered](#what-is-remembered)) are enough to add both kinds of
update later.

## The guiding constraint

As for mod loaders, the home screen and the vanilla flow don't change. A
first-time player still opens the launcher and plays. Two entry points are
added, both where players already look for such things:

- **New instance** gets a second choice, "From a modpack". A pack always
  becomes a new instance and never changes an existing one, so importing
  can't damage anyone's worlds.
- **The mods column** in Advanced options, which only instances with a mod
  loader have, gets "Add mods". An instance without a loader is pointed to
  **Prepare for mods** first.

## Modpacks

### The format

A `.mrpack` is a ZIP with `modrinth.index.json` in its root
([specification](https://support.modrinth.com/en/articles/8802351-modrinth-modpack-format-mrpack)):

| Part | What the launcher does with it |
| --- | --- |
| `formatVersion`, `game` | Must be `1` and `minecraft`; anything else is refused |
| `dependencies` | `minecraft`, and at most one of `fabric-loader`, `quilt-loader`, `forge`, `neoforge`. An id we don't know is refused by name: the pack says it needs something we can't install |
| `files[]` | Downloaded to `path`, checked against `fileSize`, `sha1` and `sha512` |
| `files[].env.client` | `required`, or no `env`: installed. `unsupported`: skipped. `optional`: left out unless the player ticks it |
| `overrides/`, then `client-overrides/` | Copied into the game folder, in that order, the second over the first |
| `server-overrides/` | Ignored |

The loader ids map to our `fabric`, `quilt`, `forge` and `neoforge`. Their
versions need no translation: ours are already stored without the Minecraft
prefix, as packs write them (`47.4.10`). A pack with only `minecraft` makes
a vanilla instance, in a game folder of its own all the same.

### Import, step by step

1. Get the pack: download it, checked, or read the player's file.
2. Read and check the whole index **before anything is downloaded**: every
   path, host, hash and size. A bad pack fails here, at no cost.
3. Install Minecraft, Java and the loader with the existing `install`.
4. Download the files and unpack the overrides into a staging folder,
   `instances/.importing-<random>/game/`.
5. Write `content.json` and `instance.json` in the staging folder, then
   rename it to `instances/<id>/`.

The rename is the only step that makes the instance exist, so a failed or
cancelled import leaves no half-made instance. Staging sits inside
`instances/` so that the rename stays on one volume; `Instances#all` already
skips folders without a readable `instance.json`, and has to skip names
starting with `.importing-` too, for the moment between steps. Folders left
by a crash are removed at the next import once they are a day old. Not
sooner: `mp` and the window can run at the same time.

The instance is named after the pack, cut to the 40 characters names may
have, with a number added if it is taken. Its folder is `own`.

### Safety

A pack is a file from a stranger. The launcher enforces:

- **Paths.** No empty path, absolute path, drive letter, `..`, backslash,
  NUL or control character; on Windows also no reserved names or trailing
  dots and spaces. The result must be inside the game folder. The same check
  covers `files[].path` and override entries.
- **Collisions.** Two `files[]` entries with one path, compared without
  case, are refused: which one wins would depend on the file system. An
  override may replace a downloaded file, as the layering intends.
- **Hosts.** Only `https`, and only the four hosts Modrinth allows:
  `cdn.modrinth.com`, `github.com`, `raw.githubusercontent.com` and
  `gitlab.com`. Redirects may lead elsewhere (GitHub's do); the hashes
  still decide whether the file is accepted.
- **Hashes.** `sha1` and `sha512` are both required, as in the specification.
- **Sizes.** Limits on the index (16 MB), the number of files (10,000) and
  the unpacked overrides (4 GB). Unpacking stops as soon as an entry grows
  past the size it declares, so a ZIP bomb can't fill memory. The numbers
  are starting points.

What it can't enforce: **mods are programs**, and run with the player's
rights. Jars in `overrides/` come with no Modrinth page or hash to check,
and are common (16 in one popular pack). The import dialog says how many
there are, once, without blocking.

## Mods

### Search

`GET /v2/search`, with facets for the project type, the instance's Minecraft
version and its loader, so every result has some build that may fit. Results
show the title, summary, author and downloads. Typing waits 300 ms before it
searches; an empty search lists the most downloaded. Icons are left out of
0.7: most are WebP, which the UI can't be assumed to draw.

### Choosing a version

`GET /v2/project/{id}/version`, filtered by Minecraft version and loader. The
newest `release` wins, else the newest `beta`, else `alpha`; the same rule
Iris uses today, made explicit. On Quilt, mods built for Quilt are preferred
and Fabric ones accepted, since Quilt runs most of them.

### Dependencies

Installing is a plan first and a download second, like moving folders:

- **`required`**: added, then its own dependencies, until nothing is new. A
  `version_id` is honoured when given, otherwise a version is chosen as
  above. Each project is visited once, so cycles end.
- **`optional`**: listed in the plan, not installed.
- **`incompatible`**: if that project is installed or in the plan, the plan
  is refused and names both mods.
- **`embedded`**: ignored, it is inside the jar already.
- **Already installed**: kept as it is. If something pins a different
  version, the plan says so and changes nothing by itself.
- A required mod with no fitting version refuses the whole plan and names
  the mod that wanted it. Half a set of dependencies only moves the error
  into the game.

Jars are downloaded to a staging folder and moved into `mods/` when all of
them are there, as `prepare_iris` does now.

### Listing, turning off, removing

The `mods/` folder is the truth, because players also put jars there by hand.
Each jar is matched to our record by SHA-1; unknown ones are looked up in one
request with `POST /v2/version_files`, and those Modrinth doesn't know are
shown by file name. Offline, the list still works from the record.

Turning a mod off renames it to `*.jar.disabled`, the convention other
launchers use. Removing one warns when an installed mod needs it, and never
removes dependencies by itself.

### Iris and Sodium

`prepare_iris` keeps its own list of jars in `shader.files`. Without care, a
pack that already contains Iris would end up with two copies, which stops the
game from starting. So:

- **Prepare for shaders** looks for Iris and Sodium by project id in the
  instance's mods first. If both are there, it uses them as they are: a
  pack's other mods are made for those versions. (An earlier draft replaced
  them with the latest ones, and Fabulously Optimized stopped starting:
  Sodium Extra and More Culling refused the newer Sodium.)
- With only Sodium there, it prefers the Iris made for that Sodium. Only when
  the player picks an exact Iris version are they replaced.
- Removing one of them in the mods list points to the shader setting when it
  was installed from there.

## What is remembered

`instances/<id>/content.json`, next to `instance.json`:

```json
{
  "format": 1,
  "pack": {"project": "1KVo5zza", "version": "N276l2ON", "name": "Fabulously Optimized", "number": "6.5.0"},
  "files": [
    {"path": "mods/modmenu-11.0.5.jar", "sha1": "2321d8…", "size": 975846,
     "project": "mOgUt4GM", "version": "6lgOkclV", "title": "Mod Menu", "from": "pack"}
  ]
}
```

`from` is `pack`, `player` (chosen) or `dependency`. A pack opened from a
file has no `project`. The file is a cache plus history: if it is lost, the
list is rebuilt from `mods/`, and only `pack` and `from` are gone.

## Backend

| File | Change |
| --- | --- |
| `modrinth.rb` (new) | The API client: search, project, versions, lookup by hash. `shaders.rb` moves onto it, which removes its own Modrinth code |
| `modpack.rb` (new) | Reads and checks a `.mrpack`; downloads nothing |
| `content.rb` (new) | `content.json`, matching `mods/`, the dependency plan |
| `downloader.rb` | `sha512`, and a `cancelled` check between chunks |
| `zip_reader.rb` | Read one entry by name; unpack in chunks with a size limit |
| `download_source.rb` | `SourcedHttp` only does GET; the hash lookup needs POST |
| `instances.rb` | Create an instance from a staging folder; skip `.importing-*` |
| `api.rb`, `cli.rb`, `cli/commands.rb`, `cli/text.rb` | The methods and commands below |

Three things in today's code to know about:

- `Downloader#fetch_all` can't be cancelled. The prepare operations only look
  between steps, which is fine for a few jars but not for a pack of
  hundreds of megabytes.
- `Downloader` keeps an existing file when its **size** matches. In a new
  staging folder that never matters; it must not be pointed at a live `mods/`.
- Changing an instance's folder copies **only its worlds**. For an instance
  with mods, that leaves the mods behind. 0.7 should at least say so before
  the change.

### Protocol 2.3

Additions only, so frontends for 2.2 keep working.

| Method | Purpose |
| --- | --- |
| `content.search` | Mods or modpacks, with paging |
| `content.versions` | The versions of one project that fit |
| `content.list` | An instance's mods |
| `content.plan` | What installing would add, keep or refuse. Changes nothing |
| `content.install` | Installs a plan |
| `content.set_enabled`, `content.remove` | Turn a mod on or off, remove it |
| `modpack.inspect` | Name, versions, sizes, optional files, override jars |
| `modpack.import` | Makes the instance |

`content.install` and `modpack.import` report `progress` and can be stopped
with `operations.cancel`. An import has no instance yet, and `operation` in
`api.rb` is tied to one, so it needs a variant without. New progress stage:
`overrides`. New error codes: `bad_modpack`, `no_fitting_version`,
`incompatible_mods`.

### Command line

```sh
mp modpacks search optimized
mp modpacks import fabulously-optimized        # from Modrinth
mp modpacks import ./MyPack.mrpack --name "My pack"
mp mods search 1.21.1-fabric sodium
mp mods add 1.21.1-fabric modmenu              # shows the plan, then asks
mp mods list 1.21.1-fabric
mp mods disable 1.21.1-fabric modmenu
mp mods remove 1.21.1-fabric modmenu
```

An argument is a file when it ends in `.mrpack`, otherwise a Modrinth slug or
id. Confirmations, `--yes`, `--json` and Chinese follow [CLI-UX.md](CLI-UX.md).

## UI

- **Modpack dialog**: a search box, a results list and "Open a file…". After
  choosing: name, Minecraft and loader version, download size, and Import.
- **Mods dialog**: installed mods, each with on/off and Remove, and a search
  to add more. Adding shows the plan when it brings more than the mod itself.
- **Opening a file** needs a file picker, which Perspex alpha2 lacks. Wrap
  GTK's `FileChooserDialog` on Linux and the standard dialog on Windows. This
  finishes a side quest from the roadmap, too.
- Progress and Cancel reuse the dialog that copies folders.

## Tests

- **`modpack.rb`**: a good pack for each loader and for vanilla; every rule in
  [Safety](#safety) with a pack that breaks it; `env`; override order.
- **Dependencies**: a chain, a cycle, a shared dependency, pinned,
  incompatible, no fitting version, already installed.
- **Import**: failing or cancelling at each step leaves no instance; the name
  is taken; the name is too long.
- **Shaders**: the existing tests pass unchanged on the new client; Iris that
  is already there isn't doubled.
- **By hand, before the release**: import and start one real pack each for
  Fabric, Forge and NeoForge, and add Mod Menu to a Fabric instance. This
  needs a real Minecraft window, so not in CI.

## Order of work

One pull request, built in this order, with the tests passing after each step:

1. `modrinth.rb`, with `shaders.rb` moved onto it; README's outdated status
   and feature list.
2. Modpacks: backend, protocol and `mp modpacks`. This meets the goal of M5.
3. Mods: backend, protocol and `mp mods`.
4. UI, Chinese strings, the Python package and the website.

Modpacks come before mods because the index already lists every file: no
dependency resolution is needed.

## Decisions

1. **Optional files in a pack** are left out by default, and shown as unticked
   checkboxes in the dialog (`--with-optional` in `mp`).
2. **One release**, 0.7.0, with everything above; no release with modpacks in
   `mp` only.
3. **Mainland China**: no mirror in 0.7. BMCLAPI's rules in
   `download_source.rb` don't cover Modrinth, so its files come from Modrinth's
   own servers whatever the download source. How fast that is there is
   **untested**, like the MSI on Windows, and the documentation says so
   instead of promising anything.

## What the real servers said

Checked on 2026-12-29 against `api.modrinth.com/v2`:

- No key was needed. The limit was 300 requests a minute.
- **Fabulously Optimized 6.5.0** (Fabric, 1.21.1): 50 files, all from
  `cdn.modrinth.com`, all `required`, the rest in `overrides/`.
- **Zombie Invade 100 Days** (Forge 47.4.10, 1.20.1): 129 files, all
  `required`, and 16 jars inside `overrides/`.
- The `optional` case and `client-overrides/` weren't seen in these two
  packs, so tests have to cover them with made-up ones.
- Mod Menu 11.0.5 has two `required` dependencies, given by project only, with
  `version_id` null. Choosing versions ourselves is the normal case.
- `POST /v2/version_files` with a SHA-1 returned the right project and version.
