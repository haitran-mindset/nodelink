import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Decorative signal rings. Motion only runs during a real user-started session.
class ConnectionVisual extends StatefulWidget {
  const ConnectionVisual({
    super.key,
    this.active = false,
    this.icon = Icons.bluetooth_rounded,
    this.size = 170,
    this.onDark = false,
  });

  final bool active;
  final IconData icon;
  final double size;
  final bool onDark;

  @override
  State<ConnectionVisual> createState() => _ConnectionVisualState();
}

class _ConnectionVisualState extends State<ConnectionVisual>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(ConnectionVisual oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = widget.onDark ? const Color(0xFFB8C8FF) : colors.primary;

    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, child) => CustomPaint(
            painter: _SignalPainter(color, _controller.value, widget.active),
            child: child,
          ),
          child: Center(
            child: Container(
              width: widget.size * 0.36,
              height: widget.size * 0.36,
              decoration: BoxDecoration(
                color: widget.onDark
                    ? const Color(0xFF334978)
                    : colors.primaryContainer,
                borderRadius: BorderRadius.circular(widget.size * 0.12),
                border: Border.all(color: color.withValues(alpha: 0.3)),
              ),
              child: Icon(widget.icon, color: color, size: widget.size * 0.2),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignalPainter extends CustomPainter {
  _SignalPainter(this.color, this.progress, this.active);

  final Color color;
  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final fraction in [0.28, 0.39, 0.49]) {
      paint.color = color.withValues(alpha: 0.18);
      canvas.drawCircle(center, size.width * fraction, paint);
    }

    final angle = (active ? progress * 2 * math.pi : -0.65);
    final radius = size.width * 0.39;
    final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawCircle(point, 8, Paint()..color = color.withValues(alpha: 0.15));
    canvas.drawCircle(point, 3.5, Paint()..color = color);

    if (active) {
      paint
        ..color = color.withValues(alpha: 0.65)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: size.width * 0.49),
        angle - 0.6,
        0.6,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SignalPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.progress != progress ||
      oldDelegate.active != active;
}
