import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/connection_service.dart';
import '../utils/keyboard_buffer_diff.dart';
import '../widgets/ambient_glow_backdrop.dart';
import '../widgets/latency_badge.dart';
import '../widgets/touchpad_canvas.dart';

class TouchpadScreen extends StatefulWidget {
  const TouchpadScreen({super.key});

  @override
  State<TouchpadScreen> createState() => _TouchpadScreenState();
}

class _TouchpadScreenState extends State<TouchpadScreen>
    with WidgetsBindingObserver {
  final ConnectionService _connection = ConnectionService();

  final TextEditingController _textController = TextEditingController();
  final FocusNode _keyboardFocusNode = FocusNode();
  bool _isKeyboardOpen = false;
  bool _ctrlActive = false;
  bool _altActive = false;
  bool _isPopping = false;
  double _lastViewInsetBottom = 0.0;
  String _keyboardInputText = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _keyboardFocusNode.addListener(_onFocusChanged);
    _connection.addListener(_onConnectionChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keyboardFocusNode.removeListener(_onFocusChanged);
    _connection.removeListener(_onConnectionChanged);
    _textController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_keyboardFocusNode.hasFocus && _isKeyboardOpen && mounted) {
      setState(() => _isKeyboardOpen = false);
    }
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final currentBottom = View.of(context).viewInsets.bottom;
    if (_lastViewInsetBottom > 0 && currentBottom == 0 && _isKeyboardOpen) {
      _keyboardFocusNode.unfocus();
      setState(() => _isKeyboardOpen = false);
    }
    _lastViewInsetBottom = currentBottom;
  }

  void _onConnectionChanged() {
    if (!_connection.isConnected && mounted && !_isPopping) {
      _isPopping = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Disconnected from computer'),
          backgroundColor: Colors.redAccent.withValues(alpha: 0.9),
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop();
    }
  }

  void _handleBackPressed() {
    if (_connection.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    _isPopping = true;
    Navigator.of(context).pop();
    unawaited(_connection.disconnect());
  }

  void _toggleKeyboard() {
    setState(() {
      _isKeyboardOpen = !_isKeyboardOpen;
    });

    if (_isKeyboardOpen) {
      _keyboardInputText = KeyboardBufferDiff.sentinel;
      _textController.value = const TextEditingValue(
        text: KeyboardBufferDiff.sentinel,
        selection: TextSelection.collapsed(offset: 1),
      );
      _keyboardFocusNode.requestFocus();
    } else {
      _keyboardFocusNode.unfocus();
    }

    if (_connection.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  void _sendKeyWithModifiers(String key, {required bool isSpecial}) {
    final mods = <String>[
      if (_ctrlActive) 'ctrl',
      if (_altActive) 'alt',
    ];
    if (mods.isNotEmpty) {
      _connection.sendModifiedKey(mods.join('+'), key);
      setState(() {
        _ctrlActive = false;
        _altActive = false;
      });
    } else if (isSpecial) {
      _connection.sendSpecialKey(key);
    } else {
      _connection.sendText(key);
    }
    if (_connection.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  Widget _buildShortcutBar() {
    const keys = [
      (label: 'Esc', key: 'escape'),
      (label: 'Tab', key: 'tab'),
      (label: '←', key: 'left'),
      (label: '↑', key: 'up'),
      (label: '↓', key: 'down'),
      (label: '→', key: 'right'),
      (label: 'Del', key: 'delete'),
    ];

    return Container(
      height: 40,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _buildShortcutChip(
            label: 'Ctrl',
            isActive: _ctrlActive,
            onTap: () => setState(() => _ctrlActive = !_ctrlActive),
          ),
          const SizedBox(width: 8),
          _buildShortcutChip(
            label: 'Alt',
            isActive: _altActive,
            onTap: () => setState(() => _altActive = !_altActive),
          ),
          const SizedBox(width: 8),
          for (final item in keys) ...[
            _buildShortcutChip(
              label: item.label,
              onTap: () => _sendKeyWithModifiers(item.key, isSpecial: true),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildShortcutChip({
    required String label,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isActive
              ? Colors.cyan
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isActive
                ? Colors.cyan
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isActive ? Colors.black : Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  void _sendMediaAction(String action, {bool heavy = false}) {
    _connection.sendMedia(action);
    if (_connection.hapticsEnabled) {
      if (heavy) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    }
  }

  List<Widget> _buildMediaButtons({required bool compact}) {
    final actions = [
      (
        icon: _isKeyboardOpen ? Icons.keyboard_hide : Icons.keyboard,
        label: compact ? 'Key' : 'Keyboard',
        active: _isKeyboardOpen,
        onTap: _toggleKeyboard,
      ),
      (
        icon: Icons.volume_down,
        label: 'Vol -',
        active: false,
        onTap: () => _sendMediaAction('volume_down'),
      ),
      (
        icon: Icons.play_arrow,
        label: compact ? 'Play' : 'Play/Pause',
        active: false,
        onTap: () => _sendMediaAction('play_pause', heavy: true),
      ),
      (
        icon: Icons.volume_up,
        label: 'Vol +',
        active: false,
        onTap: () => _sendMediaAction('volume_up'),
      ),
      (
        icon: Icons.volume_off,
        label: 'Mute',
        active: false,
        onTap: () => _sendMediaAction('mute'),
      ),
    ];

    return actions
        .map(
          (a) => _buildActionButton(
            icon: a.icon,
            label: a.label,
            isActive: a.active,
            compact: compact,
            onTap: a.onTap,
          ),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _connection.isConnected && !_isPopping) {
          _isPopping = true;
          unawaited(_connection.disconnect());
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF020617),
        body: Stack(
          children: [
            const AmbientGlowBackdrop(
              cyanAlpha: 0.08,
              purpleAlpha: 0.08,
              invertCorners: true,
            ),

            // Hidden text field to harvest native keyboard inputs
            Opacity(
              opacity: 0.0,
              child: SizedBox(
                width: 1,
                height: 1,
                child: TextField(
                  focusNode: _keyboardFocusNode,
                  controller: _textController,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.send,
                  onChanged: (text) {
                    final diff =
                        KeyboardBufferDiff.compute(_keyboardInputText, text);
                    if (_ctrlActive || _altActive) {
                      if (diff.specialKey != null) {
                        _sendKeyWithModifiers(diff.specialKey!, isSpecial: true);
                      } else if (diff.textToSend != null &&
                          diff.textToSend!.isNotEmpty) {
                        final ch = diff.textToSend!
                            .substring(diff.textToSend!.length - 1);
                        _sendKeyWithModifiers(ch, isSpecial: false);
                      }
                      _keyboardInputText = KeyboardBufferDiff.sentinel;
                      _textController.value = const TextEditingValue(
                        text: KeyboardBufferDiff.sentinel,
                        selection: TextSelection.collapsed(offset: 1),
                      );
                      return;
                    }

                    for (int i = 0; i < diff.backspaces; i++) {
                      _connection.sendSpecialKey('backspace');
                    }
                    if (diff.specialKey != null) {
                      _connection.sendSpecialKey(diff.specialKey!);
                    }
                    if (diff.textToSend != null) {
                      _connection.sendText(diff.textToSend!);
                    }
                    _keyboardInputText = diff.nextBuffer;

                    if (diff.resetController) {
                      _textController.value = TextEditingValue(
                        text: diff.nextBuffer,
                        selection: TextSelection.collapsed(
                          offset: diff.nextBuffer.length,
                        ),
                      );
                    }
                  },
                  onSubmitted: (_) {
                    _sendKeyWithModifiers('enter', isSpecial: true);
                    _keyboardInputText = KeyboardBufferDiff.sentinel;
                    _textController.value = const TextEditingValue(
                      text: KeyboardBufferDiff.sentinel,
                      selection: TextSelection.collapsed(offset: 1),
                    );
                  },
                ),
              ),
            ),

            SafeArea(
              child: isLandscape
                  ? _buildLandscapeLayout()
                  : _buildPortraitLayout(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLandscapeLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios,
                        color: Colors.white70,
                        size: 20,
                      ),
                      onPressed: _handleBackPressed,
                    ),
                    Expanded(
                      child: Text(
                        _connection.connectedName ?? 'Connected',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    LatencyBadge(connectionService: _connection, compact: true),
                    const SizedBox(width: 8),
                  ],
                ),
                const SizedBox(height: 2),
                if (_isKeyboardOpen) _buildShortcutBar(),
                Expanded(child: TouchpadCanvas(connectionService: _connection)),
              ],
            ),
          ),
        ),
        Container(
          width: 72,
          margin: const EdgeInsets.fromLTRB(8, 12, 16, 12),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.04),
              width: 1.5,
            ),
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              children: [
                ..._buildMediaButtons(compact: true),
                IconButton(
                  icon: const Icon(
                    Icons.skip_previous,
                    color: Colors.white54,
                    size: 20,
                  ),
                  onPressed: () => _sendMediaAction('prev'),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.skip_next,
                    color: Colors.white54,
                    size: 20,
                  ),
                  onPressed: () => _sendMediaAction('next'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPortraitLayout() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios, color: Colors.white70),
                onPressed: _handleBackPressed,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _connection.connectedName ?? 'Connected',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _connection.connectedIp ?? '0.0.0.0',
                      style: const TextStyle(
                        color: Colors.cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              LatencyBadge(connectionService: _connection, compact: false),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: TouchpadCanvas(connectionService: _connection),
          ),
        ),
        if (_isKeyboardOpen) _buildShortcutBar(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.04),
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: _buildMediaButtons(compact: false),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.skip_previous,
                      color: Colors.white54,
                      size: 28,
                    ),
                    onPressed: () => _sendMediaAction('prev'),
                  ),
                  const SizedBox(width: 40),
                  IconButton(
                    icon: const Icon(
                      Icons.skip_next,
                      color: Colors.white54,
                      size: 28,
                    ),
                    onPressed: () => _sendMediaAction('next'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    bool isActive = false,
    bool compact = false,
    required VoidCallback onTap,
  }) {
    final button = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(compact ? 12 : 16),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 0.0 : 4.0,
          vertical: 6.0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.all(compact ? 8 : 10),
              decoration: BoxDecoration(
                color: isActive
                    ? Colors.cyan
                    : Colors.white.withValues(alpha: 0.04),
                shape: BoxShape.circle,
                border: compact
                    ? null
                    : Border.all(
                        color: isActive
                            ? Colors.cyan
                            : Colors.white.withValues(alpha: 0.05),
                      ),
              ),
              child: Icon(
                icon,
                color: isActive ? Colors.black : Colors.white70,
                size: compact ? 18 : 20,
              ),
            ),
            SizedBox(height: compact ? 4 : 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: isActive ? Colors.cyan : Colors.white38,
                  fontSize: compact ? 9 : 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return compact ? button : Expanded(child: button);
  }
}
