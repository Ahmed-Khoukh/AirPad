import asyncio
import os
import tempfile
import unittest
from unittest.mock import patch

import server


class _FakeTransport:
    def get_extra_info(self, name):
        return None


class _FakeWebSocket:
    def __init__(self, messages, remote_ip="192.168.1.50"):
        self._messages = list(messages)
        self.remote_address = (remote_ip, 55555)
        self.transport = _FakeTransport()
        self.sent = []
        self.closed = []

    async def recv(self):
        if not self._messages:
            raise asyncio.TimeoutError()
        return self._messages.pop(0)

    async def send(self, msg):
        self.sent.append(msg)

    async def close(self, code=1000, reason=""):
        self.closed.append((code, reason))

    def __aiter__(self):
        return self

    async def __anext__(self):
        if not self._messages:
            raise StopAsyncIteration
        return self._messages.pop(0)


class ServerUnitTests(unittest.TestCase):
    def setUp(self):
        server._failed_auth.clear()
        server.SERVER_PIN = "123456"

    def test_resolve_server_pin(self):
        self.assertEqual(server.resolve_server_pin(" 999 ", False), "999")
        self.assertEqual(server.resolve_server_pin("999", True), "")
        generated = server.resolve_server_pin(None, False)
        self.assertEqual(len(generated), 6)
        self.assertTrue(generated.isdigit())

    def test_subpixel_mouse_accumulation(self):
        async def run():
            loop = asyncio.get_running_loop()
            ws = _FakeWebSocket([])
            state = {"dragging": False, "rem_x": 0.0, "rem_y": 0.0}
            with patch.object(server.pyautogui, "moveRel") as mock_move:
                await server._process_command("m:0.40:0.00", ws, loop, state)
                await server._process_command("m:0.40:0.00", ws, loop, state)
                self.assertEqual(mock_move.call_count, 0)
                await server._process_command("m:0.40:0.00", ws, loop, state)
                mock_move.assert_called_once_with(1, 0)
                self.assertAlmostEqual(state["rem_x"], 0.2, places=4)

        asyncio.run(run())

    def test_special_keys_allowlist_and_text_cap(self):
        async def run():
            loop = asyncio.get_running_loop()
            ws = _FakeWebSocket([])
            state = {"dragging": False, "rem_x": 0.0, "rem_y": 0.0}
            with (
                patch.object(server.pyautogui, "press") as mock_press,
                patch.object(server, "_type_text_impl") as mock_type,
            ):
                await server._process_command("k:k:win", ws, loop, state)
                mock_press.assert_not_called()
                await server._process_command("k:k:enter", ws, loop, state)
                mock_press.assert_called_once_with("enter")

                long_text = "a" * (server.MAX_TEXT_PAYLOAD + 200)
                await server._process_command(f"k:t:{long_text}", ws, loop, state)
                mock_type.assert_called_once()
                self.assertEqual(len(mock_type.call_args[0][0]), server.MAX_TEXT_PAYLOAD)

        asyncio.run(run())

    def test_auth_success_and_rate_limit_lockout(self):
        async def run():
            ip = "10.0.0.42"
            for _ in range(server.AUTH_MAX_FAILURES):
                ws = _FakeWebSocket(["auth:000000"], remote_ip=ip)
                await server.handle_client(ws)
                self.assertEqual(ws.sent, ["auth:err"])
                self.assertEqual(ws.closed[0][0], 4001)

            # 6th attempt is rate-limited before reading recv()
            ws_locked = _FakeWebSocket(["auth:123456"], remote_ip=ip)
            await server.handle_client(ws_locked)
            self.assertEqual(ws_locked.sent, ["auth:err"])
            self.assertEqual(ws_locked.closed[0][0], 4003)

            # Different IP with valid PIN succeeds, issues a token, and handles ping
            with tempfile.TemporaryDirectory() as tmpdir:
                with patch.object(
                    server, "TRUSTED_TOKENS_PATH", os.path.join(tmpdir, "trusted.json")
                ):
                    ws_ok = _FakeWebSocket(["auth:123456", "p:42"], remote_ip="10.0.0.99")
                    await server.handle_client(ws_ok)
                    self.assertTrue(ws_ok.sent[0].startswith("auth:ok:"))
                    self.assertEqual(ws_ok.sent[1], "p:42")

        asyncio.run(run())

    def test_create_tray_icon_image(self):
        img = server._create_tray_icon_image()
        self.assertEqual(img.size, (64, 64))
        self.assertEqual(img.mode, "RGBA")

    def test_trusted_token_issuance_and_reconnect(self):
        async def run():
            with tempfile.TemporaryDirectory() as tmpdir:
                token_file = os.path.join(tmpdir, "trusted.json")
                with patch.object(server, "TRUSTED_TOKENS_PATH", token_file):
                    ws_pin = _FakeWebSocket(["auth:123456"], remote_ip="10.0.0.10")
                    await server.handle_client(ws_pin)
                    self.assertEqual(len(ws_pin.sent), 1)
                    self.assertTrue(ws_pin.sent[0].startswith("auth:ok:"))
                    issued_token = ws_pin.sent[0][8:]

                    ws_tok = _FakeWebSocket([f"auth:tok:{issued_token}", "p:7"], remote_ip="10.0.0.10")
                    await server.handle_client(ws_tok)
                    self.assertEqual(ws_tok.sent, ["auth:ok", "p:7"])

                    ws_bad = _FakeWebSocket(["auth:tok:wrongtoken"], remote_ip="10.0.0.10")
                    await server.handle_client(ws_bad)
                    self.assertEqual(ws_bad.sent, ["auth:err"])
                    self.assertEqual(ws_bad.closed[0][0], 4001)

        asyncio.run(run())

    def test_middle_click_gestures_and_modified_shortcuts(self):
        async def run():
            loop = asyncio.get_running_loop()
            ws = _FakeWebSocket([])
            state = {"dragging": False, "rem_x": 0.0, "rem_y": 0.0}
            with (
                patch.object(server.pyautogui, "click") as mock_click,
                patch.object(server.pyautogui, "hotkey") as mock_hotkey,
            ):
                await server._process_command("c:m", ws, loop, state)
                mock_click.assert_called_once_with(button="middle")

                await server._process_command("g:task_view", ws, loop, state)
                mock_hotkey.assert_called_with(*server.GESTURE_HOTKEYS["task_view"])

                mock_hotkey.reset_mock()
                await server._process_command("k:m:ctrl+alt:C", ws, loop, state)
                mock_hotkey.assert_called_once_with("ctrl", "alt", "c")

                mock_hotkey.reset_mock()
                await server._process_command("k:m:badmod:c", ws, loop, state)
                mock_hotkey.assert_not_called()

        asyncio.run(run())


if __name__ == "__main__":
    unittest.main()
