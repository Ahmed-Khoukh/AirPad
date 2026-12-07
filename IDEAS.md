# AirPad — Ideas & Future Optimizations

A prioritized backlog of performance, UX, and security enhancements for **AirPad**.

---

## 1. Pointer Acceleration Curve
- **Problem**: Cursor movement currently uses linear scaling (`dx * sensitivity`), which forces a trade-off between fine pixel-level precision and quickly crossing large or multi-monitor displays.
- **Idea**: Apply a velocity-based acceleration curve using pointer delta magnitude (`sqrt(dx² + dy²)`) or speed (`distance / dt`):
  - Slow movements scale gently (`< 1.0x`) for precision clicking.
  - Fast flicks scale non-linearly (`1.5x–3.0x`) to jump across screens effortlessly.
- **Suggested Setting**: Expose an "Acceleration" toggle or curve preset (`Off`, `Subtle`, `Dynamic`) in Touchpad Settings.

---

## 2. Coalesced Mouse Move Batching
- **Problem**: On 120 Hz+ mobile displays, `onPointerMove` can fire 120+ times per second, sending a separate WebSocket frame for every sample and adding unnecessary Wi-Fi / serialization overhead.
- **Idea**: Accumulate `dx` and `dy` deltas locally and flush a single `m:dx:dy` packet on a ~8 ms (`120 Hz`) or frame-aligned cadence whenever accumulated movement is non-zero.
- **Benefit**: Lower battery usage, fewer WebSocket packets, and smoother jitter-free cursor motion on congested Wi-Fi networks.

---

## 3. QR Code Pairing & Saved Trusted Hosts
- **Problem**: Typing a 6-digit PIN manually on every reconnect adds friction on trusted home networks.
- **Idea**:
  - Render an ASCII QR code in the `server.py` startup terminal encoding `airpad://<ip>:<port>?pin=<pin>` (or a pairing payload).
  - Add a "Scan QR" button in `ConnectionScreen` to connect and authenticate in one tap.
  - Persist a per-server trusted pairing token on the client and server so previously paired devices can reconnect automatically without re-entering the PIN.

---

## 4. 3-Finger, Edge & Shortcut Gestures
- **Problem**: Currently only 1-finger tap/drag and 2-finger tap/scroll are supported.
- **Idea**:
  - **3-finger tap**: Middle-click (open links in a new tab / close browser tabs).
  - **3-finger swipe left/right**: Browser Back / Forward or Switch Windows (`Alt+Tab`).
  - **3-finger swipe up/down**: Task View / Show Desktop (`Win+Tab` / `Win+D`).
  - **Optional physical click bar**: Toggleable Left / Right click buttons at the bottom of the touchpad canvas for one-handed or thumb-based clicking while dragging.
  - **Keyboard shortcut bar**: Quick-access `Ctrl`, `Alt`, `Win/Cmd`, `Tab`, `Esc`, and Arrow keys above the soft keyboard.

---

## 5. Encrypted Transport (`wss://`) with Certificate Pinning
- **Problem**: The pairing PIN prevents unauthorized clients from controlling the desktop, but `ws://` traffic (including typed text and passwords) is still unencrypted on the local network.
- **Idea**:
  - Generate a self-signed TLS certificate on first launch of `server.py` and include its SHA-256 fingerprint in the UDP discovery payload / QR code.
  - Upgrade the WebSocket connection to `wss://` and verify the server certificate's SHA-256 fingerprint on the Flutter client via `SecurityContext` / `badCertificateCallback` pinning.

---

## 6. Desktop System Tray App (`pystray`)
- **Problem**: Running `server.py` requires keeping a terminal window open in the background.
- **Idea**:
  - Wrap `server.py` with `pystray` + `Pillow` so it minimizes to the Windows System Tray or macOS Menu Bar.
  - Provide quick tray actions: **Show Pairing PIN / QR**, **Copy Local IP**, **Pause/Resume Discovery**, **Launch on Startup**, and **Quit**.
