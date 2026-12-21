import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "python" / "src"))

import minepractice  # noqa: E402
from minepractice import (  # noqa: E402
    MinePractice, MinePracticeError, NotFoundError, ProtocolError, UnsupportedMethodError,
)

FAKE = [sys.executable, str(Path(__file__).with_name("fake_mp.py"))]


def fake(mode="new", **kw):
    return MinePractice(FAKE, env={**os.environ, "FAKE_MP": mode}, **kw)


class HandshakeTest(unittest.TestCase):
    def test_says_its_version_and_reads_the_backends(self):
        with fake() as mp:
            self.assertEqual(mp.version, "9.9.9")
            self.assertEqual(mp.protocol, (2, 1))
            self.assertEqual(mp.hello()["seen"], {"protocol": 2, "protocol_minor": 1})
            self.assertTrue(mp.supports("instances.list"))
            self.assertFalse(mp.supports("instances.prepare_mods"))

    def test_an_old_launcher_without_the_handshake_fields_still_works(self):
        with fake("old") as mp:
            self.assertEqual(mp.protocol, (2, 0))
            self.assertTrue(mp.supports("instances.prepare_mods"))  # it can't say, so assume
            self.assertEqual(mp.instances.list()[0]["id"], "a")

    def test_a_launcher_too_old_for_a_method(self):
        with fake() as mp:
            with self.assertRaises(UnsupportedMethodError) as caught:
                mp.instances.prepare_mods("a")
            self.assertIn("too old for instances.prepare_mods", str(caught.exception))
            self.assertIn("update", str(caught.exception))

    def test_versions_too_far_apart_name_the_side_to_update(self):
        with self.assertRaises(ProtocolError) as caught:
            fake("ancient")
        self.assertIn("Please update MinePractice", str(caught.exception))
        with self.assertRaises(ProtocolError) as caught:
            fake("future")
        self.assertIn("pip install --upgrade minepractice", str(caught.exception))


class RequestTest(unittest.TestCase):
    def setUp(self):
        self.mp = fake()

    def tearDown(self):
        self.mp.close()

    def test_unknown_fields_are_kept_and_unknown_events_ignored(self):
        self.assertEqual(self.mp.instances.list(), [{"id": "a", "name": "A", "sparkles": 3}])

    def test_progress_events_reach_the_callback(self):
        seen = []
        result = self.mp.call("slow", on_event=lambda name, data: seen.append((name, data.get("files_done"))))
        self.assertEqual(result, {"done": True})
        self.assertEqual([s for s in seen if s[0] == "progress"], [("progress", 0), ("progress", 1), ("progress", 2)])
        self.assertIn(("glitter", None), seen)

    def test_errors_carry_the_code(self):
        with self.assertRaises(MinePracticeError) as caught:
            self.mp.call("fails")
        self.assertEqual(caught.exception.code, "instance_running")
        self.assertIn("close the game first", str(caught.exception))

    def test_a_callback_that_raises_fails_its_request(self):
        def boom(_name, _data):
            raise ValueError("boom")

        with self.assertRaises(ValueError):
            self.mp.call("slow", on_event=boom)
        self.assertEqual(self.mp.call("slow"), {"done": True})  # the connection is fine

    def test_requests_from_several_threads(self):
        results = []
        threads = [threading.Thread(target=lambda: results.append(self.mp.call("slow"))) for _ in range(5)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(results, [{"done": True}] * 5)

    def test_ctrl_c_cancels_the_operation_first(self):
        timer = threading.Timer(0.3, lambda: signal.raise_signal(signal.SIGINT))
        timer.start()
        with self.assertRaises(KeyboardInterrupt):
            self.mp.call("copy", {"operation": "op-1"}, operation="op-1")
        self.assertEqual(self.mp.call("slow"), {"done": True})

    def test_after_close(self):
        self.mp.close()
        with self.assertRaises(MinePracticeError):
            self.mp.call("slow")


class LocateTest(unittest.TestCase):
    def test_not_found_says_where_to_get_it(self):
        with tempfile.TemporaryDirectory() as home:
            env = {"PATH": home, "HOME": home, "MINEPRACTICE_MP": ""}
            old = dict(os.environ)
            try:
                os.environ.clear()
                os.environ.update(env)
                with self.assertRaises(NotFoundError) as caught:
                    minepractice.locate()
            finally:
                os.environ.clear()
                os.environ.update(old)
        self.assertIn("https://bill092738.github.io/MinePractice/", str(caught.exception))

    def test_a_path_that_isnt_there(self):
        with self.assertRaises(NotFoundError):
            MinePractice("/nowhere/mp")

    def test_an_appimage_runs_mp_inside_it(self):
        with tempfile.TemporaryDirectory() as d:
            appimage = Path(d, "MinePractice-0.5.3-x86_64.AppImage")
            appimage.write_text("")
            self.assertEqual(minepractice.locate(appimage), [str(appimage), "mp"])

    def test_something_else_called_mp(self):
        with self.assertRaises(NotFoundError) as caught:
            MinePractice([sys.executable, "-c", "print('hello')"], timeout=5)
        self.assertIn("didn't answer like MinePractice's mp", str(caught.exception))


@unittest.skipUnless(shutil.which("ruby"), "needs Ruby for the real backend")
class RealBackendTest(unittest.TestCase):
    """This package against the backend in this repository."""

    def setUp(self):
        self.data = tempfile.mkdtemp()
        version_dir = Path(self.data, "versions", "1.21.4")
        version_dir.mkdir(parents=True)
        (version_dir / "1.21.4.json").write_text("{}")  # known, so instances.create needs no network
        self.mp = MinePractice([shutil.which("ruby"), str(ROOT / "backend" / "bin" / "mp")], data_dir=self.data,
                               stderr=subprocess.DEVNULL)

    def tearDown(self):
        self.mp.close()
        shutil.rmtree(self.data, ignore_errors=True)

    def test_handshake(self):
        self.assertEqual(self.mp.protocol, (minepractice.PROTOCOL, minepractice.PROTOCOL_MINOR))
        self.assertTrue(self.mp.supports("instances.prepare_mods"))
        self.assertEqual(self.mp.paths()["data_dir"], self.data)

    def test_instances_and_settings(self):
        created = self.mp.instances.create("1.21.4", name="Py")
        self.assertEqual(created["id"], "py")
        self.assertEqual([i["name"] for i in self.mp.instances.list()], ["Py"])
        self.mp.settings.set(memory_mb=3072)
        self.assertEqual(self.mp.settings.get()["memory_mb"], 3072)
        self.assertEqual(self.mp.instances.delete("py")["name"], "Py")

    def test_backend_errors(self):
        with self.assertRaises(MinePracticeError) as caught:
            self.mp.instances.delete("nothing")
        self.assertEqual(caught.exception.code, "invalid_request")

    def test_every_method_has_a_function_or_is_internal(self):
        source = (ROOT / "python" / "src" / "minepractice" / "__init__.py").read_text()
        missing = [m for m in self.mp._connection.methods if f'"{m}"' not in source]
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
