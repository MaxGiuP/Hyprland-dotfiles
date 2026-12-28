"""Exercise the real phone HTTP endpoint without reading pairing data or injecting keys."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import threading
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import Request, urlopen

SOURCE = Path(__file__).resolve().parents[1] / "tv-phone-remote"
loader = importlib.machinery.SourceFileLoader("tv_phone_remote_test", str(SOURCE))
spec = importlib.util.spec_from_loader(loader.name, loader)
remote = importlib.util.module_from_spec(spec)
loader.exec_module(remote)


class PhoneRemoteTests(unittest.TestCase):
    def setUp(self):
        self.token = patch.object(remote, "ensure_token", return_value="test-token")
        self.token.start()
        self.native = patch.object(remote, "native_tv_request", return_value={"ok": True, "handled": True})
        self.request = self.native.start()
        self.commands = patch.object(remote, "run_quiet")
        self.run = self.commands.start()
        self.httpd = remote.ThreadingHTTPServer(("127.0.0.1", 0), remote.RemoteHandler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        self.url = f"http://127.0.0.1:{self.httpd.server_port}"

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join()
        self.commands.stop()
        self.native.stop()
        self.token.stop()

    def post(self, payload):
        req = Request(self.url + "/event", data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"})
        try:
            with urlopen(req, timeout=3) as response:
                return response.status
        except HTTPError as error:
            code = error.code
            error.close()
            return code

    def test_unauthenticated_phone_cannot_control_the_home(self):
        self.assertEqual(self.post({"type": "home", "token": "wrong"}), 403)
        self.request.assert_not_called()
        self.run.assert_not_called()

    def test_directional_pad_uses_native_navigation(self):
        self.assertEqual(self.post({"type": "key", "key": "down", "token": "test-token"}), 204)
        self.request.assert_called_once_with("key", key="down")
        self.run.assert_not_called()

    def test_home_button_returns_without_killing_an_app(self):
        self.assertEqual(self.post({"type": "home", "token": "test-token"}), 204)
        self.request.assert_called_once_with("home")
        self.run.assert_not_called()

    def test_pointer_uses_native_tv_confinement(self):
        self.assertEqual(self.post({"type": "move", "dx": 10, "dy": 10, "token": "test-token"}), 204)
        self.assertEqual(self.request.call_args.args, ("pointer",))
        self.run.assert_not_called()

    def test_invalid_payload_shape_is_rejected(self):
        self.assertEqual(self.post(["not", "an", "event"]), 400)
        self.request.assert_not_called()

    def test_remote_page_includes_home_and_directional_buttons(self):
        with urlopen(self.url + "/?token=test-token", timeout=3) as response:
            page = response.read().decode()
        self.assertIn('homeButton.id = "home"', page)
        self.assertIn('bindButton(`nav-${id}`', page)
        self.assertIn('id="volume-dial"', page)
        self.assertIn('id="keyboard-input"', page)


if __name__ == "__main__":
    unittest.main()
