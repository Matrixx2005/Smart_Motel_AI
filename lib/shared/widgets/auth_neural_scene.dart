import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A projected, depth-sorted 3D network, drawn directly on the Flutter canvas.
class AuthNeuralScene extends StatefulWidget {
  const AuthNeuralScene({super.key});

  @override
  State<AuthNeuralScene> createState() => _AuthNeuralSceneState();
}

class _AuthNeuralSceneState extends State<AuthNeuralScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 32),
  );
  final _pointer = ValueNotifier<Offset>(Offset.zero);
  late final Listenable _repaint = Listenable.merge([_rotation, _pointer]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)) {
      _rotation.stop();
    } else if (!_rotation.isAnimating) {
      _rotation.repeat();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    _pointer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: LayoutBuilder(
            builder: (context, constraints) => MouseRegion(
                  onHover: reducedMotion
                      ? null
                      : (event) {
                          _pointer.value = Offset(
                            event.localPosition.dx / constraints.maxWidth - 0.5,
                            event.localPosition.dy / constraints.maxHeight -
                                0.5,
                          );
                        },
                  onExit: (_) => _pointer.value = Offset.zero,
                  child: CustomPaint(
                    painter: _NeuralPainter(
                        rotation: _rotation,
                        pointer: _pointer,
                        repaint: _repaint),
                    size: Size.infinite,
                  ),
                )),
      ),
    );
  }
}

class _NeuralPainter extends CustomPainter {
  _NeuralPainter(
      {required this.rotation,
      required this.pointer,
      required Listenable repaint})
      : super(repaint: repaint);

  final Animation<double> rotation;
  final ValueNotifier<Offset> pointer;
  static const cyan = Color(0xFF75DFED);
  static const violet = Color(0xFFA79AFF);
  static final _nodes = List.generate(110, (index) {
    final y = 1 - (index / 109) * 2;
    final ring = math.sqrt(1 - y * y);
    final angle = index * math.pi * (3 - math.sqrt(5));
    return (x: math.cos(angle) * ring, y: y, z: math.sin(angle) * ring);
  });
  static final _edges = <(int, int)>[
    for (var i = 0; i < _nodes.length; i++)
      for (var j = i + 1; j < _nodes.length; j++)
        if (_distanceSquared(_nodes[i], _nodes[j]) < 0.16) (i, j),
  ];

  static double _distanceSquared(
      ({double x, double y, double z}) a, ({double x, double y, double z}) b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    final dz = a.z - b.z;
    return dx * dx + dy * dy + dz * dz;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width * 0.34, size.height * 0.39);
    if (radius <= 0) return;
    final phase = rotation.value * math.pi * 2;
    final yaw = phase + pointer.value.dx * 0.5;
    final tilt = -0.22 + pointer.value.dy * 0.3;

    canvas.drawCircle(
        center,
        radius * 1.5,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFF6257D6).withValues(alpha: 0.24),
            const Color(0x006257D6),
          ]).createShader(
              Rect.fromCircle(center: center, radius: radius * 1.5)));

    final projected = _nodes.map((node) {
      final x = node.x * math.cos(yaw) + node.z * math.sin(yaw);
      final z = -node.x * math.sin(yaw) + node.z * math.cos(yaw);
      final y = node.y * math.cos(tilt) - z * math.sin(tilt);
      final depth = node.y * math.sin(tilt) + z * math.cos(tilt);
      final perspective = 3.4 / (3.4 - depth);
      return (
        position: center + Offset(x, y) * radius * perspective,
        depth: depth
      );
    }).toList();

    // Back edges remain dim so the front reads as a volume.
    final edgePaint = Paint()..strokeWidth = 0.75;
    for (final (start, end) in _edges) {
      final a = projected[start];
      final b = projected[end];
      final depth = (a.depth + b.depth + 2) / 4;
      edgePaint.color = Color.lerp(violet, cyan, depth)!
          .withValues(alpha: 0.07 + depth * 0.39);
      canvas.drawLine(a.position, b.position, edgePaint);
    }

    final sorted = [...projected]..sort((a, b) => a.depth.compareTo(b.depth));
    for (final node in sorted) {
      final depth = (node.depth + 1) / 2;
      final color = Color.lerp(violet, cyan, depth)!;
      final dotRadius = 1 + depth * 1.8;
      canvas.drawCircle(node.position, dotRadius * 3,
          Paint()..color = color.withValues(alpha: depth * 0.08));
      canvas.drawCircle(node.position, dotRadius,
          Paint()..color = color.withValues(alpha: 0.2 + depth * 0.8));
    }

    // Tilted orbital paths carry a point around the network.
    for (var orbit = 0; orbit < 2; orbit++) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(orbit == 0 ? -0.42 : 0.5);
      final orbitRect = Rect.fromCenter(
          center: Offset.zero,
          width: radius * 3.05,
          height: radius * (orbit == 0 ? 0.88 : 1.15));
      canvas.drawOval(
          orbitRect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8
            ..color = (orbit == 0 ? cyan : violet).withValues(alpha: 0.22));
      final angle = phase * (orbit == 0 ? 1 : -1) + orbit * 2.4;
      final point = Offset(math.cos(angle) * orbitRect.width / 2,
          math.sin(angle) * orbitRect.height / 2);
      canvas.drawCircle(point, 4, Paint()..color = orbit == 0 ? cyan : violet);
      canvas.drawCircle(
          point,
          9,
          Paint()
            ..color = (orbit == 0 ? cyan : violet).withValues(alpha: 0.12));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_NeuralPainter oldDelegate) =>
      oldDelegate.rotation != rotation || oldDelegate.pointer != pointer;
}
