import 'dart:math' as math;

import 'package:flutter/material.dart';

/// QIRI mascot face used by the onboarding and authentication screens.
/// Matches the Design Studio V2 mascot (soft blue tile, navy face, glowing
/// eyes and a small smile).
class QiriFace extends StatelessWidget {
  /// Outer tile size in logical pixels. The design uses 113 (hero), 51
  /// (inline) and 38 (compact).
  final double size;
  const QiriFace({super.key, this.size = 51});

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.31;
    final faceWidth = size * 0.70;
    final faceHeight = size * 0.50;
    final eyeWidth = size * 0.097;
    final eyeHeight = size * 0.17;
    final eyeGap = size * 0.137;
    final border = math.max(1.4, size * 0.039);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: [0, .65, 1],
          colors: [Color(0xFFF7FFFF), Color(0xFFD8EBFF), Color(0xFFC2DDFF)],
        ),
        border: Border.all(color: Colors.white, width: border),
        boxShadow: [
          BoxShadow(
            color: const Color(0x2B2353B5),
            blurRadius: size * 0.29,
            offset: Offset(0, size * 0.098),
          ),
        ],
      ),
      child: Center(
        child: SizedBox(
          width: faceWidth,
          height: faceHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF1F3A83),
                  borderRadius: BorderRadius.circular(size * 0.20),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _eye(eyeWidth, eyeHeight),
                  SizedBox(width: eyeGap),
                  _eye(eyeWidth, eyeHeight),
                ],
              ),
              Positioned(
                bottom: size * 0.078,
                child: CustomPaint(
                  size: Size(size * 0.14, size * 0.075),
                  painter: _SmilePainter(strokeWidth: math.max(1.4, size * 0.033)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _eye(double width, double height) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFF8CE6FF),
          borderRadius: BorderRadius.circular(width),
          boxShadow: [
            BoxShadow(
              color: const Color(0x7787E9FF),
              blurRadius: width * 1.2,
            ),
          ],
        ),
      );
}

class _SmilePainter extends CustomPainter {
  final double strokeWidth;
  const _SmilePainter({required this.strokeWidth});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFA0E9FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(strokeWidth / 2, -size.height * 0.55,
          size.width - strokeWidth, size.height * 1.55),
      math.pi * 0.18,
      math.pi * 0.64,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _SmilePainter oldDelegate) =>
      oldDelegate.strokeWidth != strokeWidth;
}
