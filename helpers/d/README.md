# mp-helper

A small native program, written in D, that the backend runs for server
status (reading the game's multiplayer list, `servers.dat`, and pinging
servers) and for the faces of skins shown next to accounts. Why and how it fits in: [docs/D-HELPERS.md](../../docs/D-HELPERS.md).

## Building and testing

Needs [LDC](https://github.com/ldc-developers/ldc) and dub (see
[docs/BUILDING.md](../../docs/BUILDING.md)):

```sh
dub test              # unit tests (one pings a host that doesn't exist, which needs DNS)
dub build             # bin/mp-helper, where the backend finds it in the source tree
dub build -b release  # what the packages ship
```

With the helper built, `cd backend && bundle exec rake test` also runs
`RealHelperTest` against it. Talk to it by hand:

```sh
echo '{"id":1,"method":"server.ping","params":{"address":"mc.example.com"}}' | bin/mp-helper
```

## Layout

```
source/app.d                       reads requests from stdin, writes answers to stdout
source/minepractice/
  protocol.d                       request handling, errors, method dispatch
  serverping.d                     Server List Ping (handshake, status, ping/pong)
  address.d                        server addresses as players type them
  srv.d                            SRV lookups (res_query / DnsQuery_W) and a DNS answer parser
  serverlist.d                     servers.dat
  nbt.d                            NBT reader
  skin.d                           the face of a skin, with its hat layer
  png.d                            PNG reader (every kind of PNG) and writer (RGBA)
  text.d                           modified UTF-8, chat components, § codes
  varint.d                         Minecraft VarInts
  errors.d                         error codes
  version_.d                       the version (checked by packaging/version.sh)
```

## Protocol

JSON lines on stdin and stdout, shaped like the backend's own protocol
([docs/PROTOCOL.md](../../docs/PROTOCOL.md)). Diagnostics go to stderr. The
helper exits when stdin closes. Requests are answered one at a time, in order;
the backend sends one per process.

The first line is always:

```json
{"event": "ready", "data": {"name": "mp-helper", "version": "0.2.3"}}
```

The backend uses the helper only if `version` is its own.

### `hello`

Returns `{"name": "mp-helper", "version": "0.2.3"}`.

### `servers.read`

Params: `path` of a `servers.dat`. Returns the servers the game shows in its
Multiplayer screen, in its order (entries marked `hidden` are left out):

```json
{"servers": [{"name": "My server", "address": "mc.example.com"}]}
```

A file that doesn't exist gives an empty list.

### `server.ping`

Params: `address` (`host`, `host:port`, `[IPv6]:port` or an IPv6 address),
`timeout_ms` (optional, 100 to 60000, default 5000) for the whole ping. On
the default port, a `_minecraft._tcp` SRV record is used if there is one.

```json
{"host": "mc.example.com", "port": 25565, "version": "1.21.4", "protocol": 769,
 "players": {"online": 3, "max": 20}, "motd": "A Minecraft Server", "latency_ms": 42}
```

`host` and `port` are what was connected to, after the SRV lookup. `version`
and `motd` are plain text: chat components are flattened and § formatting
codes removed; `motd` can have two lines. `protocol` is whatever the server
says, which is often just the number it was asked with.

### `skin.head`

Params: `path` of a skin (a PNG file), `size` (optional, 8 to 512, default
64). Returns the skin's face with its hat layer on top, as a `size`×`size`
PNG, base64-encoded:

```json
{"png": "iVBORw0KGgo...", "width": 64, "height": 64}
```

Skins are 64×64, or 64×32 for skins from before Minecraft 1.8, or a multiple
of either for HD skins (up to 1024 wide). Each skin pixel becomes a sharp
square: there is no smoothing. As in the game, the face is always opaque, and
the hat layer of a 64×32 skin is only drawn if part of it is see-through.
Fails with `bad_file` if the file isn't a valid PNG or isn't shaped like a
skin. The helper doesn't write any file: the backend saves the picture.

### Errors

`{"id": ..., "error": {"code": ..., "message": ...}}`, with these codes:

| Code | Meaning |
| --- | --- |
| `parse_error` | The request wasn't valid JSON |
| `invalid_request` | Not an object, no `id` or `method`, or bad `params` (such as an address that isn't one) |
| `unknown_method` | No such method |
| `server_unreachable` | The server's name couldn't be found, it couldn't be connected to, or it closed the connection or timed out before answering |
| `bad_response` | The server answered with something that isn't a status |
| `bad_file` | A file couldn't be read, or isn't valid NBT or a valid skin |
| `internal_error` | A bug in the helper; details on stderr |
