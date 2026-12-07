import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/connection_service.dart';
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
  }) async {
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

  void _onServerTapped(DiscoveredServer server) {
    if (!server.requiresPin) {
      _handleConnect(server.ip, server.port, server.name);
      return;
    }

    String? errorText;
    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.cyan.withValues(alpha: 0.3),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.cyan.withValues(alpha: 0.1),
                      blurRadius: 20,
                      spreadRadius: 5,
                    )
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.lock_outline, color: Colors.cyan),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Pair with ${server.name}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enter the 6-digit PIN printed in the server.py terminal.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _pinController,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        color: Colors.white,
                        letterSpacing: 3,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Pairing PIN',
                        labelStyle: TextStyle(
                          color: Colors.cyan.withValues(alpha: 0.7),
                        ),
                        errorText: errorText,
                        enabledBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: Colors.white24),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: Colors.cyan),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        errorBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: Colors.redAccent),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedErrorBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: Colors.redAccent),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        hintText: '123456',
                        hintStyle: const TextStyle(color: Colors.white30),
                        prefixIcon: const Icon(Icons.pin, color: Colors.cyan),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(color: Colors.white54),
                          ),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: () {
                            final pin = _pinController.text.trim();
                            if (pin.isEmpty) {
                              setDialogState(() {
                                errorText = 'Enter the server PIN';
                              });
                              return;
                            }
                            Navigator.pop(dialogContext);
                            _handleConnect(
                              server.ip,
                              server.port,
                              server.name,
                              pin: pin,
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.cyan,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                          ),
                          child: const Text(
                            'Connect',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showManualConnectDialog() {
    String? errorText;
    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              child: SingleChildScrollView(
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.cyan.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.cyan.withValues(alpha: 0.1),
                        blurRadius: 20,
                        spreadRadius: 5,
                      )
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.settings_ethernet, color: Colors.cyan),
                          SizedBox(width: 10),
                          Text(
                            'Manual Connect',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _ipController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'IP Address',
                          labelStyle: TextStyle(
                            color: Colors.cyan.withValues(alpha: 0.7),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(color: Colors.white24),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: const BorderSide(color: Colors.cyan),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          hintText: 'e.g. 192.168.1.15',
                          hintStyle: const TextStyle(color: Colors.white30),
                          prefixIcon:
                              const Icon(Icons.laptop, color: Colors.cyan),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _portController,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Port',
                          labelStyle: TextStyle(
                            color: Colors.cyan.withValues(alpha: 0.7),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(color: Colors.white24),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: const BorderSide(color: Colors.cyan),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon:
                              const Icon(Icons.power, color: Colors.cyan),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Pairing PIN (if enabled)',
                          labelStyle: TextStyle(
                            color: Colors.cyan.withValues(alpha: 0.7),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(color: Colors.white24),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: const BorderSide(color: Colors.cyan),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          hintText: 'e.g. 123456',
                          hintStyle: const TextStyle(color: Colors.white30),
                          prefixIcon: const Icon(Icons.pin, color: Colors.cyan),
                        ),
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          errorText!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text(
                              'Cancel',
                              style: TextStyle(color: Colors.white54),
                            ),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton(
                            onPressed: () {
                              final ip = _ipController.text.trim();
                              final port =
                                  int.tryParse(_portController.text.trim());
                              final pin = _pinController.text.trim();
                              if (ip.isEmpty) {
                                setDialogState(() {
                                  errorText = 'Please enter a valid IP address.';
                                });
                                return;
                              }
                              if (port == null || port < 1 || port > 65535) {
                                setDialogState(() {
                                  errorText =
                                      'Port must be a number between 1 and 65535.';
                                });
                                return;
                              }
                              Navigator.pop(dialogContext);
                              _handleConnect(
                                ip,
                                port,
                                'Manual Device',
                                pin: pin,
                              );
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.cyan,
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 12,
                              ),
                            ),
                            child: const Text(
                              'Connect',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showSettingsDrawer() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return ListenableBuilder(
          listenable: _connectionService,
          builder: (context, _) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.9,
              ),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(30)),
                border: Border.all(
                  color: Colors.cyan.withValues(alpha: 0.2),
                  width: 1.5,
                ),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 50,
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Row(
                      children: [
                        Icon(Icons.tune, color: Colors.cyan),
                        SizedBox(width: 10),
                        Text(
                          'Touchpad Settings',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Sensitivity',
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    Row(
                      children: [
                        const Icon(
                          Icons.slow_motion_video,
                          color: Colors.white54,
                          size: 18,
                        ),
                        Expanded(
                          child: Slider(
                            value: _connectionService.sensitivity,
                            min: 0.2,
                            max: 3.0,
                            activeColor: Colors.cyan,
                            inactiveColor: Colors.white12,
                            onChanged: (val) {
                              _connectionService.setSensitivity(
                                val,
                                persist: false,
                              );
                            },
                            onChangeEnd: (val) {
                              _connectionService.setSensitivity(
                                val,
                                persist: true,
                              );
                            },
                          ),
                        ),
                        Text(
                          _connectionService.sensitivity.toStringAsFixed(1),
                          style: const TextStyle(
                            color: Colors.cyan,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Scroll Speed',
                      style: TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    Row(
                      children: [
                        const Icon(
                          Icons.swap_vert,
                          color: Colors.white54,
                          size: 18,
                        ),
                        Expanded(
                          child: Slider(
                            value: _connectionService.scrollSpeed,
                            min: 0.2,
                            max: 3.0,
                            activeColor: Colors.cyan,
                            inactiveColor: Colors.white12,
                            onChanged: (val) {
                              _connectionService.setScrollSpeed(
                                val,
                                persist: false,
                              );
                            },
                            onChangeEnd: (val) {
                              _connectionService.setScrollSpeed(
                                val,
                                persist: true,
                              );
                            },
                          ),
                        ),
                        Text(
                          _connectionService.scrollSpeed.toStringAsFixed(1),
                          style: const TextStyle(
                            color: Colors.cyan,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const Divider(color: Colors.white12, height: 24),
                    SwitchListTile(
                      title: const Text(
                        'Haptic Feedback',
                        style: TextStyle(color: Colors.white70),
                      ),
                      subtitle: const Text(
                        'Vibrate on taps and gestures',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                      value: _connectionService.hapticsEnabled,
                      activeThumbColor: Colors.cyan,
                      activeTrackColor: Colors.cyan.withValues(alpha: 0.3),
                      contentPadding: EdgeInsets.zero,
                      onChanged: (val) {
                        _connectionService.setHapticsEnabled(val);
                        if (val) HapticFeedback.lightImpact();
                      },
                    ),
                    const Divider(color: Colors.white12, height: 24),
                    SwitchListTile(
                      title: const Text(
                        'Natural Scrolling',
                        style: TextStyle(color: Colors.white70),
                      ),
                      subtitle: const Text(
                        'Scroll direction matches finger movement',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                      value: _connectionService.naturalScroll,
                      activeThumbColor: Colors.cyan,
                      activeTrackColor: Colors.cyan.withValues(alpha: 0.3),
                      contentPadding: EdgeInsets.zero,
                      onChanged: (val) {
                        _connectionService.setNaturalScroll(val);
                      },
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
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
              onPressed: _showSettingsDrawer,
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.settings_ethernet, color: Colors.white70),
              onPressed: _showManualConnectDialog,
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
                        const Padding(
                          padding: EdgeInsets.only(right: 8.0),
                          child: Icon(
                            Icons.lock_outline,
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
          Positioned(
            top: -100,
            right: -100,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.cyan.withValues(alpha: 0.12),
                    blurRadius: 100,
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: -150,
            left: -100,
            child: Container(
              width: 350,
              height: 350,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.deepPurple.withValues(alpha: 0.15),
                    blurRadius: 120,
                  ),
                ],
              ),
            ),
          ),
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
                              Expanded(
                                child: _buildRadarSection(isLandscape),
                              ),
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
                  } else {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(isLandscape),
                        const SizedBox(height: 20),
                        Expanded(
                          flex: 4,
                          child: _buildRadarSection(isLandscape),
                        ),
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
                  }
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
