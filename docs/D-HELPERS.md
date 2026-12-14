# Proposal: D helpers

Status: exploration. Nothing here is wired into the build, CI, or packaging
yet. This document sketches three places the D language could fit into
MinePractice, with skeleton code in `helpers/d/` to start from. Prepared by
圆头耄耋 (Muse) at Bill's request, 2026-12-14.

## Why D, why here

MinePractice is already split along process boundaries: a C# UI
(Perspex, net48/Mono) talking JSON-lines (protocol v2, see
[PROTOCOL.md](PROTOCOL.md)) to a Ruby backend (`mp serve`). That seam is
exactly where a native language can be added without disturbing what works:

- D compiles to a single native binary with a real standard library
  (JSON, zip, sockets, parallelism, digests), so a helper needs no runtime
  installed on the player's machine.
- Binary-format and protocol parsing (VarInts, NBT, region files) is where
  D's slices, ranges, and `std.bitmanip` are pleasant.
- LDC can target much older Windows and glibc versions than the currently
  bundled Ruby (RubyInstaller 3.4 is an MSYS2/UCRT build; upstream no longer
  targets Windows 7). A native helper — or eventually a native backend —
  lowers the platform floor instead of raising it.
- `betterC` gives a no-GC, C-like subset for tiny stubs.

Non-goals: the UI stays Perspex/.NET. D's GUI story would mean abandoning
Perspex, and P/Invoke-ing a D shared library into Mono adds per-platform
native packaging for little gain. D enters as subprocesses, not as a library
inside the UI.

## Track 1: native helper for new features

A separate D binary, `mp-helper`, speaking the same JSON-lines protocol as
the backend (one JSON object per line on stdin/stdout, diagnostics on
stderr, `ready` event first). The UI — or the Ruby backend — starts it the
same way it starts `mp serve`. Candidate methods, in the order they are
worth trying:

### `server.ping` — Minecraft Server List Ping

Show server status (MOTD, version, player count, favicon) for instances or
a future server list. Pure protocol work: handshake + status request,
VarInt framing, JSON response. Self-contained, touches nothing existing,
and a good first D project in this codebase.

```json
{"id": 1, "method": "server.ping", "params": {"host": "mc.example.com", "port": 25565}}
{"id": 1, "result": {"version": "1.21.4", "protocol": 769,
  "players": {"online": 3, "max": 20}, "motd": "A Minecraft Server",
  "latency_ms": 42}}
```

Skeleton: `helpers/d/source/minepractice/serverping.d` (+ `varint.d`).

### `world.info` — NBT and world inspection

Read `level.dat` (gzip-compressed NBT) for world name, game mode, seed,
last played; later region/player files and world backup with compression.
Binary parsing is the point; Ruby could do this too, but slowly and with
more code.

```json
{"id": 2, "method": "world.info", "params": {"path": ".../saves/My World"}}
{"id": 2, "result": {"name": "My World", "game_mode": "survival",
  "seed": 123456789, "last_played": "2026-12-14T20:00:00Z"}}
```

Skeleton: `helpers/d/source/minepractice/nbt.d`.

### `verify.files` — parallel checksum verification

SHA1-check assets/libraries before launch, in parallel across cores
(`std.parallelism`), with `progress` events in the existing protocol shape.
Replaces serial Ruby hashing on the launch path.

Skeleton: `helpers/d/source/minepractice/verify.d`.

## Track 2: D reimplementation of the backend (long-term)

The Ruby backend is stdlib-only logic. Mapping it to D is mostly mechanical:

| Ruby backend today | D equivalent |
|---|---|
| `net/http` downloads | `std.net.curl` (needs libcurl bundled) or hand-rolled HTTPS |
| `json` | `std.json` |
| `zip` (natives jars) | `std.zip` |
| `digest/sha1` | `std.digest.sha` |
| `open3` / process groups | `std.process` |
| version-JSON rules/libraries | plain structs + ranges |
| minitest suite | `unittest` blocks + `dub test` |

Payoffs: no bundled Ruby (AppImage and MSI shrink; the RubyInstaller
Windows floor disappears), instant startup, one native binary per platform.
The protocol boundary makes this incremental: the D binary can answer some
`mp` methods while Ruby answers the rest, with outputs compared in tests,
until Ruby can be dropped.

Costs and risks: `std.net.curl` means shipping libcurl (or writing TLS,
which nobody wants); OAuth flows (LittleSkin in 0.3, Microsoft later) have
thin D ecosystem support and would be hand-rolled HTTP+JSON; the offline
minitest suite would need porting to keep its coverage.

This track is a direction, not a commitment. Track 1 is how we find out
whether D feels good in this codebase before betting the backend on it.

## Track 3: betterC bootstrapper stub

A tiny no-GC native launcher: check the environment, locate the bundled
runtime/Java, spawn the real app, forward the exit code. Replaces shell
logic in AppRun and could become the Windows entry point the MSI installs.
Small, self-contained, and the one place `betterC` (no GC, no druntime
initialisation surprises) is clearly right.

Skeleton: `helpers/d/bootstrapper/main.d`, built with `-betterC`.

## Layout

```
helpers/d/
  dub.json                  helper package (executable: mp-helper)
  source/
    app.d                   JSON-lines serve loop + method dispatch (skeleton)
    minepractice/
      varint.d              Minecraft VarInt encode/decode, with unittests
      serverping.d          Server List Ping (skeleton)
      nbt.d                 NBT reader (skeleton)
      verify.d              parallel SHA1 verification (skeleton)
  bootstrapper/
    main.d                  betterC stub (skeleton, built separately)
```

Everything under `helpers/d/` is skeleton code with TODOs: it shows the
intended shape and compiles in principle, but no method is finished and
nothing calls it yet.

## Build sketch (when a track graduates)

- Compiler: LDC (better optimisation and cross-compilation than DMD).
- Protocol: new methods are additive; protocol version stays 2 until a
  breaking change forces a bump.
- CI, packaging, and platform-floor rules: see "Platform compatibility
  and packaging impact" above.

## Optional enhancement, not a hard dependency

The helper is designed as an optional enhancement: MinePractice must keep
working exactly as today when `mp-helper` is missing, fails to start, or
dies mid-request. Adding D can only add features, never take the launcher
away from a system that runs it now.

- **Feature detection, not assumption.** Whoever starts the helper (UI or
  backend) treats a failed spawn, a missing `ready` event, or a timeout as
  "helper unavailable" and disables the dependent UI (no server status, no
  world info) instead of erroring.
- **Graceful fallback per method.** `verify.files` falls back to the Ruby
  implementation; `server.ping` and `world.info` simply hide. No method is
  on the critical path of launching the game until it has proven itself —
  and even then the fallback stays.
- **Version skew is normal.** The helper reports its protocol and method
  set in `ready`/`hello`; callers check before using a method, so an old
  helper next to a new UI (or vice versa) degrades instead of breaking.
- **Crash isolation.** A helper crash loses at most the in-flight request.
  The caller may restart it once; repeated failure means "unavailable" for
  the session, not a retry loop.

## Platform compatibility and packaging impact

Adding D does not narrow the supported systems, as long as the build
baseline is controlled. The helper is a native binary with druntime/Phobos
statically linked; players install no D runtime. The risk is never D
itself — it is *where the binary was compiled*, the same lesson as the
AppImage glibc floor.

### AppImage (Linux)

- Build the helper inside the existing Ubuntu 22.04 packaging container and
  the glibc floor stays 2.35, unchanged. Track 1 needs no new system
  libraries (sockets, NBT, SHA1 only; no libcurl).
- The trap: compiling the helper on a newer CI runner (ubuntu-latest is
  24.04, glibc 2.39) and dropping it into the AppImage would silently raise
  the floor. Rule: every binary that ships in the AppImage is built in the
  22.04 container, same as Mono and Ruby today.
- linuxdeploy scans the helper's dependencies like everything else in the
  AppDir. Size cost is roughly 1–3 MB.

### Windows and the MSI

- An LDC Windows binary depends on UCRT and system DLLs. druntime uses
  Vista-era APIs (SRW locks, condition variables), so the floor is around
  Vista / Windows 7 SP1; XP is out.
- That does not raise today's floor: .NET Framework 4.8 already requires
  Windows 7 SP1+, and the bundled Ruby (MSYS2/UCRT build) effectively
  targets Windows 10+. If Track 2 ever replaces the Ruby backend, the
  floor moves *down*, not up.
- LDC's default subsystem version may be newer than needed; preserving
  Windows 7 means setting it explicitly (e.g. `-L/SUBSYSTEM:WINDOWS,6.01`),
  checking the import table, and testing on a real Windows 7 VM. That is a
  verification task, not a principled blocker.
- MSI changes are small: one more component in `MinePractice.wxs` placing
  `mp-helper.exe` in the install directory, like the bundled Ruby today.
  No VC++ redistributable (UCRT is an OS component on Windows 10+, and
  KB2999226 covers older systems). `UpgradeCode` and the per-user install
  logic are untouched.
- The betterC bootstrapper links only libc/kernel32, so its floor can be
  lower still.

### Release flow

- CI and `release.yml` gain LDC: pinned version, checksum-verified
  download, cached in `.cache/packaging` — the same treatment Ruby's
  source and linuxdeploy already get. `dub test` joins CI.
- The Linux helper builds in the packaging container. The Windows helper
  can be cross-compiled in the same container with LDC's bundled MinGW
  libraries, keeping the current shape of one package job producing both
  packages; building on `windows-latest` is the fallback.
- Release cadence is unchanged: tag-triggered, helper is just one more
  packaged artifact. (Workflow file changes are committed by Bill, as
  usual; Muse prepares the patch.)

## Suggested order

1. `server.ping` end to end (helper binary + one UI surface showing status).
2. `verify.files` on the launch path, measured against the Ruby version.
3. `world.info` when instances grow world management.
4. Bootstrapper when packaging next needs surgery.
5. Backend reimplementation only if 1–3 feel good and the Ruby floor starts
   to hurt (old-Windows support, package size, startup time).

## Open questions

- Does the UI start `mp-helper` directly, or does the Ruby backend proxy to
  it? Direct is simpler; proxying keeps one child process and one protocol
  peer for the UI.
- libcurl: bundle it, link the system's (Linux) / Schannel via WinHTTP
  (Windows), or avoid HTTP in the helper entirely (Track 1 needs none)?
- How old a Windows do we actually want to support, and does LDC's runtime
  get us there in practice? Needs a test on real Windows 7.
