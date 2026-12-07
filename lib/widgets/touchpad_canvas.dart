import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/connection_service.dart';

class TouchpadCanvas extends StatefulWidget {
  final ConnectionService connectionService;

  const TouchpadCanvas({super.key, required this.connectionService});

  @override
  State<TouchpadCanvas> createState() => _TouchpadCanvasState();
}

class _TouchpadCanvasState extends State<TouchpadCanvas> {
  int _pointers = 0;
  int _maxPointersThisGesture = 0;
  bool _hasMovedThisGesture = false;
  int? _primaryScrollPointer;
  int? _threeFingerPointer;
  double _threeFingerDx = 0.0;
  double _threeFingerDy = 0.0;
  bool _threeFingerTriggered = false;

  Timer? _dragTimer;
  Offset? _dragStartPoint;
  final Map<int, Offset> _pointerStartPoints = {};

  final ValueNotifier<Offset?> _touchPointNotifier =
      ValueNotifier<Offset?>(null);
  final ValueNotifier<bool> _isDraggingNotifier = ValueNotifier<bool>(false);

  String _scrollDirection = 'none';
  double _scrollAccumulatedDx = 0.0;
  double _scrollAccumulatedDy = 0.0;

  @override
  void dispose() {
    _touchPointNotifier.dispose();
    _isDraggingNotifier.dispose();
    _dragTimer?.cancel();
    super.dispose();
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

    if (_pointers < 3) {
      _threeFingerPointer = null;
      _threeFingerDx = 0.0;
      _threeFingerDy = 0.0;
      _threeFingerTriggered = false;
    }

    if (_pointers < 2) {
      _scrollDirection = 'none';
      _scrollAccumulatedDx = 0.0;
      _scrollAccumulatedDy = 0.0;
      _primaryScrollPointer = null;
    }

    if (_pointers == 0) {
      final haptics = widget.connectionService.hapticsEnabled;
      if (_isDraggingNotifier.value) {
        _isDraggingNotifier.value = false;
        widget.connectionService.sendDrag(start: false);
        if (haptics) HapticFeedback.lightImpact();
      } else if (!cancelled && !_hasMovedThisGesture) {
        if (_maxPointersThisGesture == 1) {
          widget.connectionService.sendClick(left: true);
          if (haptics) HapticFeedback.lightImpact();
        } else if (_maxPointersThisGesture == 2) {
          widget.connectionService.sendClick(left: false);
          if (haptics) HapticFeedback.mediumImpact();
        } else if (_maxPointersThisGesture == 3) {
          widget.connectionService.sendMiddleClick();
          if (haptics) HapticFeedback.mediumImpact();
        }
      }
      _maxPointersThisGesture = 0;
      _dragStartPoint = null;
      _pointerStartPoints.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        _pointers++;
        _touchPointNotifier.value = event.localPosition;
        _pointerStartPoints[event.pointer] = event.localPosition;

        if (_pointers > _maxPointersThisGesture) {
          _maxPointersThisGesture = _pointers;
        }

        if (_pointers == 3) {
          _threeFingerPointer ??= event.pointer;
          _threeFingerDx = 0.0;
          _threeFingerDy = 0.0;
          _threeFingerTriggered = false;
          _dragTimer?.cancel();
        }

        if (_pointers == 2) {
          _scrollDirection = 'none';
          _scrollAccumulatedDx = 0.0;
          _scrollAccumulatedDy = 0.0;
          _primaryScrollPointer ??= event.pointer;
          _dragTimer?.cancel();
        }

        if (_pointers == 1 && _maxPointersThisGesture == 1) {
          _hasMovedThisGesture = false;
          _dragStartPoint = event.localPosition;
          _primaryScrollPointer = event.pointer;

          _dragTimer?.cancel();
          _dragTimer = Timer(const Duration(milliseconds: 350), () {
            if (mounted && _pointers == 1 && !_hasMovedThisGesture) {
              _isDraggingNotifier.value = true;
              widget.connectionService.sendDrag(start: true);
              if (widget.connectionService.hapticsEnabled) {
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

        // Block single-finger cursor jumps after a multi-finger gesture until all fingers lift
        if (_isDraggingNotifier.value ||
            (_pointers == 1 && _maxPointersThisGesture == 1)) {
          widget.connectionService.sendMove(dx, dy);
        } else if (_pointers == 2) {
          _primaryScrollPointer ??= event.pointer;
          if (event.pointer != _primaryScrollPointer) return;

          final scaledDx = dx * 0.5;
          final scaledDy = dy * 0.5;

          if (_scrollDirection == 'none') {
            _scrollAccumulatedDx += scaledDx;
            _scrollAccumulatedDy += scaledDy;

            if (_scrollAccumulatedDx.abs() > 1.5 ||
                _scrollAccumulatedDy.abs() > 1.5) {
              _hasMovedThisGesture = true;
              if (_scrollAccumulatedDx.abs() >
                  _scrollAccumulatedDy.abs() * 1.2) {
                _scrollDirection = 'horizontal';
              } else {
                _scrollDirection = 'vertical';
              }
            }
          }

          if (_scrollDirection == 'horizontal') {
            widget.connectionService.sendScroll(scaledDx, 0.0);
          } else if (_scrollDirection == 'vertical') {
            widget.connectionService.sendScroll(0.0, scaledDy);
          }
        } else if (_pointers == 3) {
          _threeFingerPointer ??= event.pointer;
          if (event.pointer != _threeFingerPointer || _threeFingerTriggered) {
            return;
          }
          _threeFingerDx += dx;
          _threeFingerDy += dy;
          if (_threeFingerDx.abs() > 45.0 || _threeFingerDy.abs() > 45.0) {
            _threeFingerTriggered = true;
            _hasMovedThisGesture = true;
            if (_threeFingerDx.abs() > _threeFingerDy.abs()) {
              widget.connectionService.sendGesture(
                _threeFingerDx > 0 ? 'switch_next' : 'switch_prev',
              );
            } else {
              widget.connectionService.sendGesture(
                _threeFingerDy < 0 ? 'task_view' : 'show_desktop',
              );
            }
            if (widget.connectionService.hapticsEnabled) {
              HapticFeedback.mediumImpact();
            }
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
                  child: CustomPaint(painter: TouchpadGridPainter()),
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
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Transform.translate(
                        offset: Offset(point.dx - 50, point.dy - 50),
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
