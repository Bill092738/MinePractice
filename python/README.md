# minepractice, for Python

Drive the [MinePractice](https://bill092738.github.io/MinePractice/)
Minecraft launcher from Python: in the REPL, a notebook or a program.

```python
from minepractice import MinePractice

with MinePractice() as mp:                 # starts the launcher's `mp serve`
    mp.instances.create("1.21.4")
    mp.instances.prepare_mods("1.21.4", loader="fabric")
    mp.launch("1.21.4", on_progress=print, on_log=lambda entry: print(entry["message"]))
```

The package is a client, like the launcher's own window: it starts the
launcher's backend as a child process and speaks its JSON-lines protocol
([docs/PROTOCOL.md](../docs/PROTOCOL.md)), so progress, the game's log and
cancelling all come through as they happen. It has no dependencies beyond
Python's standard library (3.9 or newer).

## The launcher comes first

The package doesn't bring the launcher; it drives the one on this computer.
It looks for MinePractice's `mp` command in this order:

1. `MinePractice(mp=...)`: a path, an AppImage, or a whole command as a list
   (`["ruby", "backend/bin/mp"]` in a source checkout);
2. the `MINEPRACTICE_MP` environment variable;
3. `mp` on PATH. The launcher offers to put it there the first time you run
   `mp` in a terminal (see [docs/CLI.md](../docs/CLI.md));
4. where the packages put it: `%LOCALAPPDATA%\Programs\MinePractice\bin\mp.cmd`
   on Windows, `~/.local/bin/mp` for the AppImage.

If there is none, `NotFoundError` says where to get MinePractice.

## What you can call

One function per protocol method, so an editor can complete them:

| | |
| --- | --- |
| `mp.paths()`, `mp.features()`, `mp.hello()` | where the data is, which extras work, the handshake |
| `mp.versions.list(type="release")` | Minecraft versions |
| `mp.install(version, on_progress=)` | download a version, Java included |
| `mp.launch(instance, account=, player_name=, memory_mb=, on_progress=, on_started=, on_log=)` | play, and wait until the game exits |
| `mp.instances.list()`, `.create(version, name=)`, `.update(id, **changes)`, `.delete(id)` | instances |
| `mp.instances.prepare_mods(id, loader="fabric", loader_version=, resolutions=)`, `.remove_loader(id)` | mod loaders |
| `mp.instances.folder_plan(id, folder)`, `.change_folder(id, folder, resolutions=)`, `.open_folder(id, folder=)` | game folders |
| `mp.loaders.list(minecraft)` | Fabric's and Quilt's versions |
| `mp.mods.search(query, instance=)`, `.list(id)`, `.plan(id, project)`, `.install(id, project)`, `.set_enabled(id, mod, enabled)`, `.remove(id, mod)` | mods from Modrinth |
| `mp.modpacks.search(query)`, `.inspect(project)`, `.import_pack(project, file=, name=, optional=)` | modpacks, as new instances |
| `mp.settings.get()`, `mp.settings.set(**values)` | settings |
| `mp.accounts.list()`, `.login(username, password, server=, profile=)`, `.login_browser(server, on_code=)`, `.select(id)`, `.remove(id)`, ... | skin-server accounts |
| `mp.servers.list(instance)`, `mp.ping(address)` | server status (needs mp-helper) |
| `mp.cli_path_status()`, `mp.cli_path_setup()` | typing `mp` in a terminal (the packages only) |
| `mp.call(method, params, on_event=)` | anything else, by name |

Results are the protocol's JSON objects as dicts, fields this package
doesn't know yet included. A failed request raises `MinePracticeError`, whose
`code` is the protocol's error code (`"instance_running"`, `"http_error"`,
...). Ctrl+C during a long operation (`prepare_mods`, `change_folder`,
`mods.install`, `modpacks.import_pack`, ...) cancels the operation,
waits until nothing is half done, then raises `KeyboardInterrupt`.

## Versions

The package and the launcher are released separately, and a newer launcher
serves an older package. At the start, the package says which protocol
version it speaks (2.1) and the launcher answers with the versions it
serves and its methods:

- versions too far apart raise `ProtocolError`, which says which one to
  update;
- a method the launcher is too old for raises `UnsupportedMethodError`
  ("Your MinePractice (0.5.3) is too old for ..."); `mp.supports(name)`
  asks first.

## Developing

```sh
python3 -m unittest discover -s python/tests -v
```

The tests use a fake backend (`tests/fake_mp.py`) for the protocol's
corners, and the real one in `backend/` when Ruby is installed.
