import 'dart:io';
import 'package:air_pad/services/connection_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DiscoveredServer', () {
    test('equality is based on IP address', () {
      final a = DiscoveredServer(
        name: 'PC-1',
        ip: '192.168.1.10',
        port: 8765,
        lastSeen: DateTime(2026),
      );
      final b = DiscoveredServer(
        name: 'PC-1-Renamed',
        ip: '192.168.1.10',
        port: 9000,
        requiresPin: false,
        lastSeen: DateTime(2027),
      );
      final c = DiscoveredServer(
        name: 'PC-2',
        ip: '192.168.1.11',
        port: 8765,
        lastSeen: DateTime(2026),
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  group('ConnectionService settings', () {
    test('loads defaults and persists updated values', () async {
      SharedPreferences.setMockInitialValues({
        'sensitivity': 2.2,
        'scrollSpeed': 1.5,
        'hapticsEnabled': false,
        'naturalScroll': false,
      });

      final service = ConnectionService.forTesting();
      await service.initSettings();

      expect(service.sensitivity, 2.2);
      expect(service.scrollSpeed, 1.5);
      expect(service.hapticsEnabled, isFalse);
      expect(service.naturalScroll, isFalse);

      await service.setSensitivity(1.8, persist: false);
      expect(service.sensitivity, 1.8);
      final prefsBeforePersist = await SharedPreferences.getInstance();
      expect(prefsBeforePersist.getDouble('sensitivity'), 2.2);

      await service.setSensitivity(1.8, persist: true);
      expect(prefsBeforePersist.getDouble('sensitivity'), 1.8);

      await service.setHapticsEnabled(true);
      expect(service.hapticsEnabled, isTrue);
      expect(prefsBeforePersist.getBool('hapticsEnabled'), isTrue);

      service.dispose();
    });
  });

  group('ConnectionService connection recovery', () {
    test('connect failure to closed port returns error and stays disconnected',
        () async {
      // Bind an ephemeral port and close it immediately to guarantee connection refusal
      final tempServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = tempServer.port;
      await tempServer.close();

      await HttpOverrides.runWithHttpOverrides(() async {
        final service = ConnectionService.forTesting();
        try {
          final result = await service.connect(
            '127.0.0.1',
            closedPort,
            serverName: 'Local Test',
            pin: '000000',
          );

          expect(result.success, isFalse);
          expect(result.errorMessage, isNotNull);
          expect(service.isConnected, isFalse);
          expect(service.connectedIp, isNull);
        } finally {
          service.dispose();
        }
      }, _RealHttpOverrides());
    });
  });
}
