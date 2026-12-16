# Backend protocol

The UI starts the backend as a child process (`mp serve`) and talks to it over
stdin/stdout. Every message is one line of UTF-8 JSON. The backend writes
diagnostics to stderr, never to stdout. It exits when its stdin is closed.

Protocol version: **2**. It is reported in the `ready` event and changes only
when a change would break the other side. Version 2 (launcher 0.2) added
instances and settings; `game.launch` now takes an instance instead of a
version. Launcher 0.2.3 added `features.list`, `servers.list` and
`server.ping`, and the error codes they use; a UI that doesn't know them
isn't affected. Launcher 0.4 added skin-server accounts (the `accounts.*`
methods, `browser.open`, the `device_code` event, the `account` parameter of
`game.launch` and three error codes), all of them compatible additions.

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
| `device_code` | request | `accounts.login_browser`: the code to show. `login`, `user_code`, `verification_uri`, `verification_uri_complete` (or null), `expires_in` (seconds). |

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
| `helper_unavailable` | mp-helper, which this needs, is missing, couldn't start or has another version. The message says which. |
| `server_unreachable` | A Minecraft server couldn't be found or connected to, or didn't answer in time. |
| `bad_file` | A file of the game (such as `servers.dat`) couldn't be read or is damaged, or a skin isn't a valid skin. |
| `auth_failed` | A skin server refused to sign in: a wrong password, a player who said no in the browser, or a code that expired. The message is the server's, when it gives one. |
| `account_expired` | A saved sign-in no longer works; the player has to sign in again. |
| `cancelled` | A sign-in waiting for the browser was cancelled (`accounts.cancel_login`). |
| `internal_error` | A bug in the backend (or in mp-helper). Details are on its stderr. |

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
no Java is downloaded if the instance has a `java_path`), sends
`{"stage": "starting"}`, starts the game and sends `started`. Then it sends a
`log` event for every log entry until the game exits. The `jvm_args` setting
goes on the Java command line after `-Xmx`.

The game plays in the instance's game folder and writes its output to
`logs/<instance id>.log` in the data dir. It runs in its own process group, so
it keeps running if the launcher closes. One instance can't run twice at once
(`instance_running`).

Returns `{"exit_code": 0, "signal": null, "log_file": "..."}`. `exit_code` is
`null` if the game was killed by a signal.

### `features.list`

Returns the features of the UI's "More features" menu that may not work
everywhere, and whether they work here:

```json
{"features": [{"id": "server_status", "available": false, "reason": "mp-helper was not found"},
              {"id": "skin_avatars", "available": false, "reason": "mp-helper was not found"}]}
```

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

Skin-server accounts: LittleSkin, or any server that speaks Yggdrasil as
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
| `method` | string | `"password"` or `"browser"`: how the player signed in |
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

### `accounts.cancel_login`

Params: `login`. Stops that `accounts.login_browser`, which fails with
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
