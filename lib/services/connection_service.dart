import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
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

  // Coalesced ~8ms mouse move batching
  double _pendingMoveDx = 0.0;
  double _pendingMoveDy = 0.0;
  Timer? _moveFlushTimer;

  // Settings
  double _sensitivity = 1.0;
  double get sensitivity => _sensitivity;

  double _scrollSpeed = 1.0;
  double get scrollSpeed => _scrollSpeed;

  bool _hapticsEnabled = true;
  bool get hapticsEnabled => _hapticsEnabled;

  bool _naturalScroll = true;
  bool get naturalScroll => _naturalScroll;

  bool _accelerationEnabled = true;
  bool get accelerationEnabled => _accelerationEnabled;

  // shortcut: trusted host tokens stored in SharedPreferences rather than Keychain/Keystore, upgrade to flutter_secure_storage if needed
  Map<String, String> _trustedTokens = {};

  static ({double dx, double dy}) applyPointerAcceleration(
    double dx,
    double dy, {
    required double sensitivity,
    required bool enabled,
  }) {
    if (!enabled) {
      return (dx: dx * sensitivity, dy: dy * sensitivity);
    }
    final mag = math.sqrt(dx * dx + dy * dy);
    final gain = 0.65 + (mag / 18.0).clamp(0.0, 2.15);
    return (dx: dx * sensitivity * gain, dy: dy * sensitivity * gain);
  }

  String hostKeyFor(String ip, String? certSha1) =>
      (certSha1 != null && certSha1.isNotEmpty) ? certSha1 : ip;

  bool hasSavedToken(String hostKey) => _trustedTokens.containsKey(hostKey);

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
      case final String s:
        await prefs.setString(key, s);
    }
  }

  Future<void> initSettings() async {
    final prefs = await _getPrefs();
    _sensitivity = prefs.getDouble('sensitivity') ?? 1.0;
    _scrollSpeed = prefs.getDouble('scrollSpeed') ?? 1.0;
    _hapticsEnabled = prefs.getBool('hapticsEnabled') ?? true;
    _naturalScroll = prefs.getBool('naturalScroll') ?? true;
    _accelerationEnabled = prefs.getBool('accelerationEnabled') ?? true;

    final rawTokens = prefs.getString('trustedTokens');
    if (rawTokens != null && rawTokens.isNotEmpty) {
      try {
        final decoded = json.decode(rawTokens) as Map<String, dynamic>;
        _trustedTokens =
            decoded.map((k, v) => MapEntry(k, v.toString()));
      } catch (_) {
        _trustedTokens = {};
      }
    }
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

  Future<void> setAccelerationEnabled(bool val) async {
    _accelerationEnabled = val;
    notifyListeners();
    await _savePref('accelerationEnabled', val);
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

  /// Connect to the desktop server via encrypted WebSockets (wss://) using PIN or saved trusted token.
  Future<({bool success, String? errorMessage, bool authFailed})> connect(
    String ip,
    int port, {
    String? serverName,
    String? pin,
    String? certSha1,
  }) async {
    await disconnect(resumeScanning: false);
    stopScanning();

    final hostKey = hostKeyFor(ip, certSha1);
    final savedToken =
        (pin == null || pin.isEmpty) ? _trustedTokens[hostKey] : null;
    final usedSavedToken = savedToken != null && savedToken.isNotEmpty;

    try {
      final client = _buildPinnedHttpClient(certSha1);
      _httpClient = client;

      final wsUrl = Uri.parse('wss://$ip:$port');
      final socket = await WebSocket.connect(
        wsUrl.toString(),
        customClient: client,
      ).timeout(const Duration(seconds: 4));
      _webSocket = socket;

      final authCompleter = Completer<({bool ok, String? issuedToken})>();

      _wsSubscription = socket.listen(
        (message) {
          if (message is String && message.startsWith('auth:')) {
            if (!authCompleter.isCompleted) {
              if (message == 'auth:ok') {
                authCompleter.complete((ok: true, issuedToken: null));
              } else if (message.startsWith('auth:ok:')) {
                authCompleter.complete(
                  (ok: true, issuedToken: message.substring(8)),
                );
              } else {
                authCompleter.complete((ok: false, issuedToken: null));
              }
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
            authCompleter.complete((ok: false, issuedToken: null));
          }
          unawaited(disconnect(resumeScanning: true));
        },
        onError: (err) {
          debugPrint('WebSocket error: $err');
          if (!authCompleter.isCompleted) {
            authCompleter.complete((ok: false, issuedToken: null));
          }
          unawaited(disconnect(resumeScanning: true));
        },
        cancelOnError: true,
      );

      socket.add(usedSavedToken ? 'auth:tok:$savedToken' : 'auth:${pin ?? ''}');

      final authResult = await authCompleter.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => (ok: false, issuedToken: null),
      );

      if (!authResult.ok) {
        if (usedSavedToken && _trustedTokens.remove(hostKey) != null) {
          await _savePref('trustedTokens', json.encode(_trustedTokens));
        }
        await disconnect(resumeScanning: true);
        return (
          success: false,
          errorMessage: usedSavedToken
              ? 'Saved trust expired. Enter the server PIN.'
              : 'Invalid pairing PIN. Check server.py terminal.',
          authFailed: true,
        );
      }

      final issuedToken = authResult.issuedToken;
      if (issuedToken != null && issuedToken.isNotEmpty) {
        _trustedTokens[hostKey] = issuedToken;
        await _savePref('trustedTokens', json.encode(_trustedTokens));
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

      return (success: true, errorMessage: null, authFailed: false);
    } catch (e) {
      debugPrint('Connection failed: $e');
      await disconnect(resumeScanning: true);
      return (
        success: false,
        errorMessage: 'Could not connect. Ensure server is running.',
        authFailed: false,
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
    _moveFlushTimer?.cancel();
    _moveFlushTimer = null;
    _pendingMoveDx = 0.0;
    _pendingMoveDy = 0.0;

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

  /// Accumulate relative cursor moves with optional acceleration and flush on an ~8ms cadence.
  void sendMove(double dx, double dy) {
    final scaled = applyPointerAcceleration(
      dx,
      dy,
      sensitivity: _sensitivity,
      enabled: _accelerationEnabled,
    );
    _pendingMoveDx += scaled.dx;
    _pendingMoveDy += scaled.dy;
    _moveFlushTimer ??= Timer(
      const Duration(milliseconds: 8),
      flushPendingMoves,
    );
  }

  /// Flush any queued relative cursor movement immediately.
  void flushPendingMoves() {
    _moveFlushTimer?.cancel();
    _moveFlushTimer = null;
    if (_pendingMoveDx == 0.0 && _pendingMoveDy == 0.0) return;
    final dx = _pendingMoveDx;
    final dy = _pendingMoveDy;
    _pendingMoveDx = 0.0;
    _pendingMoveDy = 0.0;
    sendRaw('m:${dx.toStringAsFixed(2)}:${dy.toStringAsFixed(2)}');
  }

  /// Send mouse click: c:l (left) or c:r (right)
  void sendClick({required bool left}) {
    flushPendingMoves();
    sendRaw(left ? 'c:l' : 'c:r');
  }

  /// Send middle mouse click: c:m
  void sendMiddleClick() {
    flushPendingMoves();
    sendRaw('c:m');
  }

  /// Send scroll events: s:dx:dy
  void sendScroll(double dx, double dy) {
    flushPendingMoves();
    final direction = _naturalScroll ? 1.0 : -1.0;
    final scaledDx = dx * _scrollSpeed;
    final scaledDy = dy * _scrollSpeed;
    sendRaw(
        's:${(scaledDx * -direction).toStringAsFixed(2)}:${(scaledDy * direction).toStringAsFixed(2)}');
  }

  /// Send drag events: d:s (start) or d:e (end)
  void sendDrag({required bool start}) {
    flushPendingMoves();
    sendRaw(start ? 'd:s' : 'd:e');
  }

  /// Send media events: a:ACTION
  void sendMedia(String action) {
    sendRaw('a:$action');
  }

  /// Send desktop multi-finger gesture: g:ACTION
  void sendGesture(String gesture) {
    sendRaw('g:$gesture');
  }

  /// Send keyboard special key: k:k:KEY
  void sendSpecialKey(String keyName) {
    sendRaw('k:k:$keyName');
  }

  /// Send modified shortcut key: k:m:MOD:KEY
  void sendModifiedKey(String modifier, String keyName) {
    sendRaw('k:m:$modifier:$keyName');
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
    _moveFlushTimer?.cancel();
    _moveFlushTimer = null;
    _wsSubscription?.cancel();
    _wsSubscription = null;
    _webSocket?.close();
    _webSocket = null;
    _httpClient?.close(force: true);
    _httpClient = null;
    super.dispose();
  }
}
