import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A quiet, looping square tunnel for the authentication backdrop.
class AuthTunnelScene extends StatefulWidget {
  const AuthTunnelScene({super.key});

  @override
  State<AuthTunnelScene> createState() => _AuthTunnelSceneState();
}

class _AuthTunnelSceneState extends State<AuthTunnelScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _flight.stop();
    } else if (!_flight.isAnimating) {
      _flight.repeat();
    }
  }

  @override
  void dispose() {
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          painter: _TunnelPainter(_flight),
          child: const SizedBox.expand(),
        ),
      );
}

class _TunnelPainter extends CustomPainter {
  _TunnelPainter(this.flight) : super(repaint: flight);

  final Animation<double> flight;
  static const _cyan = Color(0xFF12CCEE);
  static const _pink = Color(0xFFFF3CE0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final vp = Offset(size.width * 0.5, size.height * 0.47);
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xFF03050C));

    final shortest = math.min(size.width, size.height).toDouble();
    final phase = flight.value * 8;
    final slice = (phase % 1).toDouble() * 0.78;
    final frames = <double>[];
    for (var index = 0; index <= 9; index++) {
      final distance = 0.38 + index * 0.78 + slice;
      final radius = shortest * 1.18 / (distance + 1.4);
      frames.add(radius);
    }

    // Draw the farthest panels first so the near tunnel lips stay crisp.
    for (var index = frames.length - 2; index >= 0; index--) {
      final far = frames[index + 1];
      final near = frames[index];
      final band = (phase.floor() + index) % 8;
      final outer = near;
      final inner = far;
      const lateralCount = 5;
      for (var cell = 0; cell < lateralCount; cell++) {
        final a = -1 + 2 * cell / lateralCount;
        final b = -1 + 2 * (cell + 1) / lateralCount;
        final seed = _hash(band.toInt(), cell);
        final landmark =
            band.round() == 2 && cell == 1 || band.round() == 5 && cell == 3;
        final base = landmark
            ? (cell.isEven ? _pink : _cyan)
            : ((band.round() + cell).isEven ? _cyan : _pink);
        final reliefLevel = (seed * 4).floor();
        final isLit = landmark || reliefLevel == 3;
        final fill = Paint()
          ..color = isLit
              ? base.withValues(alpha: landmark ? 0.18 : 0.07 + seed * 0.08)
              : const Color(0xFF09111D).withValues(alpha: 0.83);

        _quad(
            canvas,
            [
              Offset(vp.dx + a * outer, vp.dy - outer),
              Offset(vp.dx + b * outer, vp.dy - outer),
              Offset(vp.dx + b * inner, vp.dy - inner),
              Offset(vp.dx + a * inner, vp.dy - inner),
            ],
            fill);
        _quad(
            canvas,
            [
              Offset(vp.dx + b * outer, vp.dy + outer),
              Offset(vp.dx + a * outer, vp.dy + outer),
              Offset(vp.dx + a * inner, vp.dy + inner),
              Offset(vp.dx + b * inner, vp.dy + inner),
            ],
            fill);
        _quad(
            canvas,
            [
              Offset(vp.dx - outer, vp.dy + a * outer),
              Offset(vp.dx - outer, vp.dy + b * outer),
              Offset(vp.dx - inner, vp.dy + b * inner),
              Offset(vp.dx - inner, vp.dy + a * inner),
            ],
            fill);
        _quad(
            canvas,
            [
              Offset(vp.dx + outer, vp.dy + b * outer),
              Offset(vp.dx + outer, vp.dy + a * outer),
              Offset(vp.dx + inner, vp.dy + a * inner),
              Offset(vp.dx + inner, vp.dy + b * inner),
            ],
            fill);

        if (isLit) {
          final glow = Paint()
            ..color = base.withValues(alpha: landmark ? 0.34 : 0.13)
            ..style = PaintingStyle.stroke
            ..strokeWidth = landmark ? 2.0 : 1.0
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
          canvas.drawLine(
            Offset(vp.dx + a * outer, vp.dy - outer),
            Offset(vp.dx + b * outer, vp.dy - outer),
            glow,
          );
        }
      }
      final seam = Paint()
        ..color = const Color(0x40799BB6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      canvas.drawRect(
        Rect.fromCenter(center: vp, width: outer * 2, height: outer * 2),
        seam,
      );
    }

    final fog = Rect.fromCenter(
      center: vp,
      width: shortest * 0.7,
      height: shortest * 0.7,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(
            (vp.dx / size.width) * 2 - 1,
            (vp.dy / size.height) * 2 - 1,
          ),
          radius: 0.82,
          colors: const [Color(0x00050A14), Color(0xB803050C)],
          stops: const [0.08, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.drawCircle(
      vp,
      fog.width * 0.12,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x1B12CCEE), Color(0x0012CCEE)],
        ).createShader(fog),
    );
  }

  void _quad(Canvas canvas, List<Offset> points, Paint paint) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  double _hash(int row, int column) {
    final value = math.sin(row * 127.1 + column * 311.7) * 43758.5453;
    return value - value.floorToDouble();
  }

  @override
  bool shouldRepaint(covariant _TunnelPainter oldDelegate) =>
      oldDelegate.flight != flight;
}
