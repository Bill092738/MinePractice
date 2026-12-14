# D helpers (exploration)

Skeleton code for the proposal in [docs/D-HELPERS.md](../../docs/D-HELPERS.md).
Nothing here is built by CI or shipped in packages yet.

- `dub.json` + `source/` — `mp-helper`, a native binary speaking the
  JSON-lines protocol (docs/PROTOCOL.md): `server.ping`, `world.info`,
  `verify.files`. All methods are skeletons with TODOs.
- `bootstrapper/main.d` — betterC launcher stub, built separately:
  `ldc2 -betterC -O2 -of=minepractice-stub bootstrapper/main.d`

Try it (needs LDC or DMD + dub):

```sh
dub test    # VarInt unittests
dub run     # then type JSON-lines requests, e.g.
            # {"id":1,"method":"hello"}
```
