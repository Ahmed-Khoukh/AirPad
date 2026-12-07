import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DiscoveredServer {
  String name;
  final String ip;
  int port;
  bool requiresPin;
  String? certSha1;
  DateTime lastSeen;

  DiscoveredServer({
    required this.name,
    required this.ip,
    required this.port,
    this.requiresPin = true,
    this.certSha1,
    required this.lastSeen,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredServer &&
          runtimeType == other.runtimeType &&
          ip == other.ip;

  @override
  int get hashCode => ip.hashCode;
}

class ConnectionService extends ChangeNotifier {
  static final ConnectionService _instance = ConnectionService._internal();
  factory ConnectionService() => _instance;
  ConnectionService._internal();

  @visibleForTesting
  ConnectionService.forTesting();

  @visibleForTesting
  void setPingForTesting(int ping) {
    _ping = ping;
    notifyListeners();
  }

  SharedPreferences? _prefs;
  RawDatagramSocket? _udpSocket;
  HttpClient? _httpClient;
  WebSocket? _webSocket;
  StreamSubscription? _wsSubscription;
  Future<void>? _disconnectFuture;

  final List<DiscoveredServer> _discoveredServers = [];
  List<DiscoveredServer> get discoveredServers =>
      List.unmodifiable(_discoveredServers);

  bool _isScanning = false;
  bool get isScanning => _isScanning;

  bool _isConnected = false;
  bool get isConnected => _isConnected;

  String? _connectedIp;
  String? get connectedIp => _connectedIp;

  String? _connectedName;
  String? get connectedName => _connectedName;

  Timer? _cleanupTimer;
  Timer? _pingTimer;
  int _ping = 0;
  int get ping => _ping;

  // Settings
  double _sensitivity = 1.0;
  double get sensitivity => _sensitivity;

  double _scrollSpeed = 1.0;
  double get scrollSpeed => _scrollSpeed;

  bool _hapticsEnabled = true;
  bool get hapticsEnabled => _hapticsEnabled;

  bool _naturalScroll = true;
  bool get naturalScroll => _naturalScroll;

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<void> _savePref(String key, Object value) async {
    final prefs = await _getPrefs();
    switch (value) {
      case final double d:
        await prefs.setDouble(key, d);
      case final bool b:
        await prefs.setBool(key, b);
    }
  }

  Future<void> initSettings() async {
    final prefs = await _getPrefs();
    _sensitivity = prefs.getDouble('sensitivity') ?? 1.0;
    _scrollSpeed = prefs.getDouble('scrollSpeed') ?? 1.0;
    _hapticsEnabled = prefs.getBool('hapticsEnabled') ?? true;
    _naturalScroll = prefs.getBool('naturalScroll') ?? true;
    notifyListeners();
  }

  Future<void> setSensitivity(double val, {bool persist = true}) async {
    _sensitivity = val;
    notifyListeners();
    if (persist) await _savePref('sensitivity', val);
  }

  Future<void> setScrollSpeed(double val, {bool persist = true}) async {
    _scrollSpeed = val;
    notifyListeners();
    if (persist) await _savePref('scrollSpeed', val);
  }

  Future<void> setHapticsEnabled(bool val) async {
    _hapticsEnabled = val;
    notifyListeners();
    await _savePref('hapticsEnabled', val);
  }

  Future<void> setNaturalScroll(bool val) async {
    _naturalScroll = val;
    notifyListeners();
    await _savePref('naturalScroll', val);
  }

  /// Start listening for UDP broadcasts from servers on the local network.
  Future<void> startScanning() async {
    if (_isScanning) return;
    _isScanning = true;
    _discoveredServers.clear();
    notifyListeners();

    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 8769);
      if (!_isScanning) {
        socket.close();
        return;
      }
      _udpSocket = socket;
      _udpSocket!.broadcastEnabled = true;

      _udpSocket!.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _udpSocket?.receive();
          if (datagram != null) {
            try {
              final rawStr = utf8.decode(datagram.data);
              final payload = json.decode(rawStr) as Map<String, dynamic>;

              final name =
                  payload['server_name'] as String? ?? 'Unknown Computer';
              final ip = datagram.address.address;
              final rawPort = payload['port'];
              final port =
                  (rawPort is int && rawPort >= 1 && rawPort <= 65535)
                      ? rawPort
                      : 8765;
              final requiresPin = payload['requires_pin'] as bool? ?? true;
              final certSha1 = payload['cert_sha1'] as String?;

              final server = DiscoveredServer(
                name: name,
                ip: ip,
                port: port,
                requiresPin: requiresPin,
                certSha1: certSha1,
                lastSeen: DateTime.now(),
              );

              final index = _discoveredServers.indexOf(server);
              if (index != -1) {
                final existing = _discoveredServers[index];
                final metadataChanged = existing.name != name ||
                    existing.port != port ||
                    existing.requiresPin != requiresPin ||
                    existing.certSha1 != certSha1;
                existing.name = name;
                existing.port = port;
                existing.requiresPin = requiresPin;
                existing.certSha1 = certSha1;
                existing.lastSeen = DateTime.now();
                if (metadataChanged) {
                  notifyListeners();
                }
              } else {
                _discoveredServers.add(server);
                notifyListeners();
              }
            } catch (e) {
              debugPrint('Failed to parse discovery packet: $e');
            }
          }
        }
      });
    } catch (e) {
      debugPrint('Failed to bind UDP socket: $e');
      stopScanning();
      return;
    }

    // Clean up servers that haven't been seen for 6 seconds
    _cleanupTimer?.cancel();
    _cleanupTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      final now = DateTime.now();
      final beforeCount = _discoveredServers.length;
      _discoveredServers
          .removeWhere((s) => now.difference(s.lastSeen).inSeconds > 6);
      if (_discoveredServers.length != beforeCount) {
        notifyListeners();
      }
    });
  }

  /// Stop scanning for servers.
  void stopScanning() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    if (_isScanning) {
      _isScanning = false;
      notifyListeners();
    }
  }

  HttpClient _buildPinnedHttpClient(String? expectedSha1) {
    final normalizedExpected = expectedSha1?.trim().toLowerCase();
    return HttpClient()
      ..badCertificateCallback = (X509Certificate cert, String host, int port) {
        if (normalizedExpected == null || normalizedExpected.isEmpty) {
          // shortcut: manual connect without discovery accepts self-signed LAN cert, upgrade with QR fingerprint pinning
          return true;
        }
        final actualSha1 = cert.sha1
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        return actualSha1 == normalizedExpected;
      };
  }

  /// Connect to the desktop server via encrypted WebSockets (wss://) and verify pairing PIN.
  Future<({bool success, String? errorMessage})> connect(
    String ip,
    int port, {
    String? serverName,
    String? pin,
    String? certSha1,
  }) async {
    await disconnect(resumeScanning: false);
    stopScanning();

    try {
      final client = _buildPinnedHttpClient(certSha1);
      _httpClient = client;

      final wsUrl = Uri.parse('wss://$ip:$port');
      final socket = await WebSocket.connect(
        wsUrl.toString(),
        customClient: client,
      ).timeout(const Duration(seconds: 4));
      _webSocket = socket;

      final authCompleter = Completer<bool>();

      _wsSubscription = socket.listen(
        (message) {
          if (message is String && message.startsWith('auth:')) {
            if (!authCompleter.isCompleted) {
              authCompleter.complete(message == 'auth:ok');
            }
            return;
          }
          if (message is String && message.startsWith('p:')) {
            try {
              final sendTime = int.parse(message.substring(2));
              final receiveTime = DateTime.now().millisecondsSinceEpoch;
              _ping = receiveTime - sendTime;
              notifyListeners();
            } catch (_) {}
          }
        },
        onDone: () {
          if (!authCompleter.isCompleted) {
            authCompleter.complete(false);
          }
          unawaited(disconnect(resumeScanning: true));
        },
        onError: (err) {
          debugPrint('WebSocket error: $err');
          if (!authCompleter.isCompleted) {
            authCompleter.complete(false);
          }
          unawaited(disconnect(resumeScanning: true));
        },
        cancelOnError: true,
      );

      socket.add('auth:${pin ?? ''}');

      final authenticated = await authCompleter.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => false,
      );

      if (!authenticated) {
        await disconnect(resumeScanning: true);
        return (
          success: false,
          errorMessage: 'Invalid pairing PIN. Check server.py terminal.',
        );
      }

      _isConnected = true;
      _connectedIp = ip;
      _connectedName = serverName ?? 'Connected Computer';
      notifyListeners();

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(milliseconds: 1500), (timer) {
        if (_isConnected && _webSocket != null) {
          final now = DateTime.now().millisecondsSinceEpoch;
          sendRaw('p:$now');
        }
      });

      return (success: true, errorMessage: null);
    } catch (e) {
      debugPrint('Connection failed: $e');
      await disconnect(resumeScanning: true);
      return (
        success: false,
        errorMessage: 'Could not connect. Ensure server is running.',
      );
    }
  }

  /// Disconnect from the desktop server (serialized so concurrent callbacks cannot race).
  Future<void> disconnect({bool resumeScanning = true}) async {
    final existing = _disconnectFuture;
    if (existing != null) {
      await existing;
      if (resumeScanning && !_isConnected) {
        unawaited(startScanning());
      }
      return;
    }

    final future = _performDisconnect(resumeScanning: resumeScanning);
    _disconnectFuture = future;
    try {
      await future;
    } finally {
      if (identical(_disconnectFuture, future)) {
        _disconnectFuture = null;
      }
    }
  }

  Future<void> _performDisconnect({required bool resumeScanning}) async {
    final hadState = _isConnected ||
        _webSocket != null ||
        _wsSubscription != null ||
        _pingTimer != null ||
        _httpClient != null;

    _isConnected = false;
    _pingTimer?.cancel();
    _pingTimer = null;

    final sub = _wsSubscription;
    _wsSubscription = null;
    final ws = _webSocket;
    _webSocket = null;
    final client = _httpClient;
    _httpClient = null;

    _connectedIp = null;
    _connectedName = null;
    _ping = 0;

    if (hadState) {
      notifyListeners();
    }

    await sub?.cancel();
    await ws?.close();
    client?.close(force: true);

    if (resumeScanning) {
      unawaited(startScanning());
    }
  }

  /// Send a raw command packet to the server.
  void sendRaw(String data) {
    if (_isConnected &&
        _webSocket != null &&
        _webSocket!.readyState == WebSocket.open) {
      _webSocket!.add(data);
    }
  }

  /// Send relative cursor move event: m:dx:dy
  void sendMove(double dx, double dy) {
    final scaledDx = dx * _sensitivity;
    final scaledDy = dy * _sensitivity;
    sendRaw('m:${scaledDx.toStringAsFixed(2)}:${scaledDy.toStringAsFixed(2)}');
  }

  /// Send mouse click: c:l (left) or c:r (right)
  void sendClick({required bool left}) {
    sendRaw(left ? 'c:l' : 'c:r');
  }

  /// Send scroll events: s:dx:dy
  void sendScroll(double dx, double dy) {
    final direction = _naturalScroll ? 1.0 : -1.0;
    final scaledDx = dx * _scrollSpeed;
    final scaledDy = dy * _scrollSpeed;
    sendRaw(
        's:${(scaledDx * -direction).toStringAsFixed(2)}:${(scaledDy * direction).toStringAsFixed(2)}');
  }

  /// Send drag events: d:s (start) or d:e (end)
  void sendDrag({required bool start}) {
    sendRaw(start ? 'd:s' : 'd:e');
  }

  /// Send media events: a:ACTION
  void sendMedia(String action) {
    sendRaw('a:$action');
  }

  /// Send keyboard special key: k:k:KEY
  void sendSpecialKey(String keyName) {
    sendRaw('k:k:$keyName');
  }

  /// Send keyboard typed text: k:t:TEXT
  void sendText(String text) {
    sendRaw('k:t:$text');
  }

  @override
  void dispose() {
    stopScanning();
    _pingTimer?.cancel();
    _pingTimer = null;
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _webSocket?.close();
    _webSocket = null;
    _httpClient?.close(force: true);
    _httpClient = null;
    super.dispose();
  }
}
