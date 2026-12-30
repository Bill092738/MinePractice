# Backend protocol

The UI starts the backend as a child process (`mp serve`) and talks to it over
stdin/stdout. Every message is one line of UTF-8 JSON. The backend writes
diagnostics to stderr, never to stdout. It exits when its stdin is closed.

Protocol version: **2.4**. The version has two parts:

- `protocol`, the major part, an integer, changes only when a change would
  break the other side. Version 2 (launcher 0.2) added instances and
  settings; `game.launch` now takes an instance instead of a version.
- `protocol_minor` counts compatible additions within a major version, and
  goes back to 0 when the major part changes. It was added in 2.1 (launcher
  0.5.3), together with the handshake fields of `hello`; a backend that
  doesn't report it speaks 2.0.

Version 2.0 is version 2 with the additions that were written down per
release before minor numbers existed: launcher 0.2.3 added `features.list`,
`servers.list` and `server.ping`, and the error codes they use. Launcher
0.4 added skin-server accounts (the `accounts.*` methods, `browser.open`,
the `device_code` event, the `account` parameter of `game.launch` and three
error codes). Launcher 0.5 added mod loaders: `loaders.list`,
`instances.prepare_mods`, copying worlds between game folders
(`instances.folder_plan`, `instances.change_folder`, `operations.cancel`),
`instances.open_folder`, the instance fields `loader` and
`played_with_mods`, the progress stages `loader` and `copying`, and four
error codes. Version 2.2 adds shader loaders: `shaders.list`,
`instances.prepare_shaders`, the instance field `shader`, `shaderpacks` in
`instances.open_folder`, `"shader": null` in `instances.update`, the
progress stage `shader`, and the error codes `no_shader_build` and
`incompatible_loader`. Version 2.3 adds mods and modpacks from Modrinth: the
`content.*` and `modpack.*` methods, `mods_left_behind` in
`instances.folder_plan`, the progress stage `overrides`, and the error codes
`bad_modpack`, `unknown_project`, `unknown_mod`, `no_loader`,
`no_fitting_version`, `incompatible_mods` and `managed_by_shader`. Version 2.4
adds `accounts.login_microsoft`, the account `method` `microsoft`, and
`microsoft_accounts` in `features.list`.

**Reading tolerantly.** Both sides ignore what they don't know: unknown
fields in any object, unknown events, and unknown values of a field with a
fixed set of values (a `progress` stage, an instance's `folder`), which are
passed on as plain strings. This is what makes additions compatible; a
reader that refuses an unknown field breaks the first time one is added.

**Frontends released on their own**, such as the Python package in
[`python/`](../python/README.md), call `hello` first, with the version they
speak, and compare it with the backend's answer: a major version between
`protocol_oldest` and `protocol` means go; outside that range, the side
whose version is older needs updating, and the frontend says so in those
words. Before calling a method, a frontend checks it is in `hello`'s
`methods`, so a new frontend on an old launcher can say "this launcher is
too old for `instances.prepare_mods`" instead of failing with
`unknown_method`. (The UI ships with the backend, always of the same
version, and doesn't need this.)

## Messages

**Request** (UI → backend). `id` is any number or string, unique among
requests still in flight. `params` is optional and defaults to `{}`.

```json
{"id": 1, "method": "versions.list", "params": {"type": "release"}}
```

**Result** (backend → UI): the request succeeded. Exactly one result or error
answers each request.

```json
{"id": 1, "result": {"latest": {...}, "versions": [...]}}
```

**Error** (backend → UI): the request failed. `id` is `null` if the request
couldn't be read at all.

```json
{"id": 1, "error": {"code": "http_error", "message": "could not reach piston-meta.mojang.com: ..."}}
```

**Event** (backend → UI): something happened. With an `id`, it is about that
request and arrives before its result. Without one, it is about the backend.

```json
{"event": "ready", "data": {"version": "0.5.3", "protocol": 2, "protocol_minor": 1}}
{"id": 1, "event": "progress", "data": {"stage": "fetching_manifest"}}
```

Requests run concurrently, so results can arrive in any order. Match them by `id`.
A request can be long-lived: `game.launch` answers only when the game exits,
and sends events the whole time it runs.

## Events

| Event | `id` | `data` |
|---|---|---|
| `ready` | none | `version`, `protocol`, `protocol_minor` (since 2.1). Always the first message. |
| `progress` | request | Varies by method. Always has `stage`. |
| `started` | request | `game.launch`: the game is running. `pid`, `log_file`. |
| `log` | request | `game.launch`: one log entry. `message`, and for the game's own log lines also `level`, `logger`, `thread` and `time` (ISO 8601, UTC). |
| `device_code` | request | `accounts.login_browser` and `accounts.login_microsoft`: the code to show. `login`, `user_code`, `verification_uri`, `verification_uri_complete` (or null), `expires_in` (seconds). |

## Error codes

| Code | Meaning |
|---|---|
| `parse_error` | The request line wasn't valid JSON. |
| `invalid_request` | Not an object, no `id`, no `method`, or bad `params`. |
| `unknown_method` | No such method. |
| `http_error` | A server couldn't be reached, timed out or answered with an error status. |
| `bad_response` | A server answered with data the backend didn't understand. |
| `download_failed` | Files couldn't be downloaded or failed their checksum, even after retries. |
| `bad_archive` | An archive (a natives jar, a modpack) couldn't be unpacked. |
| `unsupported` | Not possible on this platform, e.g. Mojang has no Java runtime for it. |
| `instance_running` | The instance's game is running, so it can't be deleted or started again; or the instance is busy (being prepared for mods, its worlds being copied), or a game plays in a folder that is being copied. The message says which. |
| `helper_unavailable` | mp-helper, which this needs, is missing, couldn't start or has another version. The message says which. |
| `server_unreachable` | A Minecraft server couldn't be found or connected to, or didn't answer in time. |
| `bad_file` | A file of the game (such as `servers.dat`) couldn't be read or is damaged, or a skin isn't a valid skin. |
| `auth_failed` | A skin server, Microsoft, Xbox Live or Minecraft refused to sign in: a wrong password, a player who said no in the browser, or a code that expired. The message is the server's, when it gives one. |
| `account_expired` | A saved sign-in no longer works; the player has to sign in again. |
| `cancelled` | A sign-in waiting for the browser was cancelled (`accounts.cancel_login`), or an operation was (`operations.cancel`). |
| `no_loader_build` | The mod loader has no build for this Minecraft version (yet), or no such loader version. |
| `no_shader_build` | The shader loader has no build for this Minecraft version (yet), or no such shader version. |
| `incompatible_loader` | The shader loader cannot be combined with the instance's current mod loader (for example OptiFine with Fabric or Quilt). |
| `folder_conflict` | The worlds to copy changed since `instances.folder_plan`, or a world whose name is taken has no answer in `resolutions`. Plan again and ask the player. |
| `disk_full` | The disk ran out of space while copying worlds. Nothing was changed. |
| `copy_failed` | Copying worlds failed for another reason (a file couldn't be read or written). Nothing was changed. |
| `bad_modpack` | The modpack is damaged or unsafe, or needs something the launcher can't install. The message says what. |
| `unknown_project` | Modrinth has no project or version with this name or id. |
| `unknown_mod` | The instance has no such mod. |
| `no_loader` | The instance has no mod loader; prepare it for mods first. |
| `no_fitting_version` | The mod, or one it needs, has no version for the instance's Minecraft and mod loader. The message names both. |
| `incompatible_mods` | Modrinth says two of the mods don't work together. The message names them. |
| `managed_by_shader` | The mod (Iris or Sodium) was installed by `instances.prepare_shaders` and is removed by removing the shader loader. |
| `internal_error` | A bug in the backend (or in mp-helper). Details are on its stderr. |

The UI adds one code of its own, `backend_not_running`: the backend couldn't
be started or has exited.

## Methods

### `hello`

The handshake. Params (optional): `protocol` and `protocol_minor`, whole
numbers: the version the caller speaks. Today's backend speaks one version,
so it only checks that they are numbers; a later one may answer in the
shapes of the version given.

Returns the backend's version, the protocol versions it serves (since 2.1:
`protocol_minor`, and `protocol_oldest`, the oldest major version it still
serves) and, since 2.1, `methods`: every method this backend has. Which of
them work on this computer (mp-helper present or not) is `features.list`'s
answer, a different question.

```json
{"name": "minepractice", "version": "0.5.3", "protocol": 2, "protocol_minor": 1, "protocol_oldest": 2,
 "methods": ["hello", "paths", "versions.list", "..."]}
```

### `paths`

Returns `{"data_dir": "...", "game_dir": "..."}`: where the launcher keeps its
data, and the game folder instances share by default. See
`backend/lib/minepractice/paths.rb`.

### `versions.list`

Params: `type` (optional): `"release"`, `"snapshot"`, `"old_beta"` or
`"old_alpha"`. If it's left out or `null`, every version is returned.

Progress: `{"stage": "fetching_manifest"}`.

Returns the versions newest first. `installed` is true once a
`version.install` (or `game.launch`) of that version has completed. Each
successful fetch is saved in the data dir; if Mojang can't be reached, the
saved list is returned with `cached: true`.

```json
{
  "latest": {"release": "26.4", "snapshot": "26.4.1-rc-1"},
  "versions": [
    {"id": "26.4", "type": "release", "url": "https://piston-meta.mojang.com/...",
     "sha1": "...", "release_time": "2026-12-08T10:00:00Z", "installed": true}
  ],
  "cached": false
}
```

### `version.install`

Params: `id`, a version id such as `"1.21.4"`.

Downloads everything the version needs that isn't there yet: its version
file, client jar, libraries, natives, assets, log configuration and the Java
runtime it was built for. Files that are already present are kept. An
installed version can be installed again offline.

Progress, in this order:

| `stage` | Meaning |
| --- | --- |
| `version` | Fetching the version file |
| `loader` | Only with a mod loader (`game.launch` of a prepared instance, `instances.prepare_mods`): its version file, fetched the first time and then kept |
| `shader` | Only with a shader loader (`instances.prepare_shaders`, `game.launch` of an OptiFine instance): downloading Iris + Sodium jars or building the OptiFine profile |
| `java` | Checking the Java runtime |
| `assets` | Fetching the asset index |
| `downloading` | Downloading; also `files_done`, `files_total`, `bytes_done`, `bytes_total`. Sent a few times a second. |
| `natives` | Unpacking native libraries |
| `done` | Finished; the version now counts as installed |

Returns `{"id": "1.21.4", "java": "/path/to/runtimes/java-runtime-delta/bin/java"}`.

If the version needs the major version of the Java that comes with the
launcher (Java 25, for current Minecraft), that one is used: it is copied to
`runtimes/bundled-<version>` in the data dir the first time, and nothing is
downloaded for Java. Other versions get Mojang's runtime, as above.

Downloads use the `download_source` setting. With `"bmclapi"`, each file is
tried on the BMCLAPI mirror first and on Mojang's servers after that.

### `settings.get`

Returns the settings, kept in `settings.json` in the data dir:

| Name | Type | Default | Notes |
| --- | --- | --- | --- |
| `player_name` | string | `"Player"` | Offline account name: 3 to 16 letters, digits or underscores |
| `memory_mb` | integer | `2048` | Maximum memory for the game, 512 to 65536 |
| `jvm_args` | string | `""` | Extra Java arguments, split at spaces; quotes group words. Backslashes are kept, for Windows paths |
| `download_source` | string | `"mojang"` | `"mojang"` or `"bmclapi"` |
| `language` | string | `"en"` | The UI's language: `"en"` or `"zh-CN"`. Only the UI uses it; the backend's own messages stay in English |

### `settings.set`

Params: any of the settings above. Checks and saves them, then returns all
settings like `settings.get`. An unknown name or a bad value is an
`invalid_request` error, and nothing is saved.

### `instances.list`

Returns `{"instances": [...]}`, most recently played first. Each instance:

| Name | Type | Notes |
| --- | --- | --- |
| `id` | string | Its folder name under `instances/`, made from the name. Never changes |
| `name` | string | 1 to 40 characters, unique among instances |
| `version` | string | Minecraft version id |
| `folder` | string | `"shared"` (default): the shared game folder. `"own"`: `instances/<id>/game`. `"custom"`: `custom_folder` |
| `custom_folder` | string or null | Full path |
| `java_path` | string or null | A Java executable to use. Null: the Java the version asks for, the bundled one or Mojang's (see `version.install`) |
| `game_dir` | string | The game folder it plays in, worked out from the above |
| `installed` | boolean | Whether its version is installed |
| `has_own_folder` | boolean | Whether `instances/<id>/game` exists, so deleting the instance deletes worlds |
| `running` | boolean | Whether its game is running |
| `loader` | object or null | Its mod loader, once prepared for mods (`instances.prepare_mods`): `{"type": "fabric", "version": "0.20.1", "name": "Fabric 0.20.1"}`. `name` is for showing |
| `shader` | object or null | Its shader loader, once prepared for shaders (`instances.prepare_shaders`): `{"type": "iris", "version": "1.8.8+1.21.4-fabric", "name": "Iris 1.8.8+1.21.4-fabric", "files": [...]}` or `{"type": "optifine", "version": "HD_U_J2", "name": "OptiFine HD_U_J2"}`. `files` lists only the jars managed by MinePractice |
| `played_with_mods` | boolean | Set the first time it plays with a loader, and never cleared: its worlds may need mods from then on |
| `created_at`, `last_played_at` | string or null | ISO 8601, UTC |

### `instances.create`

Params: `version`; `name` (optional, defaults to the version). The version
must be in Mojang's list (or its saved copy) or already installed. Nothing is
downloaded until the instance is played. Returns the new instance.

### `instances.update`

Params: `id`, plus any of `name`, `version`, `folder`, `custom_folder`,
`java_path`, `loader`, `shader`. An empty string or `null` clears
`custom_folder` or `java_path`. Paths must be full paths, `java_path` must
exist, and `"custom"` needs a `custom_folder`. Changing the folder here moves
no files (to copy the worlds, use `instances.change_folder`). Returns the
instance.

`loader` and `shader` can only be `null`: that removes the mod loader or
shader loader. Removing a mod loader when `shader` is Iris also clears
`shader` and deletes the managed Iris/Sodium jars from `mods/`. Removing Iris
deletes only the jars recorded in `shader.files`, leaving user mods and shader
packs untouched. The instance keeps its folder; nothing is moved. Loaders are
added with `instances.prepare_mods` and `instances.prepare_shaders`. While the
instance has a loader or shader, `folder: "shared"` and a different `version`
are refused (`invalid_request`).

### `instances.delete`

Params: `id`. Deletes `instances/<id>/`, which includes the instance's own
game folder if it has one. The shared folder and custom folders are never
touched. Fails with `instance_running` while its game runs or it is busy.
Returns the deleted instance.

## Mod loaders and game folders

An instance is prepared for mods with `instances.prepare_mods`: the launcher
installs a mod loader (Fabric or Quilt) and, if the instance played in the
shared folder, gives it its own folder and copies the shared folder's worlds
there. Mods are then added from Modrinth (see [Mods and
modpacks](#mods-and-modpacks)), or by the player, in the `mods` folder
(`instances.open_folder`).

Moving an instance between the shared folder and its own copies its worlds
(only the worlds: options, screenshots and resource packs stay behind). A
copy is planned first, so the player can answer every question up front,
then run. The source is never changed. A world whose name is taken in the
destination needs an answer:

| Answer | What happens |
| --- | --- |
| `keep_both` | The copy gets a free name, `My World (2)`. Only the folder name changes; the game's list still shows the name inside the world |
| `replace` | The world already there is moved to `minepractice-backups/<name> <date> <time>` in that game folder (next to `saves`, so the game doesn't list it) and the copy takes its place. The launcher never deletes backups |
| `skip` | That world isn't copied |

Copies go to a staging folder in the destination first and are only moved
into place once everything was copied and has the right size. Cancelled,
failed (`copy_failed`) or out of space (`disk_full`), the destination is as
it was. While copying, `progress` events have:

```json
{"stage": "copying", "files_done": 120, "files_total": 2400, "bytes_done": 7340032,
 "bytes_total": 268435456, "current": "My World/region/r.0.0.mca"}
```

A copy is refused (`instance_running`) while a game plays in either folder,
and no game can start in them while it runs. The instance itself is busy
during `instances.prepare_mods` and `instances.change_folder`: `game.launch`,
`instances.update`, `instances.delete` and another of these fail with
`instance_running`.

### `loaders.list`

Params: `minecraft`, a Minecraft version. Progress: `{"stage":
"fetching_loaders"}`. Returns the mod loaders, in alphabetical order, and
their versions for it:

```json
{
  "minecraft": "1.21.4",
  "loaders": [
    {"type": "fabric", "name": "Fabric", "available": true, "reason": null, "reason_code": null, "latest": "0.20.1",
     "versions": [{"version": "0.20.1", "stable": true}, {"version": "0.20.0", "stable": true}]},
    {"type": "quilt", "name": "Quilt", "available": false,
     "reason": "Quilt has no build for 1.21.4 yet.", "reason_code": "no_build", "latest": null, "versions": []}
  ],
  "all": [
    {"type": "fabric", "name": "Fabric", "version": "0.20.1", "stable": true, "rank": 1},
    {"type": "fabric", "name": "Fabric", "version": "0.20.0", "stable": true, "rank": 2}
  ],
  "cached": false
}
```

- `versions` is newest first, as the loader's server lists them (neither
  server says when a version came out). `stable` is false for test versions
  (Quilt's `-beta` and `-pre`; Fabric's versions newer than its latest
  release). `latest` is the newest stable one.
- `available` is false when the loader has no build for that Minecraft
  version (`reason_code: "no_build"`), or its server can't be reached and
  nothing was saved (`"unreachable"`); `reason` says which, for the player,
  in English.
- `all` is the "more versions" list, ready to show: the available loaders
  take turns, one version each, newest first, until every list runs out.
  `rank` is a version's place in its own loader's list, 1 for the newest.
- The lists are saved in `versions/loaders-<type>.json`. If a server can't
  be reached, the saved list is used and `cached` is true. Fails with
  `http_error` only if no loader's server can be reached and nothing was
  saved.

With the `bmclapi` download source, Fabric's meta server and maven come from
the mirror first. Quilt's aren't mirrored.

### `instances.prepare_mods`

Params:

| Name | Type | Notes |
| --- | --- | --- |
| `id` | string | Instance id |
| `loader` | string | `"fabric"`, `"forge"`, `"neoforge"` or `"quilt"` |
| `loader_version` | string | Optional: the loader's `latest` for the instance's version |
| `resolutions` | object | Optional: world name to `"keep_both"`, `"replace"` or `"skip"`, for every world whose name is taken in the instance's own folder (see `instances.folder_plan`) |
| `operation` | string | Optional: a name for `operations.cancel` |

In this order, so that a failure at any step leaves the instance as it was:

1. Checks that the instance isn't running or busy, and that the loader has a
   build for its version (`no_loader_build` otherwise).
2. Installs the loader on top of the Minecraft version, with the progress of
   `version.install` (`loader` comes after `version`). The loader's version
   file is saved as `versions/<mc>-<type>-<loader>/` (for example
   `1.21.4-fabric-0.20.1`), so a prepared instance starts offline.
3. If the instance used the shared folder: copies the worlds into its own
   folder (`copying`). A custom folder is kept as it is.
4. Saves `loader`, and `folder: "own"` if it was shared.

On an instance that already has a loader, it changes the loader or its
version; no worlds are copied. Cancelling (`operations.cancel`) takes effect
after the download and during the copy. Returns:

```json
{"instance": {...}, "backups": [{"world": "My World", "path": ".../minepractice-backups/My World 2026-12-17 18-30-05"}],
 "renamed": {"Other World": "Other World (2)"}}
```

### `instances.folder_plan`

Params: `id`, `folder` (`"shared"`, `"own"` or `"custom"`), `custom_folder`
(for `"custom"`, optional: the instance's). Says what moving the instance to
that folder would copy, without changing anything:

```json
{"worlds": [{"name": "My World", "bytes": 52428800, "files": 640, "conflict": true, "played_with_mods": false}],
 "bytes": 52428800, "files": 640, "large": false, "mods_left_behind": 0}
```

A world is a folder in `saves` with a `level.dat`. `conflict`: a world of
that name is already in the destination. `played_with_mods`: the instance
played with a mod loader and the world is in its own (or custom) folder, so
it may not open without the mods; warn before copying it to the shared
folder. `large` is true above 64 MB or 1,000 files: show a progress window
with a cancel button. Below both, even a slow laptop drive copies it in about
two seconds. Moving to the folder the instance already uses copies nothing.
`mods_left_behind` (since 2.3): how many mods are in the folder the instance
leaves. They aren't copied, so say so first. Fails with `copy_failed` if the
worlds can't be read.

### `instances.change_folder`

Params: `id`, `folder` (`"shared"`, `"own"` or `"custom"`), `custom_folder`
(for `"custom"`, optional: defaults to the instance's current one),
`resolutions` and `operation` (as for `instances.prepare_mods`). Copies the
instance's worlds into that folder (leaving the source intact), then saves it.
With a mod loader or shader loader, `"shared"` is refused. Progress:
`copying`. Returns `{"instance", "backups", "renamed"}`, like
`instances.prepare_mods`.

### `shaders.list`

Params: `minecraft` (a Minecraft version); `loader` (optional: `"fabric"` or
`"quilt"`). Lists Iris (from Modrinth API v2) and OptiFine (from BMCLAPI) and
their versions for that Minecraft version:

```json
{"minecraft": "1.21.4",
 "shaders": [{"type": "iris", "name": "Iris", "available": true, "reason": null,
              "reason_code": null, "latest": "1.8.8+1.21.4-fabric",
              "versions": [{"version": "1.8.8+1.21.4-fabric", "stable": true}]}],
 "all": [{"type": "iris", "name": "Iris", "version": "1.8.8+1.21.4-fabric", "stable": true, "rank": 1}],
 "cached": false}
```

When `loader` is set, OptiFine reports `available: false` and
`reason_code: "incompatible_loader"`. Lists are cached in
`versions/shaders-<type>.json` so they still work offline.

### `instances.prepare_shaders`

Params:

| Name | Type | Notes |
| --- | --- | --- |
| `id` | string | Instance id |
| `shader` | string | `"iris"` or `"optifine"` |
| `shader_version` | string | Optional: the shader loader's `latest` for the instance's version. For Iris, see below |
| `resolutions` | object | Optional: as for `instances.prepare_mods` |
| `operation` | string | Optional: a name for `operations.cancel` |

For **Iris**: resolves Iris and companion Sodium jars from Modrinth (verifying
SHA-1), installs Fabric if the instance has no mod loader yet, downloads the
jars into a staging directory, copies worlds from the shared folder into `own`
if needed, moves the jars into `mods/`, creates `shaderpacks/`, and saves
`loader` and `shader`. If the instance already has Iris and Sodium as mods
(from a modpack, say) and `shader_version` isn't given, those are used as they
are: the pack's other mods are made for them. They aren't the launcher's then
(`files` in `shader` is empty), so removing the shader loader leaves them. With
only Sodium there, the Iris made for it is preferred. With a
`shader_version`, both are replaced.

For **OptiFine**: refused with `incompatible_loader` when a mod loader is
already installed. Downloads the OptiFine installer jar via BMCLAPI, extracts
bundled `launchwrapper-of` (or uses `net.minecraft:launchwrapper:1.12`), runs
`optifine.Patcher` when present to generate the patched library jar, creates
`shaderpacks/`, copies worlds if moving off `shared`, and saves `shader`.

Returns `{"instance", "backups", "renamed"}`, like `instances.prepare_mods`.

### `instances.open_folder`

Params: `id`, `folder`: `"game"` (the instance's game folder), `"mods"`,
`"shaderpacks"` or `"backups"` (`minepractice-backups`), inside it. Makes the
folder if needed and opens it in the file manager (`xdg-open`, `explorer.exe`).
The backend picks the path, so nothing else can be opened. Returns `{"path":
"..."}`. Fails with `unsupported` if no file manager can be started.

### `operations.cancel`

Params: `operation`, as given to `instances.prepare_mods`,
`instances.prepare_shaders`, `instances.change_folder`, `content.install` or
`modpack.import`. That operation stops and fails with `cancelled`,
leaving everything as it was. Returns `{"cancelled": true}`, or false if no
such operation is running.

## Mods and modpacks

From [Modrinth](https://modrinth.com); the design is in
[CONTENT.md](CONTENT.md). A `project` is Modrinth's id or short name (slug) of a
mod or modpack. Files always come from Modrinth's own servers: the
`download_source` setting has no mirror for them.

### `content.search`

Params: `type` (`"mod"` or `"modpack"`), `query` (optional; without one, the
most downloaded), `instance` (optional: only what fits its Minecraft version and
mod loader), `offset` and `limit` (optional: 0 and 20, at most 50).

```json
{"total": 55, "offset": 0,
 "results": [{"project": "AANobbMI", "slug": "sodium", "title": "Sodium", "summary": "...",
              "author": "jellysquid3", "downloads": 271427062, "installed": false}]}
```

### `content.versions`

Params: `project`, `instance` (optional, as above). Returns `versions`, newest
first: `id`, `number`, `type` (`"release"`, `"beta"` or `"alpha"`), `minecraft` and
`loaders` (lists), `date`, and `recommended`, true for the one that is installed
unless another is asked for.

### `content.list`

Params: `id`, an instance. The jars in its `mods` folder, also those the player
put there:

```json
{"mods": [{"project": "mOgUt4GM", "title": "Mod Menu", "number": "11.0.5", "filename": "modmenu-11.0.5.jar",
           "bytes": 975846, "from": "player", "enabled": true, "managed_by_shader": false, "needed_by": []}],
 "pack": null, "offline": false}
```

`from` is `"pack"`, `"player"` (chosen), `"dependency"`, or null for a jar added by
hand. `project` and `number` are null for a mod that isn't on Modrinth.
`needed_by` names mods that need this one. `pack` has the `name`, `number`,
`project` and `version` of the modpack the instance was made from. `offline`:
Modrinth couldn't be asked about jars it hasn't seen before.

### `content.plan`

Params: `id`, `project`, `version_id` (optional: the recommended one). What
installing the mod would do. Changes nothing.

```json
{"additions": [{"project": "mOgUt4GM", "title": "Mod Menu", "number": "11.0.5", "type": "release",
                "filename": "modmenu-11.0.5.jar", "bytes": 975846, "from": "player", "needed_by": null}],
 "replaced": [], "kept": [], "optional": [], "bytes": 975846}
```

`additions` has the mod and everything it requires that isn't there yet.
`replaced`: other versions of the same mod. `kept`: requirements that are there
already; `other_version_wanted` is true if exactly another version was asked for,
and `enabled` false if it is turned off. `optional`: mods it goes well with, which
aren't installed. No `additions` means the mod is there already, in that version.

### `content.install`

Params: as for `content.plan`, plus `operation` (optional). Plans again, then
downloads and checks every file before the `mods` folder changes. Progress:
`downloading`. Returns the plan, plus `mods` as in `content.list`.

### `content.set_enabled`, `content.remove`

Params: `id`, `mod` (a project id, file name or title) and, for `set_enabled`,
`enabled`. A mod that is off has `.disabled` after its file name. Returns `mod`
and `needed_by`, the titles of mods that need it; ask before, with
`content.list`.

### `modpack.inspect`

Params: `file` (the full path of a `.mrpack`), or `project` and `version_id`
(optional: the newest release), which downloads the pack. What importing it
would install:

```json
{"name": "Fabulously Optimized", "number": "6.5.0", "summary": null, "minecraft": "1.21.1",
 "loader": {"type": "fabric", "version": "0.19.3", "name": "Fabric 0.19.3"},
 "files": 50, "bytes": 61865984, "optional": [], "override_jars": 0,
 "project": "1KVo5zza", "version_id": "N276l2ON"}
```

`loader` is null for a vanilla pack. `optional`: `path` and `bytes` of files the
player may leave out. `override_jars`: mods that came inside the pack, which can't
be looked up on Modrinth; tell the player.

### `modpack.import`

Params: as for `modpack.inspect`, plus `name` (optional: the pack's, cut or
numbered if needed), `optional` (optional: the paths of optional files to
install, or `true` for all; none by default) and `operation` (optional).
Installs Minecraft, the loader and the pack's files into a new instance with a
folder of its own. The instance appears only when all of it is there. Progress:
the stages of `version.install`, then `downloading` and `overrides`. Returns
`instance` and `pack` (as `modpack.inspect`).

### `game.launch`

Params:

| Name | Type | Notes |
| --- | --- | --- |
| `instance` | string | Instance id (or name) |
| `account` | string or null | Optional: an account id, or `"offline"` (or null). Defaults to the selected account (`accounts.select`), which is offline unless one was chosen |
| `player_name` | string | Optional, defaults to the setting. Only used offline |
| `memory_mb` | integer | Optional, defaults to the setting |

With a skin-server account, it first sends `{"stage": "account"}` and checks
the sign-in, refreshing it if needed (`account_expired` if that fails). It
fetches the server's metadata again and gets authlib-injector: the first time
(and when a new version is out) it sends `{"stage": "authlib_injector"}` and
then `downloading` events, like `version.install`. Without a connection, the
saved sign-in, metadata and authlib-injector are used. The game then starts
with authlib-injector as a Java agent, the server's metadata prefetched, and
the account's player name, UUID and access token.

Then it installs the instance's version like `version.install` (same progress events;
no Java is downloaded if the instance has a `java_path`), with its mod loader
if it has one (the `loader` stage; the game then starts through the loader,
and `played_with_mods` is set), sends
`{"stage": "starting"}`, starts the game and sends `started`. Then it sends a
`log` event for every log entry until the game exits. The `jvm_args` setting
goes on the Java command line after `-Xmx`.

The game plays in the instance's game folder and writes its output to
`logs/<instance id>.log` in the data dir. It runs in its own process group, so
it keeps running if the launcher closes. One instance can't run twice at once
(`instance_running`), and a busy instance can't start.

Returns `{"exit_code": 0, "signal": null, "log_file": "..."}`. `exit_code` is
`null` if the game was killed by a signal.

### `features.list`

Returns the features of the UI's "More features" menu that may not work
everywhere, and whether they work here:

```json
{"features": [{"id": "server_status", "available": false, "reason": "mp-helper was not found"},
              {"id": "skin_avatars", "available": false, "reason": "mp-helper was not found"},
              {"id": "microsoft_accounts", "available": false, "reason": "MinePractice isn't registered ..."}]}
```

`microsoft_accounts` (since 2.4) says whether `accounts.login_microsoft` works;
don't offer it otherwise.

`server_status` needs mp-helper, the native helper the backend runs for
`servers.list` and `server.ping` (see [D-HELPERS.md](D-HELPERS.md));
`skin_avatars` needs it for `accounts.avatar`. Accounts themselves don't need
it, so they aren't listed. `reason` is null when the feature is available. A
UI should treat a feature that isn't listed as available.

### `servers.list`

Params: `instance` (id or name). Returns the servers in the multiplayer list
of the instance's game folder (the game's `servers.dat`), in the game's order:

```json
{"instance": "1.21.4", "file": "/home/you/.local/share/minepractice/game/servers.dat",
 "servers": [{"name": "My server", "address": "mc.example.com"}]}
```

`servers` is empty if the game hasn't saved a server there yet. Fails with
`helper_unavailable` or `bad_file`.

### `server.ping`

Params: `address` as a player types it (`mc.example.com`,
`192.168.1.5:25565`, `[::1]:25565`), and `timeout_ms` (optional, 100 to
60000, default 5000). Asks the server for its status, as the game's
Multiplayer screen does, following its SRV record as the game does. Returns:

```json
{"address": "mc.example.com", "host": "mc.example.com", "port": 25565,
 "version": "1.21.4", "protocol": 769, "players": {"online": 3, "max": 20},
 "motd": "A Minecraft Server", "latency_ms": 42}
```

`host` and `port` are what was connected to. `version` and `motd` are plain
text without formatting codes; `motd` can have two lines. Fails with
`server_unreachable`, `bad_response`, `invalid_request` (not an address) or
`helper_unavailable`. Servers older than Minecraft 1.7 can't be asked.

## Accounts

Microsoft accounts (`accounts.login_microsoft`), and skin-server accounts:
LittleSkin, or any server that speaks Yggdrasil as
[authlib-injector](https://github.com/yushijinhun/authlib-injector) describes
it. An account is one player on one server. Passwords are used to sign in and
never kept; `accounts.json` in the data dir keeps the tokens (readable only by
its owner on Linux). No method returns a token.

An account, as these methods return it:

| Name | Type | Notes |
| --- | --- | --- |
| `id` | string | Made from the server, `username` and `uuid` |
| `name` | string | The player's name in the game |
| `uuid` | string | The player's UUID, without dashes |
| `server` | string | The server's API address |
| `server_name` | string | The server's name, from its metadata |
| `method` | string | `"password"`, `"browser"` or `"microsoft"`: how the player signed in |
| `username` | string or null | What the player signed in with (email or name); null for the browser |
| `selected` | boolean | Whether Play uses it |
| `avatar` | string or null | The picture of its face made last time (`accounts.avatar`), if any |
| `added_at` | string | ISO 8601, UTC |

### `accounts.list`

Returns `{"selected": "<id>" or null, "accounts": [...]}`. `selected` null
means offline.

### `accounts.check_server`

Params: `server`: `"littleskin"`, or an address (`skins.example.com`, the
API's URL, or any page that points at it with authlib-injector's
`X-Authlib-Injector-API-Location` header). `https://` may be left out; only
HTTPS is used. Returns:

```json
{"server": "https://littleskin.cn/api/yggdrasil", "name": "LittleSkin",
 "register_url": "https://littleskin.cn/auth/register",
 "browser_login": false, "browser_reason": "the skin server hasn't allowed MinePractice ..."}
```

`browser_login` is true if the server gave a sign-in code when asked for one
(that code is thrown away), so it turns true by itself once a server allows
MinePractice. Otherwise `browser_reason` says why not.

Fails with `invalid_request` (not an HTTPS address), `http_error` or
`bad_response` (no Yggdrasil API there).

### `accounts.login`

Params: `server` (as above), `username`, `password`, `profile` (optional, a
player's id). Signs in with the password. Returns `{"account": {...}}`; the
new account is now selected. If the account has several players and
`profile` doesn't pick one, returns `{"profiles": [{"id": ..., "name": ...}]}`
instead: call again with one of them. Signing in again to an account that is
already there replaces its sign-in. Fails with `auth_failed`.

### `accounts.login_browser`

Params: `server`, and `login` (optional): a name for this sign-in, for
`accounts.cancel_login`. Signs in through the browser, where the server
supports [Yggdrasil Connect](https://github.com/yushijinhun/authlib-injector/issues/268)
(OAuth 2.0 device authorization) and allows MinePractice to use it
(`browser_login` in `accounts.check_server`; `unsupported` otherwise). Sends a
`device_code` event: show `user_code` and let the player open
`verification_uri_complete` (or `verification_uri`), for example with
`browser.open`. The request then waits until the player has signed in there
and returns `{"account": {...}}`, or fails with `auth_failed` (refused, or
the code expired after `expires_in` seconds) or `cancelled`. Where the server
makes Minecraft tokens from OAuth tokens (LittleSkin's
`Yggdrasil.MinecraftToken.Create`), the account then plays with one of those,
which is refreshed like a password sign-in's.

### `accounts.login_microsoft`

Params: `login` (optional), as for `accounts.login_browser`. Signs in with a
Microsoft account that owns Minecraft: Java Edition, the same way: a
`device_code` event, then it waits. Returns `{"account": {...}}`. Fails with
`unsupported` while MinePractice isn't registered with Microsoft (see
[MICROSOFT.md](MICROSOFT.md)), with `auth_failed` if the account can't play (the
message says why), and with `cancelled`.

### `accounts.cancel_login`

Params: `login`. Stops that `accounts.login_browser` or
`accounts.login_microsoft`, which fails with
`cancelled`. Returns `{"cancelled": true}`, or false if it wasn't waiting.

### `accounts.select`

Params: `id`: an account id, or `"offline"` or null to play offline. Returns
the accounts, like `accounts.list`.

### `accounts.remove`

Params: `id`. Signs the account out at its server (if it can be reached) and
forgets it, with its pictures. Returns the accounts, like `accounts.list`.

### `accounts.avatar`

Params: `id`, `cached` (optional, default false). Returns the picture of the
account's face: `{"id": ..., "path": "/.../skins/<id>-face.png"}`, a 96×96
PNG made from its skin by mp-helper. `path` is null if the player has the
default skin. The skin must come from one of the server's skin domains
(`bad_response` otherwise). Without a connection, the picture from last time
is returned. With `cached: true`, only that one is, without going online.
Fails with `helper_unavailable` without mp-helper; the UI then shows a
stand-in, and nothing else is affected.

### `browser.open`

Params: `url`, an `http` or `https` address. Opens it in the player's
browser (`xdg-open` on Linux, with the system's libraries rather than the
AppImage's). Returns `{}`. Fails with `unsupported` if no browser can be
started.

## The command line

Advanced options can set up `mp` for players who never open a terminal,
the same way `mp` offers to the first time it runs in one
([CLI.md](CLI.md#the-first-time)). Only the packages have an
`mp` to set up: the AppImage (a small `mp` script in `~/.local/bin` that
starts it) and the MSI (its `bin` folder). In a source checkout there is
nothing to set up.

### `cli.path_status`

Since 2.1. Returns whether typing `mp` in a new terminal works:

```json
{"available": true, "dir": "/home/steve/.local/bin", "shim": "/home/steve/.local/bin/mp",
 "ready": false, "blocked": false}
```

`available` is false, and the other fields are left out, when there's
nothing to set up. `dir` is the folder that must be on `PATH`; `shim` is the
AppImage's `mp` script, null for the MSI. `ready` is true once `mp` would
work in a new terminal: the script (if any) starts this AppImage, and `dir`
is on `PATH` or in the shell's startup file (on Windows, in the user's
`Path`). `blocked` is true when `~/.local/bin/mp` belongs to another program;
MinePractice never replaces it.

### `cli.path_setup`

Since 2.1. Sets `mp` up, as "Add it for me" does in the terminal: writes
the AppImage's script and puts `dir` on `PATH` in the shell's startup file
(`.bashrc`, `.zshrc`, fish's `config.fish`), or in the user's `Path` in the
Windows registry. Returns the status, plus `added_to`, the file changed
(`HKCU\Environment` on Windows), when something was added, or `manual`, a
line for the player to add to their shell's startup file when MinePractice
doesn't know their shell. Afterwards the terminal doesn't offer it again.
Fails with `unsupported` when `available` is false, and with
`internal_error` when `blocked` or when a file can't be written.
