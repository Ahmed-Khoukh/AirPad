import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/connection_service.dart';
import '../widgets/ambient_glow_backdrop.dart';
import '../widgets/connection_dialogs.dart';
import 'touchpad_screen.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen>
    with SingleTickerProviderStateMixin {
  final ConnectionService _connectionService = ConnectionService();
  late AnimationController _radarController;
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController =
      TextEditingController(text: '8765');
  final TextEditingController _pinController = TextEditingController();
  bool _isConnecting = false;

  @override
  void initState() {
    super.initState();
    _connectionService.initSettings();
    _connectionService.startScanning();

    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _radarController.dispose();
    _ipController.dispose();
    _portController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _handleConnect(
    String ip,
    int port,
    String name, {
    String? pin,
    String? certSha1,
    DiscoveredServer? fallbackServer,
  }) async {
    if (_isConnecting) return;

    setState(() {
      _isConnecting = true;
    });

    if (_connectionService.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }

    final result = await _connectionService.connect(
      ip,
      port,
      serverName: name,
      pin: pin,
      certSha1: certSha1,
    );

    if (!mounted) return;

    setState(() {
      _isConnecting = false;
    });

    if (result.success) {
      if (_connectionService.hapticsEnabled) {
        HapticFeedback.heavyImpact();
      }
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const TouchpadScreen()),
      );
    } else if (result.authFailed && fallbackServer != null) {
      _promptForPin(fallbackServer);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.redAccent.withValues(alpha: 0.9),
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  result.errorMessage ??
                      'Could not connect. Ensure server is running.',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    }
  }

  void _promptForPin(DiscoveredServer server) {
    showPinPromptDialog(
      context,
      server: server,
      pinController: _pinController,
      onSubmit: (pin) => _handleConnect(
        server.ip,
        server.port,
        server.name,
        pin: pin,
        certSha1: server.certSha1,
      ),
    );
  }

  void _onServerTapped(DiscoveredServer server) {
    if (_isConnecting) return;
    final hostKey = _connectionService.hostKeyFor(server.ip, server.certSha1);
    final canAutoTrust =
        !server.requiresPin || _connectionService.hasSavedToken(hostKey);
    if (canAutoTrust) {
      _handleConnect(
        server.ip,
        server.port,
        server.name,
        certSha1: server.certSha1,
        fallbackServer: server.requiresPin ? server : null,
      );
      return;
    }

    _promptForPin(server);
  }

  Widget _buildHeader(bool isLandscape) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'AirPad',
              style: TextStyle(
                fontSize: isLandscape ? 24 : 32,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: -1,
              ),
            ),
            if (!isLandscape)
              const Text(
                'Mobile Touchpad Client',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.cyan,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.tune, color: Colors.white70),
              onPressed: () => showSettingsDrawer(context, _connectionService),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.settings_ethernet, color: Colors.white70),
              onPressed: _isConnecting
                  ? null
                  : () => showManualConnectDialog(
                        context,
                        ipController: _ipController,
                        portController: _portController,
                        pinController: _pinController,
                        onSubmit: (ip, port, pin) => _handleConnect(
                          ip,
                          port,
                          'Manual Device',
                          pin: pin,
                        ),
                      ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRadarSection(bool isLandscape) {
    final size = isLandscape ? 120.0 : 280.0;
    final iconSize = isLandscape ? 24.0 : 44.0;
    final fontSize = isLandscape ? 10.0 : 12.0;

    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _radarController,
              builder: (context, child) {
                return CustomPaint(
                  size: Size(size, size),
                  painter: RadarPainter(_radarController.value),
                );
              },
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _isConnecting ? Icons.sync : Icons.radar,
                size: iconSize,
                color: Colors.cyan,
              ),
              const SizedBox(height: 6),
              Text(
                _isConnecting
                    ? 'CONNECTING...'
                    : (isLandscape ? 'SCANNING...' : 'SCANNING NETWORK...'),
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: fontSize,
                  letterSpacing: isLandscape ? 1.0 : 2.0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceListSection(bool isLandscape) {
    if (_isConnecting) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.cyan),
      );
    }

    return ListenableBuilder(
      listenable: _connectionService,
      builder: (context, _) {
        final servers = _connectionService.discoveredServers;
        if (servers.isEmpty) {
          return Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.02),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.wifi_find, size: 40, color: Colors.white24),
                  const SizedBox(height: 8),
                  Text(
                    'Run server.py on your computer\nto auto-discover it here',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white30,
                      height: 1.4,
                      fontSize: isLandscape ? 11 : 13,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.separated(
          physics: const BouncingScrollPhysics(),
          itemCount: servers.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final server = servers[index];
            return Container(
              key: ValueKey(server.ip),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.cyan.withValues(alpha: 0.15)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.cyan.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.desktop_windows,
                      color: Colors.cyan,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    server.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 2.0),
                    child: Text(
                      'IP: ${server.ip}:${server.port}',
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (server.requiresPin)
                        Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: Icon(
                            _connectionService.hasSavedToken(
                              _connectionService.hostKeyFor(
                                server.ip,
                                server.certSha1,
                              ),
                            )
                                ? Icons.verified_user
                                : Icons.lock_outline,
                            size: 14,
                            color: Colors.cyan,
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.cyan,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.arrow_forward_ios,
                          size: 10,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                  onTap: () => _onServerTapped(server),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      body: Stack(
        children: [
          const AmbientGlowBackdrop(),
          SafeArea(
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isLandscape = MediaQuery.of(context).orientation ==
                      Orientation.landscape;

                  if (isLandscape) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeader(isLandscape),
                              const SizedBox(height: 10),
                              Expanded(child: _buildRadarSection(isLandscape)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'AVAILABLE COMPUTERS',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: _buildDeviceListSection(isLandscape),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(isLandscape),
                      const SizedBox(height: 20),
                      Expanded(flex: 4, child: _buildRadarSection(isLandscape)),
                      const SizedBox(height: 20),
                      const Text(
                        'AVAILABLE COMPUTERS',
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        flex: 5,
                        child: _buildDeviceListSection(isLandscape),
                      ),
                      const SizedBox(height: 10),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RadarPainter extends CustomPainter {
  final double animationVal;

  RadarPainter(this.animationVal);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.min(size.width, size.height) / 2;

    final circlePaint = Paint()
      ..color = Colors.cyan.withValues(alpha: 0.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (int i = 1; i <= 4; i++) {
      canvas.drawCircle(center, maxRadius * (i / 4), circlePaint);
    }

    canvas.drawLine(
      Offset(center.dx - maxRadius, center.dy),
      Offset(center.dx + maxRadius, center.dy),
      circlePaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - maxRadius),
      Offset(center.dx, center.dy + maxRadius),
      circlePaint,
    );

    final pulsePaint = Paint()
      ..color = Colors.cyan.withValues(alpha: 0.2 * (1 - animationVal))
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, maxRadius * animationVal, pulsePaint);

    final sweepPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.cyan.withValues(alpha: 0.4),
          Colors.cyan.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.25],
        transform: GradientRotation(animationVal * 2 * math.pi),
      ).createShader(Rect.fromCircle(center: center, radius: maxRadius))
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, maxRadius, sweepPaint);
  }

  @override
  bool shouldRepaint(covariant RadarPainter oldDelegate) =>
      oldDelegate.animationVal != animationVal;
}
