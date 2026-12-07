# AirPad

A low-latency mobile touchpad, keyboard, and media remote for your desktop over Wi-Fi.

## Desktop Server Setup

1. Install Python dependencies:
   ```bash
   pip install -r requirements.txt
   ```
2. Start the server:
   ```bash
   python server.py
   ```
   A 6-digit pairing PIN is generated on startup and shown in the terminal and system tray notification (right-click the tray icon to view or copy the PIN and IP).
   - To specify a custom PIN: `python server.py --pin 123456` (or set `AIRPAD_PIN`)
   - To run without the system tray icon: `python server.py --no-tray`
   - To disable PIN authentication on trusted private networks: `python server.py --no-auth`
   - To package as a windowless Windows `.exe`:
     ```bash
     pyinstaller --onefile --noconsole --name AirPadServer server.py
     ```

## Mobile App Setup

1. Install Flutter packages:
   ```bash
   flutter pub get
   ```
2. Run the app on your device (same Wi-Fi network as the desktop):
   ```bash
   flutter run
   ```
3. Select your computer from the auto-discovered list (UDP port `8769`) or connect manually via IP/port (WebSocket port `8765`), then enter the pairing PIN shown by `server.py`.
