"""What can go wrong, as exceptions."""

from __future__ import annotations


class MinePracticeError(Exception):
    """A request failed. `code` is the backend's stable error code
    (docs/PROTOCOL.md, "Error codes"), such as "http_error" or
    "instance_running"; the message is for people."""

    def __init__(self, message: str, *, code: str = "") -> None:
        super().__init__(message)
        self.code = code
        self.message = message


class NotFoundError(MinePracticeError):
    """MinePractice's `mp` command isn't installed, or isn't where it was said to be."""

    def __init__(self, message: str) -> None:
        super().__init__(message, code="not_found")


class ProtocolError(MinePracticeError):
    """This package and the launcher speak protocol versions too far apart.
    The message says which one to update."""

    def __init__(self, message: str) -> None:
        super().__init__(message, code="protocol_mismatch")


class UnsupportedMethodError(ProtocolError):
    """The launcher is older than the method this package was asked to call."""

    def __init__(self, message: str, *, method: str) -> None:
        super().__init__(message)
        self.method = method


class BackendExitedError(MinePracticeError):
    """The backend stopped before it answered."""

    def __init__(self, message: str) -> None:
        super().__init__(message, code="backend_not_running")
