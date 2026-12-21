"""The connection to `mp serve`: one child process, JSON lines both ways."""

from __future__ import annotations

import itertools
import json
import os
import subprocess
import threading
import weakref
from typing import Any, Callable, Dict, Optional, Sequence, Union

from ._errors import (
    BackendExitedError,
    MinePracticeError,
    NotFoundError,
    ProtocolError,
    UnsupportedMethodError,
)
from ._locate import locate

#: The protocol version this package speaks (docs/PROTOCOL.md).
PROTOCOL = 2
PROTOCOL_MINOR = 1

Callback = Callable[[Dict[str, Any]], None]
EventCallback = Callable[[str, Dict[str, Any]], None]

UPDATE_PACKAGE = "pip install --upgrade minepractice"
DOWNLOAD = "https://bill092738.github.io/MinePractice/"


class _Pending:
    def __init__(self, on_event: Optional[EventCallback]) -> None:
        self.done = threading.Event()
        self.on_event = on_event
        self.result: Any = None
        self.error: Optional[BaseException] = None
        self.callback_error: Optional[BaseException] = None


class Connection:
    """Starts `mp serve` and talks to it. Requests may come from any thread;
    each one waits for its own answer, and its events are passed to its
    callback on the reader thread."""

    def __init__(
        self,
        mp: Union[None, str, os.PathLike, Sequence[str]] = None,
        *,
        data_dir: Union[None, str, os.PathLike] = None,
        env: Optional[Dict[str, str]] = None,
        stderr: Any = None,
        timeout: float = 30,
    ) -> None:
        command = locate(mp)
        environment = dict(os.environ if env is None else env)
        if data_dir is not None:
            environment["MINEPRACTICE_HOME"] = os.fspath(data_dir)
        try:
            self._process = subprocess.Popen(
                [*command, "serve"],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=stderr,
                env=environment,
            )
        except OSError as e:
            raise NotFoundError(f"Could not start {command[0]}: {e}. Get MinePractice from {DOWNLOAD}.") from e
        self._command = command
        self._ids = itertools.count(1)
        self._pending: Dict[int, _Pending] = {}
        self._lock = threading.Lock()
        self._write_lock = threading.Lock()
        self._ready = threading.Event()
        self._closed = False
        self.ready: Dict[str, Any] = {}
        self._reader = threading.Thread(target=self._read, name="minepractice-reader", daemon=True)
        self._reader.start()
        self._finalizer = weakref.finalize(self, Connection._stop, self._process)

        if not self._ready.wait(timeout) or not self.ready:
            self.close()
            raise NotFoundError(
                f"{' '.join(command)} didn't answer like MinePractice's mp. Get MinePractice from {DOWNLOAD}."
            )
        self.hello = self.request("hello", {"protocol": PROTOCOL, "protocol_minor": PROTOCOL_MINOR})
        self._check_version(self.hello)
        methods = self.hello.get("methods")
        self.methods: Optional[frozenset] = frozenset(methods) if isinstance(methods, list) else None

    # -- Requests --------------------------------------------------------

    def request(
        self,
        method: str,
        params: Optional[Dict[str, Any]] = None,
        *,
        on_event: Optional[EventCallback] = None,
        timeout: Optional[float] = None,
        operation: Optional[str] = None,
    ) -> Any:
        """Sends one request and waits for its result. Raises MinePracticeError
        with the backend's code if it fails. With +operation+ (the name given
        to the method), Ctrl+C cancels the operation, waits for it to stop
        and then raises KeyboardInterrupt, so nothing is left half done."""
        methods = getattr(self, "methods", None)
        if methods is not None and method not in methods:
            raise UnsupportedMethodError(
                f"Your MinePractice ({self.hello.get('version')}) is too old for {method}. Please update it: {DOWNLOAD}",
                method=method,
            )
        pending = _Pending(on_event)
        with self._lock:
            if self._closed:
                raise BackendExitedError("The MinePractice backend isn't running any more.")
            request_id = next(self._ids)
            self._pending[request_id] = pending
        message = {"id": request_id, "method": method, "params": params or {}}
        try:
            self._write(message)
            self._wait(pending, timeout, operation)
        finally:
            with self._lock:
                self._pending.pop(request_id, None)
        if pending.error is not None:
            raise pending.error
        if pending.callback_error is not None:
            raise pending.callback_error
        return pending.result

    def _wait(self, pending: _Pending, timeout: Optional[float], operation: Optional[str]) -> None:
        interrupted = False
        waited = 0.0
        while True:
            try:
                # Short waits, so Ctrl+C gets through on every platform.
                while not pending.done.wait(0.1):
                    waited += 0.1
                    if timeout is not None and waited >= timeout:
                        raise TimeoutError(f"MinePractice didn't answer within {timeout} seconds")
                break
            except KeyboardInterrupt:
                if operation is None or interrupted:
                    raise
                interrupted = True
                self._write({"id": f"cancel-{operation}", "method": "operations.cancel",
                             "params": {"operation": operation}})
        if interrupted:
            raise KeyboardInterrupt

    def _write(self, message: Dict[str, Any]) -> None:
        line = (json.dumps(message, ensure_ascii=False) + "\n").encode("utf-8")
        with self._write_lock:
            try:
                assert self._process.stdin is not None
                self._process.stdin.write(line)
                self._process.stdin.flush()
            except (BrokenPipeError, OSError, ValueError) as e:
                raise BackendExitedError("The MinePractice backend isn't running any more.") from e

    # -- Reading ----------------------------------------------------------

    def _read(self) -> None:
        assert self._process.stdout is not None
        for raw in iter(self._process.stdout.readline, b""):
            try:
                message = json.loads(raw.decode("utf-8"))
            except ValueError:
                continue  # not a protocol message
            if isinstance(message, dict):
                self._handle(message)
        self._ready.set()
        with self._lock:
            self._closed = True
            pending = list(self._pending.values())
        for p in pending:
            p.error = BackendExitedError("The MinePractice backend exited before it answered.")
            p.done.set()

    # Unknown events and unknown fields are ignored, as the protocol asks of
    # every reader: that is what lets a newer backend serve this package.
    def _handle(self, message: Dict[str, Any]) -> None:
        request_id = message.get("id")
        if request_id is None:
            if message.get("event") == "ready" and not self._ready.is_set():
                data = message.get("data")
                self.ready = data if isinstance(data, dict) else {}
                self._ready.set()
            return
        with self._lock:
            pending = self._pending.get(request_id)
        if pending is None:
            return
        if "event" in message:
            if pending.on_event is not None:
                data = message.get("data")
                try:
                    pending.on_event(str(message["event"]), data if isinstance(data, dict) else {})
                except BaseException as e:  # raised in the caller's thread, with the result
                    pending.callback_error = pending.callback_error or e
        elif "error" in message:
            error = message.get("error") or {}
            pending.error = MinePracticeError(str(error.get("message", "")), code=str(error.get("code", "")))
            pending.done.set()
        elif "result" in message:
            pending.result = message["result"]
            pending.done.set()

    # -- Versions -----------------------------------------------------------

    def _check_version(self, hello: Dict[str, Any]) -> None:
        major = hello.get("protocol", self.ready.get("protocol"))
        minor = hello.get("protocol_minor", 0)
        oldest = hello.get("protocol_oldest", major)
        version = hello.get("version", "?")
        if not isinstance(major, int) or not isinstance(oldest, int):
            raise ProtocolError(f"MinePractice {version} didn't say which protocol it speaks.")
        if PROTOCOL > major:
            raise ProtocolError(
                f"MinePractice {version} is too old for this package: it speaks protocol {major}.{minor}, "
                f"the package {PROTOCOL}.{PROTOCOL_MINOR}. Please update MinePractice: {DOWNLOAD}"
            )
        if PROTOCOL < oldest:
            raise ProtocolError(
                f"This package is too old for MinePractice {version}: it speaks protocol {PROTOCOL}, "
                f"and MinePractice serves {oldest} to {major}. Update the package: {UPDATE_PACKAGE}"
            )

    # -- Closing --------------------------------------------------------------

    def close(self) -> None:
        """Closes the backend's input, so it exits, and waits for it."""
        with self._lock:
            self._closed = True
        self._finalizer()

    @staticmethod
    def _stop(process: subprocess.Popen) -> None:
        try:
            if process.stdin:
                process.stdin.close()
            process.wait(timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            process.kill()
            process.wait()
        if process.stdout:
            process.stdout.close()


def progress_events(on_progress: Optional[Callback], **others: Optional[Callback]) -> Optional[EventCallback]:
    """An event callback that hands "progress" (and the named others) to the
    caller's functions, and ignores the rest."""
    handlers = {"progress": on_progress, **others}
    if not any(handlers.values()):
        return None

    def on_event(name: str, data: Dict[str, Any]) -> None:
        handler = handlers.get(name)
        if handler is not None:
            handler(data)

    return on_event


def without_none(**params: Any) -> Dict[str, Any]:
    return {k: v for k, v in params.items() if v is not None}
