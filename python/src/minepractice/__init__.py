"""Drive the MinePractice Minecraft launcher from Python.

    from minepractice import MinePractice

    with MinePractice() as mp:              # starts `mp serve`
        mp.instances.create("1.21.4")
        mp.instances.prepare_mods("1.21.4", loader="fabric")
        mp.launch("1.21.4", on_progress=print, on_log=lambda entry: print(entry["message"]))

The package is a client: the launcher installed on this computer does the
work, over the same JSON-lines protocol its window uses
(docs/PROTOCOL.md). Results are the protocol's JSON objects, as dicts;
fields this package doesn't know yet are kept, not dropped.
"""

from __future__ import annotations

import os
from typing import Any, Dict, List, Optional, Sequence, Union

from ._client import PROTOCOL, PROTOCOL_MINOR, Callback, Connection, EventCallback, progress_events, without_none
from ._errors import (
    BackendExitedError,
    MinePracticeError,
    NotFoundError,
    ProtocolError,
    UnsupportedMethodError,
)
from ._locate import locate

__version__ = "0.7.1"
__all__ = [
    "MinePractice", "MinePracticeError", "NotFoundError", "ProtocolError", "UnsupportedMethodError",
    "BackendExitedError", "PROTOCOL", "PROTOCOL_MINOR", "locate",
]

Json = Dict[str, Any]


class MinePractice:
    """The launcher, running as `mp serve` for as long as this object lives
    (or until `close`, or the end of a `with` block).

    `mp` is where the launcher's command is: by default $MINEPRACTICE_MP,
    `mp` on PATH, or where the packages put it. `data_dir` overrides the
    launcher's data folder (MINEPRACTICE_HOME), for tests and experiments.
    """

    def __init__(
        self,
        mp: Union[None, str, os.PathLike, Sequence[str]] = None,
        *,
        data_dir: Union[None, str, os.PathLike] = None,
        env: Optional[Dict[str, str]] = None,
        stderr: Any = None,
        timeout: float = 30,
    ) -> None:
        self._connection = Connection(mp, data_dir=data_dir, env=env, stderr=stderr, timeout=timeout)
        self.instances = Instances(self)
        self.versions = Versions(self)
        self.loaders = Loaders(self)
        self.shaders = Shaders(self)
        self.mods = Mods(self)
        self.modpacks = Modpacks(self)
        self.settings = Settings(self)
        self.accounts = Accounts(self)
        self.servers = Servers(self)

    # -- The connection ----------------------------------------------------

    @property
    def version(self) -> str:
        """The launcher's version."""
        return str(self._connection.hello.get("version", ""))

    @property
    def protocol(self) -> tuple:
        """The protocol version the launcher speaks, as (major, minor)."""
        hello = self._connection.hello
        return (hello.get("protocol"), hello.get("protocol_minor", 0))

    def supports(self, method: str) -> bool:
        """Whether the launcher has this protocol method. A launcher too old
        to say (protocol 2.0) is assumed to have them all."""
        methods = self._connection.methods
        return methods is None or method in methods

    def call(self, method: str, params: Optional[Json] = None, *, on_event: Optional[EventCallback] = None,
             timeout: Optional[float] = None, operation: Optional[str] = None) -> Any:
        """Any protocol method, by name, for what the functions below don't
        cover. `on_event(name, data)` gets the request's events."""
        return self._connection.request(method, params, on_event=on_event, timeout=timeout, operation=operation)

    def close(self) -> None:
        """Stops the backend. A game that is running keeps running."""
        self._connection.close()

    def __enter__(self) -> "MinePractice":
        return self

    def __exit__(self, *_exc: object) -> None:
        self.close()

    # -- The launcher -------------------------------------------------------

    def hello(self) -> Json:
        return self.call("hello", {"protocol": PROTOCOL, "protocol_minor": PROTOCOL_MINOR})

    def paths(self) -> Json:
        """Where the launcher keeps its data: data_dir, game_dir."""
        return self.call("paths")

    def features(self) -> List[Json]:
        """Which extras work on this computer (they need mp-helper)."""
        return self.call("features.list")["features"]

    def install(self, version: str, *, on_progress: Optional[Callback] = None) -> Json:
        """Downloads everything a Minecraft version needs, Java included."""
        return self.call("version.install", {"id": version}, on_event=progress_events(on_progress))

    def launch(
        self,
        instance: str,
        *,
        account: Optional[str] = None,
        player_name: Optional[str] = None,
        memory_mb: Optional[int] = None,
        on_progress: Optional[Callback] = None,
        on_started: Optional[Callback] = None,
        on_log: Optional[Callback] = None,
    ) -> Json:
        """Installs the instance's version if needed, starts the game and
        waits until it exits. Returns exit_code (or signal) and log_file."""
        params = without_none(instance=instance, account=account, player_name=player_name, memory_mb=memory_mb)
        events = progress_events(on_progress, started=on_started, log=on_log)
        return self.call("game.launch", params, on_event=events)

    def ping(self, address: str) -> Json:
        """A Minecraft server's status: MOTD, players, version, latency."""
        return self.call("server.ping", {"address": address})

    def cancel(self, operation: str) -> Json:
        """Cancels a running prepare_mods or change_folder by its name."""
        return self.call("operations.cancel", {"operation": operation})

    def open_in_browser(self, url: str) -> Json:
        return self.call("browser.open", {"url": url})

    def cli_path_status(self) -> Json:
        """Whether typing `mp` in a new terminal works: "available" (only
        the packages have an `mp` to set up), "ready", "dir"."""
        return self.call("cli.path_status")

    def cli_path_setup(self) -> Json:
        """Sets `mp` up for new terminals, as Advanced options does."""
        return self.call("cli.path_setup")


class _Part:
    def __init__(self, mp: MinePractice) -> None:
        self._mp = mp


class Instances(_Part):
    """Instances: a name, a Minecraft version, a game folder, maybe a mod loader."""

    def list(self) -> List[Json]:
        return self._mp.call("instances.list")["instances"]

    def create(self, version: str, name: Optional[str] = None) -> Json:
        return self._mp.call("instances.create", without_none(version=version, name=name))

    def update(self, id: str, **changes: Any) -> Json:
        """Any of name, version, folder, custom_folder, java_path, loader=None."""
        return self._mp.call("instances.update", {"id": id, **changes})

    def delete(self, id: str) -> Json:
        """Deletes the instance and its own game folder, if it has one."""
        return self._mp.call("instances.delete", {"id": id})

    def folder_plan(self, id: str, folder: str, custom_folder: Optional[str] = None) -> Json:
        """What changing the folder would copy, and which world names are taken."""
        return self._mp.call("instances.folder_plan", without_none(id=id, folder=folder, custom_folder=custom_folder))

    def change_folder(self, id: str, folder: str, *, custom_folder: Optional[str] = None,
                      resolutions: Optional[Dict[str, str]] = None,
                      operation: Optional[str] = None, on_progress: Optional[Callback] = None) -> Json:
        """Copies the instance's worlds to "shared", "own" or "custom", then
        uses it (leaving the source intact). Ctrl+C cancels the copy cleanly."""
        operation = operation or _operation_name()
        params = without_none(id=id, folder=folder, custom_folder=custom_folder, resolutions=resolutions,
                              operation=operation)
        return self._mp.call("instances.change_folder", params, on_event=progress_events(on_progress),
                             operation=operation)

    def prepare_mods(self, id: str, loader: str = "fabric", *, loader_version: Optional[str] = None,
                     resolutions: Optional[Dict[str, str]] = None, operation: Optional[str] = None,
                     on_progress: Optional[Callback] = None) -> Json:
        """Installs Fabric or Quilt; an instance on the shared folder gets its
        own, with copies of the worlds. Ctrl+C cancels cleanly."""
        operation = operation or _operation_name()
        params = without_none(id=id, loader=loader, loader_version=loader_version, resolutions=resolutions,
                              operation=operation)
        return self._mp.call("instances.prepare_mods", params, on_event=progress_events(on_progress),
                             operation=operation)

    def remove_loader(self, id: str) -> Json:
        return self.update(id, loader=None)

    def prepare_shaders(self, id: str, shader: str = "iris", *, shader_version: Optional[str] = None,
                        resolutions: Optional[Dict[str, str]] = None, operation: Optional[str] = None,
                        on_progress: Optional[Callback] = None) -> Json:
        """Installs Iris (+ Sodium, adding Fabric if needed) or OptiFine; an
        instance on the shared folder gets its own, with copies of the worlds.
        Ctrl+C cancels cleanly."""
        operation = operation or _operation_name()
        params = without_none(id=id, shader=shader, shader_version=shader_version, resolutions=resolutions,
                              operation=operation)
        return self._mp.call("instances.prepare_shaders", params, on_event=progress_events(on_progress),
                             operation=operation)

    def remove_shader(self, id: str) -> Json:
        return self.update(id, shader=None)

    def open_folder(self, id: str, folder: str = "game") -> Json:
        """Opens the game, mods (or another) folder in the file manager."""
        return self._mp.call("instances.open_folder", {"id": id, "folder": folder})


class Versions(_Part):
    def list(self, type: Optional[str] = "release") -> Json:
        """Minecraft versions, newest first: "release", "snapshot",
        "old_beta", "old_alpha", or None for all."""
        return self._mp.call("versions.list", without_none(type=type))


class Loaders(_Part):
    def list(self, minecraft: str) -> Json:
        """Fabric's and Quilt's versions for a Minecraft version."""
        return self._mp.call("loaders.list", {"minecraft": minecraft})


class Shaders(_Part):
    def list(self, minecraft: str, *, loader: Optional[str] = None) -> Json:
        """Iris's and OptiFine's versions for a Minecraft version."""
        return self._mp.call("shaders.list", without_none(minecraft=minecraft, loader=loader))


class Mods(_Part):
    """An instance's mods, from Modrinth. The instance needs a mod loader."""

    def search(self, query: str = "", *, instance: Optional[str] = None, offset: int = 0, limit: int = 20) -> Json:
        """Mods on Modrinth, only those that fit the instance if one is given."""
        return self._mp.call("content.search", without_none(type="mod", query=query, instance=instance,
                                                            offset=offset, limit=limit))

    def versions(self, project: str, *, instance: Optional[str] = None) -> Json:
        return self._mp.call("content.versions", without_none(project=project, instance=instance))

    def list(self, id: str) -> Json:
        return self._mp.call("content.list", {"id": id})

    def plan(self, id: str, project: str, *, version_id: Optional[str] = None) -> Json:
        """What installing a mod would add, replace and keep. Changes nothing."""
        return self._mp.call("content.plan", without_none(id=id, project=project, version_id=version_id))

    def install(self, id: str, project: str, *, version_id: Optional[str] = None, operation: Optional[str] = None,
                on_progress: Optional[Callback] = None) -> Json:
        """Installs a mod and everything it needs. Ctrl+C cancels cleanly."""
        operation = operation or _operation_name()
        params = without_none(id=id, project=project, version_id=version_id, operation=operation)
        return self._mp.call("content.install", params, on_event=progress_events(on_progress), operation=operation)

    def set_enabled(self, id: str, mod: str, enabled: bool) -> Json:
        return self._mp.call("content.set_enabled", {"id": id, "mod": mod, "enabled": enabled})

    def remove(self, id: str, mod: str) -> Json:
        return self._mp.call("content.remove", {"id": id, "mod": mod})


class Modpacks(_Part):
    """Modrinth modpacks: pass a project (id or short name), or the full path of a .mrpack file."""

    def search(self, query: str = "", *, offset: int = 0, limit: int = 20) -> Json:
        return self._mp.call("content.search", {"type": "modpack", "query": query, "offset": offset, "limit": limit})

    def inspect(self, project: Optional[str] = None, *, file: Optional[str] = None,
                version_id: Optional[str] = None) -> Json:
        """What importing it would install."""
        return self._mp.call("modpack.inspect", without_none(project=project, file=file, version_id=version_id))

    def import_pack(self, project: Optional[str] = None, *, file: Optional[str] = None,
                    version_id: Optional[str] = None, name: Optional[str] = None, optional: Any = None,
                    operation: Optional[str] = None, on_progress: Optional[Callback] = None) -> Json:
        """Makes a new instance from a modpack. optional: paths of optional
        files to install too, or True for all. Ctrl+C cancels cleanly."""
        operation = operation or _operation_name()
        params = without_none(project=project, file=file, version_id=version_id, name=name, optional=optional,
                              operation=operation)
        return self._mp.call("modpack.import", params, on_event=progress_events(on_progress), operation=operation)


class Settings(_Part):
    def get(self) -> Json:
        return self._mp.call("settings.get")

    def set(self, **values: Any) -> Json:
        """Any of player_name, memory_mb, jvm_args, download_source, language."""
        return self._mp.call("settings.set", values)


class Servers(_Part):
    def list(self, instance: str) -> Json:
        """The servers in an instance's multiplayer list (needs mp-helper)."""
        return self._mp.call("servers.list", {"instance": instance})


class Accounts(_Part):
    """Skin-server accounts (LittleSkin and others), and who plays."""

    def list(self) -> Json:
        return self._mp.call("accounts.list")

    def check_server(self, server: str = "littleskin") -> Json:
        return self._mp.call("accounts.check_server", {"server": server})

    def login(self, username: str, password: str, *, server: str = "littleskin",
              profile: Optional[str] = None) -> Json:
        """Signs in with a password, which is never saved. With several
        players and no profile, the answer lists them in "profiles"."""
        params = without_none(server=server, username=username, password=password, profile=profile)
        return self._mp.call("accounts.login", params)

    def login_browser(self, server: str = "littleskin", *, on_code: Optional[Callback] = None,
                      login: Optional[str] = None) -> Json:
        """Signs in through the browser; on_code gets the code to show."""
        events = progress_events(None, device_code=on_code)
        return self._mp.call("accounts.login_browser", without_none(server=server, login=login), on_event=events)

    def login_microsoft(self, *, on_code: Optional[Callback] = None, login: Optional[str] = None) -> Json:
        """Signs in with a Microsoft account; on_code gets the code to show.
        Fails with "unsupported" until features() says microsoft_accounts
        is available."""
        events = progress_events(None, device_code=on_code)
        return self._mp.call("accounts.login_microsoft", without_none(login=login), on_event=events)

    def cancel_login(self, login: str) -> Json:
        return self._mp.call("accounts.cancel_login", {"login": login})

    def select(self, id: Optional[str]) -> Json:
        """The account that plays: an id, or "offline"."""
        return self._mp.call("accounts.select", {"id": id})

    def remove(self, id: str) -> Json:
        return self._mp.call("accounts.remove", {"id": id})

    def avatar(self, id: str, *, cached: bool = False) -> Json:
        return self._mp.call("accounts.avatar", {"id": id, "cached": cached})


def _operation_name() -> str:
    return f"python-{os.getpid()}-{id(object())}"


