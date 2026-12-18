"""Finding MinePractice's `mp` command. The package doesn't bundle the
launcher: it drives the one the player installed."""

from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path
from typing import List, Optional, Sequence, Union

from ._errors import NotFoundError

DOWNLOAD = "https://bill092738.github.io/MinePractice/"


def known_locations() -> List[Path]:
    """Where the packages put `mp`: the MSI's bin folder on Windows, and the
    script the AppImage writes to ~/.local/bin."""
    if sys.platform == "win32":
        local = os.environ.get("LOCALAPPDATA")
        return [Path(local, "Programs", "MinePractice", "bin", "mp.cmd")] if local else []
    return [Path.home() / ".local" / "bin" / "mp"]


def locate(mp: Union[None, str, os.PathLike, Sequence[str]] = None) -> List[str]:
    """The command that runs `mp`: the one given (a path, or a whole command
    as a list), $MINEPRACTICE_MP, `mp` on PATH, or a known location."""
    if mp is not None and not isinstance(mp, (str, os.PathLike)):
        return [os.fspath(part) for part in mp]

    given = os.fspath(mp) if mp is not None else os.environ.get("MINEPRACTICE_MP")
    if given:
        path = Path(given).expanduser()
        if not path.is_file():
            raise NotFoundError(f"There is no mp at {path}.")
        return command_for(path)

    found = shutil.which("mp")
    if found:
        return command_for(Path(found))
    for path in known_locations():
        if path.is_file():
            return command_for(path)
    raise NotFoundError(
        "MinePractice's mp command wasn't found. Install MinePractice from "
        f"{DOWNLOAD} and run mp once in a terminal, which offers to put it on your PATH; "
        "or say where it is: MinePractice(mp='/path/to/mp')."
    )


def command_for(path: Path) -> List[str]:
    # An AppImage runs the command line as `MinePractice.AppImage mp ...`.
    if path.suffix.lower() == ".appimage":
        return [str(path), "mp"]
    # A source checkout's backend/bin/mp is a Ruby script; Windows can't run
    # it by itself.
    if sys.platform == "win32" and path.suffix == "" and _is_script(path):
        return [os.environ.get("MINEPRACTICE_RUBY", "ruby"), str(path)]
    return [str(path)]


def _is_script(path: Path) -> bool:
    try:
        with path.open("rb") as f:
            return f.read(2) == b"#!"
    except OSError:
        return False
