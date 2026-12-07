import argparse
import asyncio
import datetime
import hmac
import json
import math
import os
import secrets
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor

# Try to import necessary libraries, provide helpful guidance if missing
try:
    import pyautogui
    import websockets
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import rsa
    from cryptography.x509.oid import NameOID
except ImportError:
    print("\n[!] Missing required Python packages!")
    print("Please install them using pip:")
    print("    pip install -r requirements.txt\n")
    sys.exit(1)

try:
    import pystray
    from PIL import Image, ImageDraw
    HAS_TRAY = True
except ImportError:
    pystray = None
    Image = None
    ImageDraw = None
    HAS_TRAY = False

# Disable pyautogui default pause to ensure real-time responsiveness
pyautogui.PAUSE = 0.0
# Disable failsafe (touchpads naturally hit corners, so we must prevent PyAutoGUI from crashing the connection on (0,0))
pyautogui.FAILSAFE = False

# Configuration
UDP_DISCOVERY_PORT = 8769
WEBSOCKET_PORT = 8765
UDP_BROADCAST_INTERVAL = 2.0  # seconds
AUTH_TIMEOUT_SECONDS = 5.0
AUTH_MAX_FAILURES = 5
AUTH_LOCKOUT_SECONDS = 60.0
MAX_TEXT_PAYLOAD = 1024
TRUSTED_TOKENS_PATH = ".airpad_trusted.json"

ALLOWED_SPECIAL_KEYS = frozenset({
    "backspace",
    "enter",
    "space",
    "tab",
    "escape",
    "up",
    "down",
    "left",
    "right",
    "delete",
    "home",
    "end",
})

ALLOWED_MODIFIERS = frozenset({"ctrl", "alt", "shift", "win"})

GESTURE_HOTKEYS = (
    {
        "task_view": ("ctrl", "up"),
        "show_desktop": ("command", "f3"),
        "switch_next": ("command", "tab"),
        "switch_prev": ("command", "shift", "tab"),
    }
    if sys.platform == "darwin"
    else {
        "task_view": ("win", "tab"),
        "show_desktop": ("win", "d"),
        "switch_next": ("alt", "tab"),
        "switch_prev": ("alt", "shift", "tab"),
    }
)

# Single-worker executor keeps OS input calls off the asyncio loop while preserving FIFO order
INPUT_EXECUTOR = ThreadPoolExecutor(max_workers=1)
SERVER_PIN = ""
CERT_SHA1 = ""
# ip -> (failure_count, lockout_until_monotonic)
_failed_auth: dict[str, tuple[int, float]] = {}


def resolve_server_pin(cli_pin: str | None, no_auth: bool) -> str:
    """Resolve the active pairing PIN from CLI flags, environment, or random generation."""
    if no_auth:
        return ""
    if cli_pin is not None:
        return cli_pin.strip()
    env_pin = os.environ.get("AIRPAD_PIN", "").strip()
    if env_pin:
        return env_pin
    return f"{secrets.randbelow(1_000_000):06d}"


def _is_rate_limited(client_ip: str, now: float | None = None) -> bool:
    entry = _failed_auth.get(client_ip)
    if entry is None:
        return False
    count, lockout_until = entry
    current = time.monotonic() if now is None else now
    if count >= AUTH_MAX_FAILURES and current < lockout_until:
        return True
    if current >= lockout_until and lockout_until > 0:
        _failed_auth.pop(client_ip, None)
    return False


def _record_auth_failure(client_ip: str, now: float | None = None) -> None:
    current = time.monotonic() if now is None else now
    count, _ = _failed_auth.get(client_ip, (0, 0.0))
    count += 1
    lockout_until = current + AUTH_LOCKOUT_SECONDS if count >= AUTH_MAX_FAILURES else 0.0
    _failed_auth[client_ip] = (count, lockout_until)


def _clear_auth_failures(client_ip: str) -> None:
    _failed_auth.pop(client_ip, None)


def _load_trusted_tokens(path: str = TRUSTED_TOKENS_PATH) -> list[str]:
    if not os.path.exists(path):
        return []
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, list):
            return [t for t in data if isinstance(t, str) and t]
    except Exception:
        pass
    return []


def _save_trusted_token(token: str, path: str = TRUSTED_TOKENS_PATH) -> None:
    tokens = _load_trusted_tokens(path)
    if token not in tokens:
        tokens.append(token)
        tokens = tokens[-32:]
        try:
            with open(path, "w", encoding="utf-8") as f:
                json.dump(tokens, f)
        except Exception as e:
            print(f"[!] Failed to save trusted token: {e}")


def ensure_tls_context(
    cert_path: str = ".airpad_cert.pem",
    key_path: str = ".airpad_key.pem",
) -> tuple[ssl.SSLContext, str]:
    """Load or generate a self-signed TLS cert for wss:// and return (SSLContext, sha1_hex)."""
    cert: x509.Certificate | None = None
    if os.path.exists(cert_path) and os.path.exists(key_path):
        try:
            with open(cert_path, "rb") as f:
                loaded = x509.load_pem_x509_certificate(f.read())
            if loaded.not_valid_after_utc > datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=1):
                cert = loaded
        except Exception:
            cert = None

    if cert is None:
        private_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        now = datetime.datetime.now(datetime.timezone.utc)
        subject = issuer = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "AirPad")])
        cert = (
            x509.CertificateBuilder()
            .subject_name(subject)
            .issuer_name(issuer)
            .public_key(private_key.public_key())
            .serial_number(x509.random_serial_number())
            .not_valid_before(now - datetime.timedelta(minutes=5))
            .not_valid_after(now + datetime.timedelta(days=365))
            .sign(private_key, hashes.SHA256())
        )
        with open(key_path, "wb") as f:
            f.write(
                private_key.private_bytes(
                    encoding=serialization.Encoding.PEM,
                    format=serialization.PrivateFormat.PKCS8,
                    encryption_algorithm=serialization.NoEncryption(),
                )
            )
        with open(cert_path, "wb") as f:
            f.write(cert.public_bytes(serialization.Encoding.PEM))

    sha1_hex = cert.fingerprint(hashes.SHA1()).hex()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(certfile=cert_path, keyfile=key_path)
    return ctx, sha1_hex


def get_local_ip() -> str:
    """Get the active local IP address of the machine."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            # Connect to a dummy public IP to resolve local interface (doesn't send any traffic)
            s.connect(("8.8.8.8", 1))
            ip = s.getsockname()[0]
        except Exception:
            ip = "127.0.0.1"
    return ip


# Native Windows structures for SendInput (for Unicode key injection)
if sys.platform == "win32":
    import ctypes

    WORD = ctypes.c_ushort
    DWORD = ctypes.c_ulong
    ULONG_PTR = ctypes.c_size_t

    class KEYBDINPUT(ctypes.Structure):
        _fields_ = [
            ("wVk", WORD),
            ("wScan", WORD),
            ("dwFlags", DWORD),
            ("time", DWORD),
            ("dwExtraInfo", ULONG_PTR),
        ]

    class MOUSEINPUT(ctypes.Structure):
        _fields_ = [
            ("dx", ctypes.c_long),
            ("dy", ctypes.c_long),
            ("mouseData", DWORD),
            ("dwFlags", DWORD),
            ("time", DWORD),
            ("dwExtraInfo", ULONG_PTR),
        ]

    class HARDWAREINPUT(ctypes.Structure):
        _fields_ = [
            ("uMsg", DWORD),
            ("wParamL", WORD),
            ("wParamH", WORD),
        ]

    class INPUT_UNION(ctypes.Union):
        _fields_ = [
            ("ki", KEYBDINPUT),
            ("mi", MOUSEINPUT),
            ("hi", HARDWAREINPUT),
        ]

    class INPUT(ctypes.Structure):
        _anonymous_ = ("u",)
        _fields_ = [
            ("type", DWORD),
            ("u", INPUT_UNION),
        ]

    INPUT_KEYBOARD = 1
    KEYEVENTF_UNICODE = 0x0004
    KEYEVENTF_KEYUP = 0x0002

    try:
        if (
            not hasattr(ctypes.windll.user32.mouse_event, "argtypes")
            or ctypes.windll.user32.mouse_event.argtypes is None
        ):
            ctypes.windll.user32.mouse_event.argtypes = [
                ctypes.c_uint32,  # dwFlags
                ctypes.c_int32,   # dx
                ctypes.c_int32,   # dy
                ctypes.c_int32,   # dwData (signed int to support negative direction)
                ctypes.c_void_p,  # dwExtraInfo
            ]
    except Exception:
        pass

    def send_unicode_string(text: str) -> bool:
        """Injects a sequence of Unicode characters (including surrogate pairs) directly into Windows input."""
        if not text:
            return False
        try:
            encoded = text.encode("utf-16-le")
            code_units = struct.unpack(f"<{len(encoded) // 2}H", encoded)
            n = len(code_units)
            inputs = (INPUT * (2 * n))()
            for i, unit in enumerate(code_units):
                inputs[2 * i].type = INPUT_KEYBOARD
                inputs[2 * i].ki.wVk = 0
                inputs[2 * i].ki.wScan = unit
                inputs[2 * i].ki.dwFlags = KEYEVENTF_UNICODE
                inputs[2 * i].ki.time = 0
                inputs[2 * i].ki.dwExtraInfo = 0

                inputs[2 * i + 1].type = INPUT_KEYBOARD
                inputs[2 * i + 1].ki.wVk = 0
                inputs[2 * i + 1].ki.wScan = unit
                inputs[2 * i + 1].ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP
                inputs[2 * i + 1].ki.time = 0
                inputs[2 * i + 1].ki.dwExtraInfo = 0

            num_sent = ctypes.windll.user32.SendInput(
                2 * n, ctypes.byref(inputs), ctypes.sizeof(INPUT)
            )
            return num_sent == (2 * n)
        except Exception as e:
            print(f"[!] Error in send_unicode_string: {e}")
            return False

    def _scroll_impl(dx: float, dy: float) -> None:
        if dy != 0:
            ctypes.windll.user32.mouse_event(0x0800, 0, 0, int(dy * 120), 0)
        if dx != 0:
            ctypes.windll.user32.mouse_event(0x01000, 0, 0, int(dx * 120), 0)

    def _type_text_impl(payload: str) -> None:
        if not send_unicode_string(payload):
            pyautogui.write(payload)
else:
    def _scroll_impl(dx: float, dy: float) -> None:
        if dy != 0:
            pyautogui.scroll(int(dy * 15))
        if dx != 0:
            try:
                pyautogui.hscroll(int(dx * 15))
            except AttributeError:
                pass

    def _type_text_impl(payload: str) -> None:
        pyautogui.write(payload)


def udp_broadcast_worker() -> None:
    """Background thread to broadcast server existence on the active LAN interface."""
    print(f"[*] Auto-discovery broadcaster started on UDP port {UDP_DISCOVERY_PORT}...")
    server_name = socket.gethostname()

    while True:
        try:
            local_ip = get_local_ip()
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
                if local_ip != "127.0.0.1":
                    sock.bind((local_ip, 0))
                payload = {
                    "server_name": server_name,
                    "ip": local_ip,
                    "port": WEBSOCKET_PORT,
                    "requires_pin": bool(SERVER_PIN),
                    "cert_sha1": CERT_SHA1,
                }
                message = json.dumps(payload).encode("utf-8")
                sock.sendto(message, ("<broadcast>", UDP_DISCOVERY_PORT))
        except Exception as e:
            print(f"[!] UDP Broadcast error: {e}")

        time.sleep(UDP_BROADCAST_INTERVAL)


async def _process_command(
    message: str,
    websocket,
    loop: asyncio.AbstractEventLoop,
    state: dict[str, object],
) -> None:
    """Process a single authenticated client command and update per-client state."""
    if not isinstance(message, str):
        return

    parts = message.split(":", 2)
    if not parts:
        return

    cmd_type = parts[0]

    # 1. Mouse Move: m:dx:dy (accumulate sub-pixel remainders so slow drags still move)
    if cmd_type == "m" and len(parts) >= 3:
        try:
            dx = float(parts[1])
            dy = float(parts[2])
            if math.isfinite(dx) and math.isfinite(dy):
                total_x = dx + float(state["rem_x"])
                total_y = dy + float(state["rem_y"])
                move_x = int(math.trunc(total_x))
                move_y = int(math.trunc(total_y))
                state["rem_x"] = total_x - move_x
                state["rem_y"] = total_y - move_y
                if move_x != 0 or move_y != 0:
                    await loop.run_in_executor(
                        INPUT_EXECUTOR, pyautogui.moveRel, move_x, move_y
                    )
        except ValueError:
            pass

    # 2. Clicks: c:l, c:r, or c:m
    elif cmd_type == "c" and len(parts) >= 2:
        btn_map = {"l": "left", "r": "right", "m": "middle"}
        btn = btn_map.get(parts[1])
        if btn is not None:
            await loop.run_in_executor(
                INPUT_EXECUTOR, lambda b=btn: pyautogui.click(button=b)
            )

    # 3. Scroll: s:dx:dy
    elif cmd_type == "s" and len(parts) >= 3:
        try:
            dx = float(parts[1])
            dy = float(parts[2])
            if math.isfinite(dx) and math.isfinite(dy):
                await loop.run_in_executor(INPUT_EXECUTOR, _scroll_impl, dx, dy)
        except ValueError:
            pass

    # 4. Drag & Drop: d:s (start) or d:e (end)
    elif cmd_type == "d" and len(parts) >= 2:
        action = parts[1]
        if action == "s":
            await loop.run_in_executor(INPUT_EXECUTOR, pyautogui.mouseDown)
            state["dragging"] = True
        elif action == "e":
            await loop.run_in_executor(INPUT_EXECUTOR, pyautogui.mouseUp)
            state["dragging"] = False

    # 5. Media keys: a:ACTION
    elif cmd_type == "a" and len(parts) >= 2:
        action = parts[1]
        media_map = {
            "volume_up": "volumeup",
            "volume_down": "volumedown",
            "mute": "volumemute",
            "play_pause": "playpause",
            "next": "nexttrack",
            "prev": "prevtrack",
        }
        key_name = media_map.get(action)
        if key_name is not None:
            await loop.run_in_executor(INPUT_EXECUTOR, pyautogui.press, key_name)

    # 6. Keyboard: k:t:TEXT, k:k:KEY, or k:m:MOD:KEY
    elif cmd_type == "k" and len(parts) >= 3:
        sub_type = parts[1]
        payload = parts[2]
        if sub_type == "t" and payload:
            capped = payload[:MAX_TEXT_PAYLOAD]
            await loop.run_in_executor(INPUT_EXECUTOR, _type_text_impl, capped)
        elif sub_type == "k" and payload in ALLOWED_SPECIAL_KEYS:
            await loop.run_in_executor(INPUT_EXECUTOR, pyautogui.press, payload)
        elif sub_type == "m" and ":" in payload:
            mod_str, key = payload.split(":", 1)
            mods = [m for m in mod_str.split("+") if m]
            valid_mods = bool(mods) and all(m in ALLOWED_MODIFIERS for m in mods)
            valid_key = key in ALLOWED_SPECIAL_KEYS or (len(key) == 1 and key.isalnum())
            if valid_mods and valid_key:
                normalized_key = key.lower() if len(key) == 1 else key
                combo = (*mods, normalized_key)
                await loop.run_in_executor(
                    INPUT_EXECUTOR, lambda c=combo: pyautogui.hotkey(*c)
                )

    # 7. Desktop gestures: g:ACTION
    elif cmd_type == "g" and len(parts) >= 2:
        hotkey = GESTURE_HOTKEYS.get(parts[1])
        if hotkey is not None:
            await loop.run_in_executor(
                INPUT_EXECUTOR, lambda c=hotkey: pyautogui.hotkey(*c)
            )

    # 8. Ping/Latency test: p:TIMESTAMP (handled directly on event loop for minimal jitter)
    elif cmd_type == "p" and len(parts) >= 2:
        await websocket.send(f"p:{parts[1]}")


async def handle_client(websocket) -> None:
    """Handles incoming WebSocket connections and processes touchpad events."""
    client_ip = websocket.remote_address[0] if websocket.remote_address else "unknown"
    print(f"[+] Client connecting from {client_ip}")

    if _is_rate_limited(client_ip):
        print(f"[!] Rate-limited client {client_ip}")
        try:
            await websocket.send("auth:err")
            await websocket.close(code=4003, reason="Too many failed attempts")
        except Exception:
            pass
        return

    # Disable Nagle's algorithm (TCP_NODELAY) for ultra-low latency direct packet sending
    try:
        sock = websocket.transport.get_extra_info("socket")
        if sock is not None:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    except Exception as e:
        print(f"[!] Failed to set TCP_NODELAY: {e}")

    loop = asyncio.get_running_loop()
    state: dict[str, object] = {"dragging": False, "rem_x": 0.0, "rem_y": 0.0}

    try:
        try:
            first_message = await asyncio.wait_for(
                websocket.recv(), timeout=AUTH_TIMEOUT_SECONDS
            )
        except asyncio.TimeoutError:
            _record_auth_failure(client_ip)
            print(f"[!] Auth timeout for {client_ip}")
            await websocket.send("auth:err")
            await websocket.close(code=4001, reason="Authentication timeout")
            return

        if SERVER_PIN:
            if not isinstance(first_message, str) or not first_message.startswith("auth:"):
                _record_auth_failure(client_ip)
                print(f"[!] Rejected unauthenticated client {client_ip}")
                await websocket.send("auth:err")
                await websocket.close(code=4001, reason="Authentication required")
                return
            if first_message.startswith("auth:tok:"):
                provided_token = first_message[9:]
                trusted = _load_trusted_tokens()
                matched = bool(provided_token) and any(
                    hmac.compare_digest(provided_token, t) for t in trusted
                )
                if not matched:
                    _record_auth_failure(client_ip)
                    print(f"[!] Invalid trusted token from {client_ip}")
                    await websocket.send("auth:err")
                    await websocket.close(code=4001, reason="Invalid trusted token")
                    return
                _clear_auth_failures(client_ip)
                await websocket.send("auth:ok")
                print(f"[+] Trusted client authenticated from {client_ip}")
            else:
                provided_pin = first_message[5:]
                if not hmac.compare_digest(provided_pin, SERVER_PIN):
                    _record_auth_failure(client_ip)
                    print(f"[!] Invalid PIN from {client_ip}")
                    await websocket.send("auth:err")
                    await websocket.close(code=4001, reason="Invalid PIN")
                    return
                _clear_auth_failures(client_ip)
                token = secrets.token_hex(24)
                _save_trusted_token(token)
                await websocket.send(f"auth:ok:{token}")
                print(f"[+] Client authenticated from {client_ip}")
        else:
            if isinstance(first_message, str) and first_message.startswith("auth:"):
                await websocket.send("auth:ok")
                print(f"[+] Client connected from {client_ip} (auth disabled)")
            else:
                await websocket.send("auth:ok")
                await _process_command(first_message, websocket, loop, state)

        async for message in websocket:
            await _process_command(message, websocket, loop, state)

    except websockets.exceptions.ConnectionClosed:
        print(f"[-] Client disconnected {client_ip}")
    except Exception as e:
        print(f"[!] Error handling client {client_ip}: {e}")
    finally:
        if state["dragging"]:
            try:
                await loop.run_in_executor(INPUT_EXECUTOR, pyautogui.mouseUp)
            except Exception:
                pass


async def main(
    use_tls: bool = True,
    stop_event: asyncio.Event | None = None,
    on_ready=None,
) -> None:
    global CERT_SHA1
    ssl_context = None
    if use_tls:
        ssl_context, CERT_SHA1 = ensure_tls_context()
    else:
        CERT_SHA1 = ""

    udp_thread = threading.Thread(target=udp_broadcast_worker, daemon=True)
    udp_thread.start()

    local_ip = get_local_ip()
    print("\n=========================================")
    print("AirPad Server is running!")
    print(f"Hostname:       {socket.gethostname()}")
    print(f"Local IP:       {local_ip}")
    print(f"WebSocket Port: {WEBSOCKET_PORT} ({'wss://' if use_tls else 'ws://'})")
    if CERT_SHA1:
        print(f"TLS SHA-1:      {CERT_SHA1}")
    if SERVER_PIN:
        print(f"Pairing PIN:    {SERVER_PIN}")
    else:
        print("Pairing PIN:    DISABLED (--no-auth)")
    print("=========================================\n")
    print("[*] Listening for incoming touchpad connections...")

    async with websockets.serve(
        handle_client,
        "0.0.0.0",
        WEBSOCKET_PORT,
        ssl=ssl_context,
        max_size=16_384,
    ):
        if on_ready is not None:
            on_ready(local_ip, asyncio.get_running_loop())
        if stop_event is not None:
            await stop_event.wait()
        else:
            await asyncio.Future()  # run forever


def _copy_to_clipboard(text: str) -> None:
    """Copy short status text (PIN or IP) to the OS clipboard without flashing a window."""
    if not text:
        return
    try:
        if sys.platform == "win32":
            subprocess.run(
                ["clip"],
                input=text.encode("utf-8"),
                check=False,
                creationflags=subprocess.CREATE_NO_WINDOW,
            )
        elif sys.platform == "darwin":
            subprocess.run(["pbcopy"], input=text.encode("utf-8"), check=False)
        else:
            res = subprocess.run(
                ["xclip", "-selection", "clipboard"],
                input=text.encode("utf-8"),
                check=False,
            )
            if res.returncode != 0:
                subprocess.run(
                    ["xsel", "--clipboard", "--input"],
                    input=text.encode("utf-8"),
                    check=False,
                )
    except Exception as e:
        print(f"[!] Clipboard copy failed: {e}")


def _create_tray_icon_image():
    """Generate a 64x64 AirPad tray icon in memory (no external asset files needed)."""
    if Image is None or ImageDraw is None:
        raise RuntimeError("Pillow is required for tray icon rendering")
    img = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle([4, 4, 60, 60], radius=14, fill=(2, 6, 23, 255), outline=(6, 182, 212, 255), width=3)
    draw.ellipse([24, 24, 40, 40], fill=(6, 182, 212, 255))
    return img


def run_with_tray(use_tls: bool) -> None:
    """Run the WebSocket server in a background thread with a system tray icon on the main thread."""
    ready_event = threading.Event()
    server_state: dict[str, object] = {
        "loop": None,
        "stop_event": None,
        "ip": get_local_ip(),
    }

    async def _server_entry() -> None:
        stop_event = asyncio.Event()
        server_state["stop_event"] = stop_event

        def _on_ready(ip: str, loop: asyncio.AbstractEventLoop) -> None:
            server_state["ip"] = ip
            server_state["loop"] = loop
            ready_event.set()

        await main(use_tls=use_tls, stop_event=stop_event, on_ready=_on_ready)

    def _server_thread() -> None:
        try:
            asyncio.run(_server_entry())
        finally:
            ready_event.set()

    thread = threading.Thread(target=_server_thread, daemon=True)
    thread.start()
    ready_event.wait(timeout=3.0)

    pin_label = SERVER_PIN if SERVER_PIN else "Disabled"
    ip_port = f"{server_state['ip']}:{WEBSOCKET_PORT}"

    def _notify_pin(icon) -> None:
        try:
            icon.notify(f"IP: {ip_port}\nPIN: {pin_label}", "AirPad Server Running")
        except Exception:
            pass

    def _on_quit(icon, item) -> None:
        loop = server_state["loop"]
        stop_event = server_state["stop_event"]
        if isinstance(loop, asyncio.AbstractEventLoop) and isinstance(stop_event, asyncio.Event):
            loop.call_soon_threadsafe(stop_event.set)
        icon.stop()

    menu = pystray.Menu(
        pystray.MenuItem(
            f"PIN: {pin_label} (Copy)" if SERVER_PIN else "PIN: Disabled",
            lambda icon, item: _copy_to_clipboard(SERVER_PIN),
            enabled=bool(SERVER_PIN),
        ),
        pystray.MenuItem(
            f"IP: {ip_port} (Copy)",
            lambda icon, item: _copy_to_clipboard(ip_port),
        ),
        pystray.MenuItem("Show PIN Notification", lambda icon, item: _notify_pin(icon)),
        pystray.MenuItem("Quit", _on_quit),
    )

    icon = pystray.Icon(
        "AirPad",
        _create_tray_icon_image(),
        title=f"AirPad ({ip_port}) - PIN: {pin_label}",
        menu=menu,
    )

    def _setup(tray_icon) -> None:
        tray_icon.visible = True
        _notify_pin(tray_icon)

    icon.run(setup=_setup)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="AirPad desktop server")
    parser.add_argument(
        "--pin",
        help="Specify a custom pairing PIN (overrides AIRPAD_PIN env var)",
        default=None,
    )
    parser.add_argument(
        "--no-auth",
        action="store_true",
        help="Disable pairing PIN requirement (only use on trusted private networks)",
    )
    parser.add_argument(
        "--no-tls",
        action="store_true",
        help="Disable wss:// TLS encryption (for local debugging only)",
    )
    parser.add_argument(
        "--no-tray",
        action="store_true",
        help="Run in console mode without a system tray icon",
    )
    args = parser.parse_args()
    SERVER_PIN = resolve_server_pin(args.pin, args.no_auth)

    try:
        if HAS_TRAY and not args.no_tray:
            run_with_tray(use_tls=not args.no_tls)
        else:
            asyncio.run(main(use_tls=not args.no_tls))
    except KeyboardInterrupt:
        print("\n[-] Server stopped manually.")
    finally:
        INPUT_EXECUTOR.shutdown(wait=False)
