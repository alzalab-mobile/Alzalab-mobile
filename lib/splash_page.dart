import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'logo_data.dart';

final Uint8List _splashLogo = base64Decode(logoBase64);

/// الشعار مع حلقة ذهبية متحركة تدور حوله أثناء الانتظار.
class LogoSpinner extends StatefulWidget {
  final double size; // قطر الشعار
  const LogoSpinner({super.key, this.size = 120});

  @override
  State<LogoSpinner> createState() => _LogoSpinnerState();
}

class _LogoSpinnerState extends State<LogoSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1300))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ring = widget.size + 26;
    return SizedBox(
      width: ring,
      height: ring,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Transform.rotate(
              angle: _c.value * 2 * math.pi,
              child: CustomPaint(size: Size(ring, ring), painter: _RingPainter()),
            ),
          ),
          Image.memory(_splashLogo,
              width: widget.size,
              height: widget.size,
              fit: BoxFit.contain,
              gaplessPlayback: true),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const w = 5.0;
    final rect = Rect.fromLTWH(w / 2, w / 2, size.width - w, size.height - w);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [Color(0x00D4AF37), Color(0xFFD4AF37)],
        stops: [0.0, 1.0],
      ).createShader(rect);
    canvas.drawArc(rect, 0, 2 * math.pi * 0.78, false, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// شاشة الإقلاع: نفس شعار الإقلاع الأصلي (خلفية بيضاء) والحلقة الذهبية تدور.
class AppSplash extends StatelessWidget {
  const AppSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.white,
      child: Center(child: LogoSpinner(size: 120)),
    );
  }
}
