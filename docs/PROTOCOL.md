# Backend protocol

The UI starts the backend as a child process (`mp serve`) and talks to it over
stdin/stdout. Every message is one line of UTF-8 JSON. The backend writes
diagnostics to stderr, never to stdout. It exits when its stdin is closed.

Protocol version: **2**. It is reported in the `ready` event and changes only
when a change would break the other side. Version 2 (launcher 0.2) added
instances and settings; `game.launch` now takes an instance instead of a
version.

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
{"event": "ready", "data": {"version": "0.2.0", "protocol": 2}}
{"id": 1, "event": "progress", "data": {"stage": "fetching_manifest"}}
```

Requests run concurrently, so results can arrive in any order. Match them by `id`.
A request can be long-lived: `game.launch` answers only when the game exits,
and sends events the whole time it runs.

## Events

| Event | `id` | `data` |
|---|---|---|
| `ready` | none | `version`, `protocol`. Always the first message. |
| `progress` | request | Varies by method. Always has `stage`. |
| `started` | request | `game.launch`: the game is running. `pid`, `log_file`. |
| `log` | request | `game.launch`: one log entry. `message`, and for the game's own log lines also `level`, `logger`, `thread` and `time` (ISO 8601, UTC). |

## Error codes

| Code | Meaning |
|---|---|
| `parse_error` | The request line wasn't valid JSON. |
| `invalid_request` | Not an object, no `id`, no `method`, or bad `params`. |
| `unknown_method` | No such method. |
| `http_error` | A server couldn't be reached, timed out or answered with an error status. |
| `bad_response` | A server answered with data the backend didn't understand. |
| `download_failed` | Files couldn't be downloaded or failed their checksum, even after retries. |
| `bad_archive` | A downloaded archive (a natives jar) couldn't be unpacked. |
| `unsupported` | Not possible on this platform, e.g. Mojang has no Java runtime for it. |
| `instance_running` | The instance's game is running, so it can't be deleted or started again. |
| `internal_error` | A bug in the backend. Details are on its stderr. |

The UI adds one code of its own, `backend_not_running`: the backend couldn't
be started or has exited.

## Methods

### `hello`

Returns `{"name": "minepractice", "version": "0.2.0", "protocol": 2}`.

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
| `java` | Checking the Java runtime |
| `assets` | Fetching the asset index |
| `downloading` | Downloading; also `files_done`, `files_total`, `bytes_done`, `bytes_total`. Sent a few times a second. |
| `natives` | Unpacking native libraries |
| `done` | Finished; the version now counts as installed |

Returns `{"id": "1.21.4", "java": "/path/to/runtimes/java-runtime-delta/bin/java"}`.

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
| `java_path` | string or null | A Java executable to use. Null: the one Mojang picks for the version, downloaded by the launcher |
| `game_dir` | string | The game folder it plays in, worked out from the above |
| `installed` | boolean | Whether its version is installed |
| `has_own_folder` | boolean | Whether `instances/<id>/game` exists, so deleting the instance deletes worlds |
| `running` | boolean | Whether its game is running |
| `created_at`, `last_played_at` | string or null | ISO 8601, UTC |

### `instances.create`

Params: `version`; `name` (optional, defaults to the version). The version
must be in Mojang's list (or its saved copy) or already installed. Nothing is
downloaded until the instance is played. Returns the new instance.

### `instances.update`

Params: `id`, plus any of `name`, `version`, `folder`, `custom_folder`,
`java_path`. An empty string or `null` clears `custom_folder` or `java_path`.
Paths must be full paths, `java_path` must exist, and `"custom"` needs a
`custom_folder`. Changing the folder moves no files. Returns the instance.

### `instances.delete`

Params: `id`. Deletes `instances/<id>/`, which includes the instance's own
game folder if it has one. The shared folder and custom folders are never
touched. Fails with `instance_running` while its game runs. Returns the
deleted instance.

### `game.launch`

Params:

| Name | Type | Notes |
| --- | --- | --- |
| `instance` | string | Instance id (or name) |
| `player_name` | string | Optional, defaults to the setting |
| `memory_mb` | integer | Optional, defaults to the setting |

Installs the instance's version like `version.install` (same progress events;
no Java is downloaded if the instance has a `java_path`), then sends
`{"stage": "starting"}`, starts the game and sends `started`. Then it sends a
`log` event for every log entry until the game exits. The `jvm_args` setting
goes on the Java command line after `-Xmx`.

The game plays in the instance's game folder and writes its output to
`logs/<instance id>.log` in the data dir. It runs in its own process group, so
it keeps running if the launcher closes. One instance can't run twice at once
(`instance_running`).

Returns `{"exit_code": 0, "signal": null, "log_file": "..."}`. `exit_code` is
`null` if the game was killed by a signal.
