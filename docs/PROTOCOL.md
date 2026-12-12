# Backend protocol

The UI starts the backend as a child process (`mp serve`) and talks to it over
stdin/stdout. Every message is one line of UTF-8 JSON. The backend writes
diagnostics to stderr, never to stdout. It exits when its stdin is closed.

Protocol version: **1**. It is reported in the `ready` event and changes only
when a change would break the other side.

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
{"event": "ready", "data": {"version": "0.1.0", "protocol": 1}}
{"id": 1, "event": "progress", "data": {"stage": "fetching_manifest"}}
```

Requests run concurrently, so results can arrive in any order. Match them by `id`.

## Events

| Event | `id` | `data` |
|---|---|---|
| `ready` | none | `version`, `protocol`. Always the first message. |
| `progress` | request | Varies by method. Always has `stage`. |

## Error codes

| Code | Meaning |
|---|---|
| `parse_error` | The request line wasn't valid JSON. |
| `invalid_request` | Not an object, no `id`, no `method`, or bad `params`. |
| `unknown_method` | No such method. |
| `http_error` | A server couldn't be reached, timed out or answered with an error status. |
| `bad_response` | A server answered with data the backend didn't understand. |
| `internal_error` | A bug in the backend. Details are on its stderr. |

The UI adds one code of its own, `backend_not_running`: the backend couldn't
be started or has exited.

## Methods

### `hello`

Returns `{"name": "minepractice", "version": "0.1.0", "protocol": 1}`.

### `paths`

Returns `{"data_dir": "..."}`: where the launcher keeps its data. See
`backend/lib/minepractice/paths.rb`.

### `versions.list`

Params: `type` (optional): `"release"`, `"snapshot"`, `"old_beta"` or
`"old_alpha"`. If it's left out or `null`, every version is returned.

Progress: `{"stage": "fetching_manifest"}`.

Returns the versions newest first:

```json
{
  "latest": {"release": "26.4", "snapshot": "26.4.1-rc-1"},
  "versions": [
    {"id": "26.4", "type": "release", "url": "https://piston-meta.mojang.com/...",
     "sha1": "...", "release_time": "2026-12-08T10:00:00Z"}
  ]
}
```
