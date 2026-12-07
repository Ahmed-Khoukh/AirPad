import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/connection_service.dart';
import '../utils/keyboard_buffer_diff.dart';
import '../widgets/latency_badge.dart';

class TouchpadScreen extends StatefulWidget {
  const TouchpadScreen({super.key});

  @override
  State<TouchpadScreen> createState() => _TouchpadScreenState();
}

class _TouchpadScreenState extends State<TouchpadScreen> {
  final ConnectionService _connection = ConnectionService();

  // Gesture states
  int _pointers = 0;
  int _maxPointersThisGesture = 0;
  bool _hasMovedThisGesture = false;
  int? _primaryScrollPointer;

  // Drag and Drop Hold Timer
  Timer? _dragTimer;
  Offset? _dragStartPoint;
  final Map<int, Offset> _pointerStartPoints = {};

  // Scoped ValueNotifiers prevent full-screen rebuilds at 60-120Hz
  final ValueNotifier<Offset?> _touchPointNotifier = ValueNotifier<Offset?>(null);
  final ValueNotifier<bool> _isDraggingNotifier = ValueNotifier<bool>(false);

  // Keyboard state
  final TextEditingController _textController = TextEditingController();
  final FocusNode _keyboardFocusNode = FocusNode();
  bool _isKeyboardOpen = false;
  bool _isPopping = false;
  String _keyboardInputText = '';

  // Scroll lock states
  String _scrollDirection = 'none'; // 'none', 'vertical', 'horizontal'
  double _scrollAccumulatedDx = 0.0;
  double _scrollAccumulatedDy = 0.0;

  @override
  void initState() {
    super.initState();
    _connection.addListener(_onConnectionChanged);
  }

  @override
  void dispose() {
    _connection.removeListener(_onConnectionChanged);
    _textController.dispose();
    _keyboardFocusNode.dispose();
    _touchPointNotifier.dispose();
    _isDraggingNotifier.dispose();
    _dragTimer?.cancel();
    super.dispose();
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

  void _handlePointerEnd(int pointer, {required bool cancelled}) {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers == 0) {
      _touchPointNotifier.value = null;
    }

    _dragTimer?.cancel();
    _pointerStartPoints.remove(pointer);
    if (_primaryScrollPointer == pointer) {
      _primaryScrollPointer = null;
    }

    if (_pointers < 2) {
      _scrollDirection = 'none';
      _scrollAccumulatedDx = 0.0;
      _scrollAccumulatedDy = 0.0;
      _primaryScrollPointer = null;
    }

    if (_pointers == 0) {
      if (_isDraggingNotifier.value) {
        _isDraggingNotifier.value = false;
        _connection.sendDrag(start: false);
        if (_connection.hapticsEnabled) HapticFeedback.lightImpact();
      } else if (!cancelled && !_hasMovedThisGesture) {
        if (_maxPointersThisGesture == 1) {
          _connection.sendClick(left: true);
          if (_connection.hapticsEnabled) HapticFeedback.lightImpact();
        } else if (_maxPointersThisGesture == 2) {
          _connection.sendClick(left: false);
          if (_connection.hapticsEnabled) HapticFeedback.mediumImpact();
        }
      }
      _maxPointersThisGesture = 0;
      _dragStartPoint = null;
      _pointerStartPoints.clear();
    }
  }

  Widget _buildTouchpadCanvas() {
    return Listener(
      onPointerDown: (event) {
        _pointers++;
        _touchPointNotifier.value = event.localPosition;
        _pointerStartPoints[event.pointer] = event.localPosition;

        if (_pointers > _maxPointersThisGesture) {
          _maxPointersThisGesture = _pointers;
        }

        if (_pointers == 2) {
          _scrollDirection = 'none';
          _scrollAccumulatedDx = 0.0;
          _scrollAccumulatedDy = 0.0;
          _primaryScrollPointer ??= event.pointer;
          _dragTimer?.cancel();
        }

        if (_pointers == 1) {
          _hasMovedThisGesture = false;
          _dragStartPoint = event.localPosition;
          _primaryScrollPointer = event.pointer;

          _dragTimer?.cancel();
          _dragTimer = Timer(const Duration(milliseconds: 350), () {
            if (mounted && _pointers == 1 && !_hasMovedThisGesture) {
              _isDraggingNotifier.value = true;
              _connection.sendDrag(start: true);
              if (_connection.hapticsEnabled) {
                HapticFeedback.mediumImpact();
              }
            }
          });
        }
      },
      onPointerMove: (event) {
        _touchPointNotifier.value = event.localPosition;

        final dx = event.delta.dx;
        final dy = event.delta.dy;

        if (!_isDraggingNotifier.value && _dragStartPoint != null) {
          final totalMove = (event.localPosition - _dragStartPoint!).distance;
          if (totalMove > 8.0) {
            _dragTimer?.cancel();
          }
        }

        final startPoint = _pointerStartPoints[event.pointer];
        if (!_hasMovedThisGesture && startPoint != null) {
          final totalDisplacement =
              (event.localPosition - startPoint).distance;
          if (totalDisplacement > 12.0) {
            _hasMovedThisGesture = true;
          }
        } else if (_isDraggingNotifier.value) {
          _hasMovedThisGesture = true;
        }

        if (_isDraggingNotifier.value || _pointers == 1) {
          _connection.sendMove(dx, dy);
        } else if (_pointers == 2) {
          // Track only one active finger for two-finger scroll to avoid duplicate events per frame
          _primaryScrollPointer ??= event.pointer;
          if (event.pointer != _primaryScrollPointer) return;

          final scaledDx = dx * 0.5;
          final scaledDy = dy * 0.5;

          if (_scrollDirection == 'none') {
            _scrollAccumulatedDx += scaledDx;
            _scrollAccumulatedDy += scaledDy;

            if (_scrollAccumulatedDx.abs() > 1.5 ||
                _scrollAccumulatedDy.abs() > 1.5) {
              if (_scrollAccumulatedDx.abs() >
                  _scrollAccumulatedDy.abs() * 1.2) {
                _scrollDirection = 'horizontal';
              } else {
                _scrollDirection = 'vertical';
              }
            }
          }

          if (_scrollDirection == 'horizontal') {
            _connection.sendScroll(scaledDx, 0.0);
          } else if (_scrollDirection == 'vertical') {
            _connection.sendScroll(0.0, scaledDy);
          }
        }
      },
      onPointerUp: (event) =>
          _handlePointerEnd(event.pointer, cancelled: false),
      onPointerCancel: (event) =>
          _handlePointerEnd(event.pointer, cancelled: true),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.02),
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
            color: Colors.cyan.withValues(alpha: 0.12),
            width: 1.5,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: TouchpadGridPainter(),
                  ),
                ),
              ),
              RepaintBoundary(
                child: ListenableBuilder(
                  listenable: Listenable.merge(
                    [_touchPointNotifier, _isDraggingNotifier],
                  ),
                  builder: (context, _) {
                    final point = _touchPointNotifier.value;
                    if (point == null) return const SizedBox.shrink();
                    final isDragging = _isDraggingNotifier.value;
                    final glowColor = isDragging ? Colors.amber : Colors.cyan;
                    return Stack(
                      children: [
                        Positioned(
                          left: point.dx - 50,
                          top: point.dy - 50,
                          child: Container(
                            width: 100,
                            height: 100,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  glowColor.withValues(
                                    alpha: isDragging ? 0.35 : 0.20,
                                  ),
                                  glowColor.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              Center(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _isDraggingNotifier,
                  builder: (context, isDragging, _) {
                    return Opacity(
                      opacity: isDragging ? 0.35 : 0.15,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isDragging
                                ? Icons.drag_indicator
                                : Icons.touch_app,
                            size: 64,
                            color: isDragging ? Colors.amber : Colors.white,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            isDragging
                                ? 'DRAGGING ACTIVE (RELEASE TO DROP)'
                                : 'TOUCHPAD ACTIVE',
                            style: TextStyle(
                              color: isDragging ? Colors.amber : Colors.white,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 2.5,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _connection.isConnected && !_isPopping) {
          _isPopping = true;
          _connection.disconnect();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF020617),
        body: Stack(
          children: [
            Positioned(
              bottom: -50,
              right: -50,
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.cyan.withValues(alpha: 0.08),
                      blurRadius: 100,
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: -100,
              left: -100,
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.deepPurple.withValues(alpha: 0.08),
                      blurRadius: 100,
                    ),
                  ],
                ),
              ),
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
                    _connection.sendSpecialKey('enter');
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (isLandscape) {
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
                                      onPressed: () {
                                        if (_connection.hapticsEnabled) {
                                          HapticFeedback.mediumImpact();
                                        }
                                        _connection.disconnect();
                                      },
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
                                    LatencyBadge(
                                      connectionService: _connection,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Expanded(
                                  child: _buildTouchpadCanvas(),
                                ),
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
                                _buildCompactActionButton(
                                  icon: _isKeyboardOpen
                                      ? Icons.keyboard_hide
                                      : Icons.keyboard,
                                  label: 'Key',
                                  isActive: _isKeyboardOpen,
                                  onTap: _toggleKeyboard,
                                ),
                                const SizedBox(height: 12),
                                _buildCompactActionButton(
                                  icon: Icons.volume_up,
                                  label: 'Vol +',
                                  onTap: () {
                                    _connection.sendMedia('volume_up');
                                    if (_connection.hapticsEnabled) {
                                      HapticFeedback.lightImpact();
                                    }
                                  },
                                ),
                                _buildCompactActionButton(
                                  icon: Icons.play_arrow,
                                  label: 'Play',
                                  onTap: () {
                                    _connection.sendMedia('play_pause');
                                    if (_connection.hapticsEnabled) {
                                      HapticFeedback.mediumImpact();
                                    }
                                  },
                                ),
                                _buildCompactActionButton(
                                  icon: Icons.volume_down,
                                  label: 'Vol -',
                                  onTap: () {
                                    _connection.sendMedia('volume_down');
                                    if (_connection.hapticsEnabled) {
                                      HapticFeedback.lightImpact();
                                    }
                                  },
                                ),
                                const SizedBox(height: 6),
                                _buildCompactActionButton(
                                  icon: Icons.volume_off,
                                  label: 'Mute',
                                  onTap: () {
                                    _connection.sendMedia('mute');
                                    if (_connection.hapticsEnabled) {
                                      HapticFeedback.lightImpact();
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  } else {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20.0,
                            vertical: 10.0,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.arrow_back_ios,
                                  color: Colors.white70,
                                ),
                                onPressed: () {
                                  if (_connection.hapticsEnabled) {
                                    HapticFeedback.mediumImpact();
                                  }
                                  _connection.disconnect();
                                },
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
                              LatencyBadge(
                                connectionService: _connection,
                                compact: false,
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                            child: _buildTouchpadCanvas(),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(30),
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.04),
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: [
                                  _buildActionButton(
                                    icon: _isKeyboardOpen
                                        ? Icons.keyboard_hide
                                        : Icons.keyboard,
                                    label: 'Keyboard',
                                    isActive: _isKeyboardOpen,
                                    onTap: _toggleKeyboard,
                                  ),
                                  _buildActionButton(
                                    icon: Icons.volume_down,
                                    label: 'Vol -',
                                    onTap: () {
                                      _connection.sendMedia('volume_down');
                                      if (_connection.hapticsEnabled) {
                                        HapticFeedback.lightImpact();
                                      }
                                    },
                                  ),
                                  _buildActionButton(
                                    icon: Icons.play_arrow,
                                    label: 'Play/Pause',
                                    onTap: () {
                                      _connection.sendMedia('play_pause');
                                      if (_connection.hapticsEnabled) {
                                        HapticFeedback.mediumImpact();
                                      }
                                    },
                                  ),
                                  _buildActionButton(
                                    icon: Icons.volume_up,
                                    label: 'Vol +',
                                    onTap: () {
                                      _connection.sendMedia('volume_up');
                                      if (_connection.hapticsEnabled) {
                                        HapticFeedback.lightImpact();
                                      }
                                    },
                                  ),
                                  _buildActionButton(
                                    icon: Icons.volume_off,
                                    label: 'Mute',
                                    onTap: () {
                                      _connection.sendMedia('mute');
                                      if (_connection.hapticsEnabled) {
                                        HapticFeedback.lightImpact();
                                      }
                                    },
                                  ),
                                ],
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
                                    onPressed: () {
                                      _connection.sendMedia('prev');
                                      if (_connection.hapticsEnabled) {
                                        HapticFeedback.lightImpact();
                                      }
                                    },
                                  ),
                                  const SizedBox(width: 40),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.skip_next,
                                      color: Colors.white54,
                                      size: 28,
                                    ),
                                    onPressed: () {
                                      _connection.sendMedia('next');
                                      if (_connection.hapticsEnabled) {
                                        HapticFeedback.lightImpact();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactActionButton({
    required IconData icon,
    required String label,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isActive
                    ? Colors.cyan
                    : Colors.white.withValues(alpha: 0.04),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: isActive ? Colors.black : Colors.white70,
                size: 18,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.cyan : Colors.white38,
                fontSize: 9,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    bool isActive = false,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 6.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isActive
                      ? Colors.cyan
                      : Colors.white.withValues(alpha: 0.04),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isActive
                        ? Colors.cyan
                        : Colors.white.withValues(alpha: 0.05),
                  ),
                ),
                child: Icon(
                  icon,
                  color: isActive ? Colors.black : Colors.white70,
                  size: 20,
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: isActive ? Colors.cyan : Colors.white38,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
}

class TouchpadGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.cyan.withValues(alpha: 0.02)
      ..strokeWidth = 1.0;

    const step = 40.0;

    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
