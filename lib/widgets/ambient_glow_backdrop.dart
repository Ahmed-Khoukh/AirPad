import 'package:flutter/material.dart';

class AmbientGlowBackdrop extends StatelessWidget {
  final double cyanAlpha;
  final double purpleAlpha;
  final bool invertCorners;

  const AmbientGlowBackdrop({
    super.key,
    this.cyanAlpha = 0.12,
    this.purpleAlpha = 0.15,
    this.invertCorners = false,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: invertCorners ? null : -100,
          bottom: invertCorners ? -50 : null,
          right: invertCorners ? -50 : -100,
          child: _glowCircle(Colors.cyan.withValues(alpha: cyanAlpha), 300, 100),
        ),
        Positioned(
          top: invertCorners ? -100 : null,
          bottom: invertCorners ? null : -150,
          left: -100,
          child: _glowCircle(
            Colors.deepPurple.withValues(alpha: purpleAlpha),
            invertCorners ? 300 : 350,
            invertCorners ? 100 : 120,
          ),
        ),
      ],
    );
  }

  Widget _glowCircle(Color color, double size, double blur) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: color, blurRadius: blur)],
      ),
    );
  }
}
