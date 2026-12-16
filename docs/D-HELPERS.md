# mp-helper: the native helper in D

MinePractice has one part written in [D](https://dlang.org): `mp-helper`, a
small native program in `helpers/d/`. It does work that suits a compiled
language with a good standard library: binary file formats and raw network
protocols. Today that is **server status**: reading the game's multiplayer
server list (`servers.dat`, NBT) and asking servers for their status (Server
List Ping), with SRV records; and the **faces of skins** shown next to
skin-server accounts (PNG in, PNG out).

D stays in this role. The UI stays C#/Perspex and the backend stays Ruby;
there are no plans to rewrite either in D or to add a native launcher stub.

## How it fits in

```text
UI (C#) ──JSON lines──▶ backend (Ruby, `mp serve`) ──one request──▶ mp-helper (D)
```

- **The backend runs it, not the UI.** The UI keeps one peer and one
  protocol, and the `mp` command line gets the same features (`mp servers`,
  `mp ping`). The UI never knows the helper exists.
- **One process per request.** `backend/lib/minepractice/helper.rb` starts
  the helper, writes one request, closes its stdin and reads the answer; the
  helper exits when its stdin closes. A crash or a hang loses that one
  request (a hang is killed after the request's timeout plus 5 seconds), and
  there is no long-lived process to restart. Starting it takes a few
  milliseconds.
- **Optional.** If the helper is missing, can't start or has another
  version than the backend, the backend reports `helper_unavailable`. The
  "More features" menu asks `features.list` first and shows Server status
  greyed out, with the reason. Accounts work without it: each account then
  shows a lettered tile instead of its face. Nothing else in the launcher
  uses the helper, so playing is never affected.
- **Same version as everything else.** `helpers/d/source/minepractice/version_.d`
  holds the version; `packaging/version.sh` checks it against the backend's
  and the UI's, and the backend only uses a helper whose `ready` event
  reports its own version.

The helper's protocol (methods, errors) is in
[helpers/d/README.md](../helpers/d/README.md). What the UI sees is in
[PROTOCOL.md](PROTOCOL.md): `features.list`, `servers.list`, `server.ping`,
`accounts.avatar`.

## Why D for this

- A single native binary with druntime and Phobos linked in statically:
  players install no D runtime.
- Phobos has what this needs (sockets, JSON, zlib, `std.bitmanip` for
  big-endian data), so the helper has no third-party dependencies (no dub
  packages).
- Binary parsing with slices and explicit bounds is pleasant and fast.
  Ruby could parse NBT too, but slower and with more code.

## Design notes

- **Untrusted input.** Server answers come from the network and
  `servers.dat` from a folder other programs write to. The NBT reader checks
  every length against the data left and limits nesting; packets are limited
  to 2 MiB; text is made valid UTF-8 before it goes into JSON. Release builds
  keep bounds checks on (`requireBoundsCheck` in `dub.json`).
- **Addresses like the game.** `host`, `host:port`, `[IPv6]:port`. On the
  default port the game first looks up `_minecraft._tcp.<host>` (an SRV
  record) and connects where it points; so does the helper. Phobos has no
  SRV lookup, so it asks the system resolver: `res_query` on Linux,
  `DnsQuery_W` on Windows. The DNS answer parser has its own tests.
- **UTF-8 on the pipes, whatever the locale.** Ruby reads a child's pipes in
  the locale's encoding (US-ASCII under `LANG=C`, which the AppImage can run
  with, or a Windows code page), so `helper.rb` reads and writes them in
  binary and decodes UTF-8 itself. Without that, a Chinese server name broke
  the whole list.
- **One deadline.** A ping has one timeout (5 s by default) for connecting
  (to each of the host's addresses in turn) and reading the answer.
- **Servers older than Minecraft 1.7** answer a different, older ping and
  show as unreachable.
- **Skins are untrusted too.** They come from skin servers on the internet.
  The PNG reader (`png.d`, written for the helper: Phobos has none) handles
  every kind of PNG, checks every chunk length and CRC, limits images to
  2048 pixels a side, and stops inflating once it has the bytes the image
  needs, so a "zip bomb" can't use up memory. The helper writes no files:
  it returns the face as base64, and the backend saves it.

## Building, packaging and platforms

The compiler is [LDC](https://github.com/ldc-developers/ldc), pinned in
`packaging/ldc.sh` with the checksums of its release archives.

- **Linux (AppImage):** built in the Ubuntu 22.04 packaging container,
  like Mono and Ruby, so the AppImage's glibc floor stays 2.35. It links only
  glibc. It goes to `usr/lib/minepractice/backend/helper/mp-helper`.
- **Windows (MSI, experimental):** cross-compiled in the MSI container with
  LDC's Windows libraries (`--arch=x86_64-windows-msvc`) and installed as
  `backend\helper\mp-helper.exe`. D's exception handling on Windows uses
  the Visual C++ runtime, so the helper imports `vcruntime140.dll` as well
  as `ucrtbase.dll`. `ucrtbase.dll` is part of Windows 10 and 11.
  `vcruntime140.dll` isn't, so the MSI puts Microsoft's copy next to the
  helper (app-local, which Windows looks at first). `make-msi.sh` takes it
  from the pinned Visual C++ Redistributable installer and checks both
  checksums. If it is missing anyway, the backend recognises
  `STATUS_DLL_NOT_FOUND` and Server status says to install the
  Redistributable. The release workflow runs the installed helper on a
  Windows runner. Older Windows versions aren't tested.
- **License:** druntime and Phobos are under the Boost Software License;
  `LDC.txt` (LDC's license file) ships in both packages' `licenses` folder.

See [BUILDING.md](BUILDING.md) for installing LDC and dub for development.

## Adding a method

1. Write it in a module under `helpers/d/source/minepractice/` with
   `unittest` blocks, and add it to `dispatch` in `protocol.d`.
2. Document it in `helpers/d/README.md`.
3. Call it from a method in `backend/lib/minepractice/api.rb` through
   `Helper#call`, document that in [PROTOCOL.md](PROTOCOL.md), and test it
   with the fake helper in `backend/test/helper_test.rb` (and against the
   real one in `RealHelperTest`).
4. If a UI feature needs it, report its availability in `features.list`
   and add the feature to the More features menu (`MoreFeaturesDialog.cs`).
