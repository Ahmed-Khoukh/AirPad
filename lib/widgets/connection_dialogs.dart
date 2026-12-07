import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/connection_service.dart';

InputDecoration _dialogInputDecoration({
  required String label,
  required IconData icon,
  String? hint,
  String? errorText,
}) {
  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: Colors.cyan.withValues(alpha: 0.7)),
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
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.white30),
    prefixIcon: Icon(icon, color: Colors.cyan),
  );
}

class _AirPadDialog extends StatelessWidget {
  final Widget title;
  final List<Widget> children;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const _AirPadDialog({
    required this.title,
    required this.children,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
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
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              ...children,
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: onCancel,
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: onConfirm,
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
  }
}

void showPinPromptDialog(
  BuildContext context, {
  required DiscoveredServer server,
  required TextEditingController pinController,
  required void Function(String pin) onSubmit,
}) {
  String? errorText;
  showDialog(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return _AirPadDialog(
            title: Row(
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
            onCancel: () => Navigator.pop(dialogContext),
            onConfirm: () {
              final pin = pinController.text.trim();
              if (pin.isEmpty) {
                setDialogState(() => errorText = 'Enter the server PIN');
                return;
              }
              Navigator.pop(dialogContext);
              onSubmit(pin);
            },
            children: [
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
                controller: pinController,
                autofocus: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(
                  color: Colors.white,
                  letterSpacing: 3,
                  fontWeight: FontWeight.bold,
                ),
                decoration: _dialogInputDecoration(
                  label: 'Pairing PIN',
                  icon: Icons.pin,
                  hint: '123456',
                  errorText: errorText,
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

void showManualConnectDialog(
  BuildContext context, {
  required TextEditingController ipController,
  required TextEditingController portController,
  required TextEditingController pinController,
  required void Function(String ip, int port, String pin) onSubmit,
}) {
  String? errorText;
  showDialog(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return _AirPadDialog(
            title: const Row(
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
            onCancel: () => Navigator.pop(dialogContext),
            onConfirm: () {
              final ip = ipController.text.trim();
              final port = int.tryParse(portController.text.trim());
              final pin = pinController.text.trim();
              if (ip.isEmpty) {
                setDialogState(
                  () => errorText = 'Please enter a valid IP address.',
                );
                return;
              }
              if (port == null || port < 1 || port > 65535) {
                setDialogState(
                  () => errorText = 'Port must be a number between 1 and 65535.',
                );
                return;
              }
              Navigator.pop(dialogContext);
              onSubmit(ip, port, pin);
            },
            children: [
              const SizedBox(height: 20),
              TextField(
                controller: ipController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white),
                decoration: _dialogInputDecoration(
                  label: 'IP Address',
                  icon: Icons.laptop,
                  hint: 'e.g. 192.168.1.15',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: portController,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: _dialogInputDecoration(
                  label: 'Port',
                  icon: Icons.power,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: pinController,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: _dialogInputDecoration(
                  label: 'Pairing PIN (if enabled)',
                  icon: Icons.pin,
                  hint: 'e.g. 123456',
                ),
              ),
              if (errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  errorText!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
            ],
          );
        },
      );
    },
  );
}

void showSettingsDrawer(
  BuildContext context,
  ConnectionService connectionService,
) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return ListenableBuilder(
        listenable: connectionService,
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
                  _buildSettingsSlider(
                    label: 'Sensitivity',
                    icon: Icons.slow_motion_video,
                    value: connectionService.sensitivity,
                    onChanged: (val) =>
                        connectionService.setSensitivity(val, persist: false),
                    onChangeEnd: (val) =>
                        connectionService.setSensitivity(val, persist: true),
                  ),
                  const SizedBox(height: 12),
                  _buildSettingsSlider(
                    label: 'Scroll Speed',
                    icon: Icons.swap_vert,
                    value: connectionService.scrollSpeed,
                    onChanged: (val) =>
                        connectionService.setScrollSpeed(val, persist: false),
                    onChangeEnd: (val) =>
                        connectionService.setScrollSpeed(val, persist: true),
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
                    value: connectionService.hapticsEnabled,
                    activeThumbColor: Colors.cyan,
                    activeTrackColor: Colors.cyan.withValues(alpha: 0.3),
                    contentPadding: EdgeInsets.zero,
                    onChanged: (val) {
                      connectionService.setHapticsEnabled(val);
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
                    value: connectionService.naturalScroll,
                    activeThumbColor: Colors.cyan,
                    activeTrackColor: Colors.cyan.withValues(alpha: 0.3),
                    contentPadding: EdgeInsets.zero,
                    onChanged: connectionService.setNaturalScroll,
                  ),
                  const Divider(color: Colors.white12, height: 24),
                  SwitchListTile(
                    title: const Text(
                      'Pointer Acceleration',
                      style: TextStyle(color: Colors.white70),
                    ),
                    subtitle: const Text(
                      'Slow moves stay precise, fast flicks cross screens',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                    value: connectionService.accelerationEnabled,
                    activeThumbColor: Colors.cyan,
                    activeTrackColor: Colors.cyan.withValues(alpha: 0.3),
                    contentPadding: EdgeInsets.zero,
                    onChanged: connectionService.setAccelerationEnabled,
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

Widget _buildSettingsSlider({
  required String label,
  required IconData icon,
  required double value,
  required ValueChanged<double> onChanged,
  required ValueChanged<double> onChangeEnd,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 16)),
      Row(
        children: [
          Icon(icon, color: Colors.white54, size: 18),
          Expanded(
            child: Slider(
              value: value,
              min: 0.2,
              max: 3.0,
              activeColor: Colors.cyan,
              inactiveColor: Colors.white12,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          Text(
            value.toStringAsFixed(1),
            style: const TextStyle(
              color: Colors.cyan,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    ],
  );
}
