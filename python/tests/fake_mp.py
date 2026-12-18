"""A stand-in for `mp serve`, for the protocol's corners. FAKE_MP says
which launcher to be: "new" (2.1, with methods), "old" (2.0, before the
handshake fields), "future" (serves only protocol 3), "ancient" (1)."""

import json
import sys
import time

mode = __import__("os").environ.get("FAKE_MP", "new")
VERSIONS = {"new": (2, 1, 2), "old": (2, None, None), "future": (4, 0, 3), "ancient": (1, 0, 1)}
major, minor, oldest = VERSIONS[mode]


def send(message):
    sys.stdout.write(json.dumps(message) + "\n")
    sys.stdout.flush()


print("some noise that isn't JSON", flush=True)
ready = {"version": "9.9.9", "protocol": major, "whatever": True}
if minor is not None:
    ready["protocol_minor"] = minor
send({"event": "ready", "data": ready})
send({"event": "backend_mood", "data": {"mood": "fine"}})  # an event nobody knows

cancelled = set()
for line in sys.stdin:
    request = json.loads(line)
    rid, method, params = request["id"], request["method"], request.get("params", {})
    if method == "hello":
        result = {"name": "minepractice", "version": "9.9.9", "protocol": major, "seen": params}
        if minor is not None:
            result.update(protocol_minor=minor, protocol_oldest=oldest,
                          methods=["hello", "instances.list", "slow", "fails", "operations.cancel", "copy"])
        send({"id": rid, "result": result})
    elif method == "instances.list":
        send({"id": rid, "result": {"instances": [{"id": "a", "name": "A", "sparkles": 3}], "extra": 1}})
    elif method == "slow":
        for i in range(3):
            send({"id": rid, "event": "progress", "data": {"stage": "downloading", "files_done": i}})
            send({"id": rid, "event": "glitter", "data": {}})
        send({"id": rid, "result": {"done": True}})
    elif method == "fails":
        send({"id": rid, "error": {"code": "instance_running", "message": "A is running; close the game first"}})
    elif method == "operations.cancel":
        cancelled.add(params["operation"])
        send({"id": rid, "result": {"cancelled": True}})
    elif method == "copy":
        while params["operation"] not in cancelled:
            ready_line = sys.stdin.readline()
            if not ready_line:
                sys.exit(0)
            cancel = json.loads(ready_line)
            cancelled.add(cancel["params"]["operation"])
            send({"id": cancel["id"], "result": {"cancelled": True}})
        time.sleep(0.1)
        send({"id": rid, "error": {"code": "cancelled", "message": "Cancelled"}})
    else:
        send({"id": rid, "error": {"code": "unknown_method", "message": f"no method {method}"}})
