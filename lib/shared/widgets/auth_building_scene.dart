import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A slowly rotating, draggable four-storey rental building illustration.
class AuthBuildingScene extends StatefulWidget {
  const AuthBuildingScene({super.key});

  @override
  State<AuthBuildingScene> createState() => _AuthBuildingSceneState();
}

class _AuthBuildingSceneState extends State<AuthBuildingScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 48),
  );
  final _manualRotation = ValueNotifier<Offset>(Offset.zero);
  late final Listenable _repaint = Listenable.merge([
    _rotation,
    _manualRotation,
  ]);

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
    _manualRotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'MÃ´ hÃ¬nh nhÃ  trá» bá»‘n táº§ng 3D. KÃ©o Ä‘á»ƒ xoay cÃ´ng trÃ¬nh.',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: GestureDetector(
            onPanUpdate: (details) {
              _manualRotation.value +=
                  Offset(details.delta.dx * 0.012, details.delta.dy * 0.006);
              _manualRotation.value = Offset(
                _manualRotation.value.dx.clamp(-1.1, 1.1),
                _manualRotation.value.dy.clamp(-0.45, 0.45),
              );
            },
            child: CustomPaint(
              painter: _BuildingPainter(
                rotation: _rotation,
                manualRotation: _manualRotation,
                repaint: _repaint,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

class _BuildingPainter extends CustomPainter {
  _BuildingPainter({
    required this.rotation,
    required this.manualRotation,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Animation<double> rotation;
  final ValueNotifier<Offset> manualRotation;

  static const _gold = Color(0xFF5EF2D0);
  static const _stone = Color(0xFF9DE9E2);
  static const _side = Color(0xFF176D7D);
  static const _glass = Color(0xFF102D49);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final center = Offset(size.width * 0.5, size.height * 0.92);
    final scale = math.min(size.width / 6.1, size.height / 6.5);
    if (scale <= 0) return;

    final haloRect = Rect.fromCenter(
      center: Offset(size.width * 0.5, size.height * 0.49),
      width: size.width * 0.86,
      height: size.height * 0.92,
    );
    canvas.drawOval(
      haloRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x3D13D9C0), Color(0x143B80FF), Color(0x0013D9C0)],
          stops: [0, 0.48, 1],
        ).createShader(haloRect),
    );

    final yaw = (rotation.value - 0.5) * 0.55 + manualRotation.value.dx;
    final tilt = -0.12 + manualRotation.value.dy;
    final projection = _Projection(center, scale, yaw, tilt);
    const bodyWidth = 4.8;
    const halfWidth = bodyWidth / 2;
    const bodyDepth = 1.9;
    const buildingHeight = 4.75;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + scale * 0.14),
        width: scale * 7.2,
        height: scale * 1.45,
      ),
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x9956F5D2), Color(0x003C4A68)],
        ).createShader(
          Rect.fromCenter(
            center: Offset(center.dx, center.dy + scale * 0.14),
            width: scale * 7.2,
            height: scale * 1.45,
          ),
        ),
    );

    final shellFaces = <_Face>[
      const _Face(
        [
          _Point(-halfWidth, 0, 0),
          _Point(halfWidth, 0, 0),
          _Point(halfWidth, buildingHeight, 0),
          _Point(-halfWidth, buildingHeight, 0),
        ],
        _stone,
      ),
      const _Face(
        [
          _Point(-halfWidth, 0, bodyDepth),
          _Point(halfWidth, 0, bodyDepth),
          _Point(halfWidth, buildingHeight, bodyDepth),
          _Point(-halfWidth, buildingHeight, bodyDepth),
        ],
        Color(0xFF164C69),
      ),
      const _Face(
        [
          _Point(halfWidth, 0, 0),
          _Point(halfWidth, buildingHeight, 0),
          _Point(halfWidth, buildingHeight, bodyDepth),
          _Point(halfWidth, 0, bodyDepth),
        ],
        _side,
      ),
      const _Face(
        [
          _Point(-halfWidth, 0, 0),
          _Point(-halfWidth, buildingHeight, 0),
          _Point(-halfWidth, buildingHeight, bodyDepth),
          _Point(-halfWidth, 0, bodyDepth),
        ],
        Color(0xFF26798A),
      ),
      const _Face(
        [
          _Point(-halfWidth, buildingHeight, 0),
          _Point(halfWidth, buildingHeight, 0),
          _Point(halfWidth, buildingHeight, bodyDepth),
          _Point(-halfWidth, buildingHeight, bodyDepth),
        ],
        Color(0xFF69CFC6),
      ),
      const _Face(
        [
          _Point(-2.52, buildingHeight, -0.08),
          _Point(2.52, buildingHeight, -0.08),
          _Point(2.52, buildingHeight + 0.22, -0.08),
          _Point(-2.52, buildingHeight + 0.22, -0.08),
        ],
        Color(0xFF47B9B5),
      ),
      const _Face(
        [
          _Point(2.52, buildingHeight, -0.08),
          _Point(2.52, buildingHeight + 0.22, -0.08),
          _Point(2.52, buildingHeight + 0.22, bodyDepth + 0.08),
          _Point(2.52, buildingHeight, bodyDepth + 0.08),
        ],
        Color(0xFF14586F),
      ),
      const _Face(
        [
          _Point(-2.52, buildingHeight, bodyDepth),
          _Point(-2.52, buildingHeight + 0.22, bodyDepth),
          _Point(-2.52, buildingHeight + 0.22, -0.08),
          _Point(-2.52, buildingHeight, -0.08),
        ],
        Color(0xFF287F8D),
      ),
      const _Face(
        [
          _Point(-2.52, buildingHeight + 0.22, -0.08),
          _Point(2.52, buildingHeight + 0.22, -0.08),
          _Point(2.52, buildingHeight + 0.22, bodyDepth + 0.08),
          _Point(-2.52, buildingHeight + 0.22, bodyDepth + 0.08),
        ],
        Color(0xFFA8F0E5),
      ),
    ];
    shellFaces.sort(
      (a, b) => projection.depthOf(b.points).compareTo(
            projection.depthOf(a.points),
          ),
    );
    for (final face in shellFaces) {
      _drawFace(canvas, projection, face.points, face.color);
    }

    _drawFacadeLines(canvas, projection, bodyHeight: buildingHeight);
    for (var floor = 0; floor < 4; floor++) {
      final floorBottom = floor * 1.15;
      if (floor > 0) {
        _drawFloorBand(canvas, projection, floorBottom, bodyWidth);
      }

      if (floor == 0) {
        _drawWindow(canvas, projection, -1.92, 0.24, 0.84, 0.72);
        _drawWindow(canvas, projection, 1.08, 0.24, 0.84, 0.72);
        _drawDoor(canvas, projection, -0.34, 0.04);
      } else {
        _drawWindow(
          canvas,
          projection,
          -2.04,
          floorBottom + 0.22,
          1.08,
          0.66,
        );
        _drawWindow(
          canvas,
          projection,
          0.96,
          floorBottom + 0.22,
          1.08,
          0.66,
        );
        _drawBalcony(canvas, projection, -2.12, floorBottom + 0.08, 1.24);
        _drawBalcony(canvas, projection, 0.88, floorBottom + 0.08, 1.24);
      }
    }

    _drawSideDetails(canvas, projection, yaw, buildingHeight, bodyDepth);
    _drawGroundDetails(canvas, projection);
    _drawRoofDetails(canvas, projection, bodyWidth, bodyDepth, buildingHeight);
  }

  void _drawFacadeLines(
    Canvas canvas,
    _Projection projection, {
    required double bodyHeight,
  }) {
    final line = Paint()
      ..color = const Color(0xFF54DCCB).withValues(alpha: 0.86)
      ..strokeWidth = 1.2;
    for (final x in [-2.27, 0.0, 2.27]) {
      canvas.drawLine(
        projection(_Point(x, 0.12, -0.035)),
        projection(_Point(x, bodyHeight - 0.14, -0.035)),
        line,
      );
    }

    _drawFace(
      canvas,
      projection,
      [
        const _Point(-0.43, 1.08, -0.055),
        const _Point(0.43, 1.08, -0.055),
        _Point(0.43, bodyHeight - 0.12, -0.055),
        _Point(-0.43, bodyHeight - 0.12, -0.055),
      ],
      const Color(0xFF153C57),
    );
    final louver = Paint()
      ..color = const Color(0xFF76F1D7).withValues(alpha: 0.74)
      ..strokeWidth = 0.8;
    for (var index = 0; index < 6; index++) {
      final x = -0.31 + index * 0.124;
      canvas.drawLine(
        projection(_Point(x, 1.16, -0.07)),
        projection(_Point(x, bodyHeight - 0.2, -0.07)),
        louver,
      );
    }

    final canopy = Paint()
      ..color = const Color(0xFF163B59)
      ..strokeWidth = 4;
    canvas.drawLine(
      projection(const _Point(-0.72, 1.02, -0.2)),
      projection(const _Point(0.72, 1.02, -0.2)),
      canopy,
    );
    for (final x in [-0.62, 0.62]) {
      canvas.drawLine(
        projection(_Point(x, 0.84, -0.2)),
        projection(_Point(x, 1.02, -0.2)),
        Paint()
          ..color = _gold
          ..strokeWidth = 1.1,
      );
    }
  }

  void _drawRoofDetails(
    Canvas canvas,
    _Projection projection,
    double width,
    double depth,
    double height,
  ) {
    final roofLevel = height + 0.22;
    final trim = Paint()
      ..color = _gold.withValues(alpha: 0.86)
      ..strokeWidth = 1.4;
    for (final x in [-width / 2 - 0.12, width / 2 + 0.12]) {
      canvas.drawLine(
        projection(_Point(x, roofLevel, -0.08)),
        projection(_Point(x, roofLevel, depth + 0.08)),
        trim,
      );
    }
    for (final z in [-0.08, depth + 0.08]) {
      canvas.drawLine(
        projection(_Point(-width / 2 - 0.12, roofLevel, z)),
        projection(_Point(width / 2 + 0.12, roofLevel, z)),
        trim,
      );
    }

    final panel = Paint()..color = const Color(0xFF102A45);
    final panelPath = Path()
      ..moveTo(projection(_Point(-0.92, roofLevel + 0.012, 0.52)).dx,
          projection(_Point(-0.92, roofLevel + 0.012, 0.52)).dy)
      ..lineTo(projection(_Point(0.92, roofLevel + 0.012, 0.52)).dx,
          projection(_Point(0.92, roofLevel + 0.012, 0.52)).dy)
      ..lineTo(projection(_Point(0.92, roofLevel + 0.012, 1.48)).dx,
          projection(_Point(0.92, roofLevel + 0.012, 1.48)).dy)
      ..lineTo(projection(_Point(-0.92, roofLevel + 0.012, 1.48)).dx,
          projection(_Point(-0.92, roofLevel + 0.012, 1.48)).dy)
      ..close();
    canvas.drawPath(panelPath, panel);
    final panelGrid = Paint()
      ..color = const Color(0xFF54BFC1).withValues(alpha: 0.75)
      ..strokeWidth = 0.65;
    for (var index = 1; index < 4; index++) {
      final x = -0.92 + index * 0.46;
      canvas.drawLine(
        projection(_Point(x, roofLevel + 0.02, 0.52)),
        projection(_Point(x, roofLevel + 0.02, 1.48)),
        panelGrid,
      );
    }
    canvas.drawLine(
      projection(_Point(-0.92, roofLevel + 0.02, 1.0)),
      projection(_Point(0.92, roofLevel + 0.02, 1.0)),
      panelGrid,
    );

    final pergola = Paint()
      ..color = const Color(0xFF1A4561)
      ..strokeWidth = 2.2;
    const pergolaLeft = -1.25;
    const pergolaRight = 1.25;
    const pergolaFront = 0.25;
    const pergolaBack = 1.65;
    final pergolaTop = roofLevel + 0.56;
    for (final x in [pergolaLeft, pergolaRight]) {
      for (final z in [pergolaFront, pergolaBack]) {
        canvas.drawLine(
          projection(_Point(x, roofLevel, z)),
          projection(_Point(x, pergolaTop, z)),
          pergola,
        );
      }
    }
    for (final z in [pergolaFront, pergolaBack]) {
      canvas.drawLine(
        projection(_Point(pergolaLeft, pergolaTop, z)),
        projection(_Point(pergolaRight, pergolaTop, z)),
        pergola,
      );
    }
    canvas.drawLine(
      projection(_Point(pergolaLeft, pergolaTop, pergolaFront)),
      projection(_Point(pergolaLeft, pergolaTop, pergolaBack)),
      pergola,
    );
    canvas.drawLine(
      projection(_Point(pergolaRight, pergolaTop, pergolaFront)),
      projection(_Point(pergolaRight, pergolaTop, pergolaBack)),
      pergola,
    );
    for (var index = 0; index < 7; index++) {
      final x = pergolaLeft + 0.18 + index * 0.36;
      canvas.drawLine(
        projection(_Point(x, pergolaTop + 0.035, pergolaFront)),
        projection(_Point(x, pergolaTop + 0.035, pergolaBack)),
        Paint()
          ..color = const Color(0xFF72DCCB)
          ..strokeWidth = 1.1,
      );
    }
  }

  void _drawFloorBand(
      Canvas canvas, _Projection projection, double y, double width) {
    _drawFace(
      canvas,
      projection,
      [
        _Point(-width / 2, y, -0.08),
        _Point(width / 2, y, -0.08),
        _Point(width / 2, y + 0.07, -0.08),
        _Point(-width / 2, y + 0.07, -0.08),
      ],
      const Color(0xFF247386),
    );
  }

  void _drawWindow(Canvas canvas, _Projection projection, double x, double y,
      double width, double height) {
    _drawFace(
      canvas,
      projection,
      [
        _Point(x - 0.055, y - 0.055, -0.025),
        _Point(x + width + 0.055, y - 0.055, -0.025),
        _Point(x + width + 0.055, y + height + 0.055, -0.025),
        _Point(x - 0.055, y + height + 0.055, -0.025),
      ],
      const Color(0xFF54C9C3),
    );
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y, -0.045),
        _Point(x + width, y, -0.045),
        _Point(x + width, y + height, -0.045),
        _Point(x, y + height, -0.045),
      ],
      _glass,
    );
    final dividerPaint = Paint()
      ..color = _gold.withValues(alpha: 0.74)
      ..strokeWidth = 1.25;
    canvas.drawLine(
      projection(_Point(x + width * 0.5, y, -0.055)),
      projection(_Point(x + width * 0.5, y + height, -0.055)),
      dividerPaint,
    );
    canvas.drawLine(
      projection(_Point(x, y + height * 0.57, -0.055)),
      projection(_Point(x + width, y + height * 0.57, -0.055)),
      dividerPaint,
    );
    final reflection = Path()
      ..moveTo(
        projection(_Point(x + width * 0.1, y + height * 0.1, -0.06)).dx,
        projection(_Point(x + width * 0.1, y + height * 0.1, -0.06)).dy,
      )
      ..lineTo(
        projection(_Point(x + width * 0.32, y + height * 0.1, -0.06)).dx,
        projection(_Point(x + width * 0.32, y + height * 0.1, -0.06)).dy,
      )
      ..lineTo(
        projection(_Point(x + width * 0.1, y + height * 0.42, -0.06)).dx,
        projection(_Point(x + width * 0.1, y + height * 0.42, -0.06)).dy,
      )
      ..close();
    canvas.drawPath(
      reflection,
      Paint()..color = const Color(0x5599C9D7),
    );
    _drawFace(
      canvas,
      projection,
      [
        _Point(x + width * 0.55, y + height * 0.62, -0.06),
        _Point(x + width * 0.92, y + height * 0.62, -0.06),
        _Point(x + width * 0.92, y + height * 0.92, -0.06),
        _Point(x + width * 0.55, y + height * 0.92, -0.06),
      ],
      const Color(0xCC78F5D4),
    );
  }

  void _drawDoor(Canvas canvas, _Projection projection, double x, double y) {
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y, -0.04),
        _Point(x + 0.48, y, -0.04),
        _Point(x + 0.48, y + 0.84, -0.04),
        _Point(x, y + 0.84, -0.04),
      ],
      const Color(0xFF123550),
    );
    canvas.drawCircle(
      projection(_Point(x + 0.39, y + 0.42, -0.05)),
      1.4,
      Paint()..color = _gold,
    );
  }

  void _drawBalcony(
      Canvas canvas, _Projection projection, double x, double y, double width) {
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y + 0.08, -0.42),
        _Point(x + width, y + 0.08, -0.42),
        _Point(x + width, y + 0.08, 0),
        _Point(x, y + 0.08, 0),
      ],
      const Color(0xFF3B9EA4),
    );
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y, -0.42),
        _Point(x + width, y, -0.42),
        _Point(x + width, y + 0.08, -0.42),
        _Point(x, y + 0.08, -0.42),
      ],
      const Color(0xFF246E82),
    );
    final rail = Paint()
      ..color = const Color(0xFF76F1D7)
      ..strokeWidth = 1.1;
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y + 0.1, -0.37),
        _Point(x + width, y + 0.1, -0.37),
        _Point(x + width, y + 0.43, -0.37),
        _Point(x, y + 0.43, -0.37),
      ],
      const Color(0x6682F6E2),
    );
    canvas.drawLine(
      projection(_Point(x, y + 0.45, -0.34)),
      projection(_Point(x + width, y + 0.45, -0.34)),
      rail,
    );
    for (var post = 0; post <= 3; post++) {
      final postX = x + width * post / 3;
      canvas.drawLine(
        projection(_Point(postX, y + 0.08, -0.34)),
        projection(_Point(postX, y + 0.45, -0.34)),
        rail,
      );
    }
    _drawPlanter(canvas, projection, x + width - 0.32, y + 0.08, -0.35);
  }

  void _drawPlanter(
    Canvas canvas,
    _Projection projection,
    double x,
    double y,
    double z,
  ) {
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y, z),
        _Point(x + 0.28, y, z),
        _Point(x + 0.28, y + 0.16, z),
        _Point(x, y + 0.16, z),
      ],
      const Color(0xFF1A596B),
    );
    _drawFace(
      canvas,
      projection,
      [
        _Point(x, y + 0.16, z),
        _Point(x + 0.28, y + 0.16, z),
        _Point(x + 0.28, y + 0.16, z + 0.16),
        _Point(x, y + 0.16, z + 0.16),
      ],
      const Color(0xFF1F826F),
    );
    for (var index = 0; index < 3; index++) {
      final leafX = x + 0.045 + index * 0.09;
      final leaf = Paint()
        ..color =
            index.isEven ? const Color(0xFF53D8A8) : const Color(0xFF39B98F)
        ..strokeWidth = 1.3;
      canvas.drawLine(
        projection(_Point(leafX, y + 0.15, z + 0.08)),
        projection(_Point(leafX - 0.035, y + 0.31, z + 0.08)),
        leaf,
      );
      canvas.drawLine(
        projection(_Point(leafX, y + 0.15, z + 0.08)),
        projection(_Point(leafX + 0.04, y + 0.27, z + 0.1)),
        leaf,
      );
    }
  }

  void _drawSideDetails(
    Canvas canvas,
    _Projection projection,
    double yaw,
    double height,
    double depth,
  ) {
    final sideX = yaw >= 0 ? 2.425 : -2.425;
    final seam = Paint()
      ..color = const Color(0xFF72DCCB).withValues(alpha: 0.65)
      ..strokeWidth = 1;
    for (var floor = 0; floor < 4; floor++) {
      final y = floor * 1.15 + 0.22;
      final windowStart = depth * 0.26;
      final windowEnd = depth * 0.72;
      _drawFace(
        canvas,
        projection,
        [
          _Point(sideX, y - 0.045, windowStart - 0.045),
          _Point(sideX, y - 0.045, windowEnd + 0.045),
          _Point(sideX, y + 0.58, windowEnd + 0.045),
          _Point(sideX, y + 0.58, windowStart - 0.045),
        ],
        const Color(0xFF53CFC2),
      );
      _drawFace(
        canvas,
        projection,
        [
          _Point(sideX, y, windowStart),
          _Point(sideX, y, windowEnd),
          _Point(sideX, y + 0.54, windowEnd),
          _Point(sideX, y + 0.54, windowStart),
        ],
        _glass,
      );
      canvas.drawLine(
        projection(_Point(sideX, y + 0.28, windowStart)),
        projection(_Point(sideX, y + 0.28, windowEnd)),
        seam,
      );
      final floorLineY = (floor + 1) * 1.15;
      if (floorLineY < height) {
        canvas.drawLine(
          projection(_Point(sideX, floorLineY, 0.08)),
          projection(_Point(sideX, floorLineY, depth - 0.08)),
          seam,
        );
      }
    }
  }

  void _drawGroundDetails(Canvas canvas, _Projection projection) {
    final path = Path()
      ..moveTo(projection(const _Point(-0.56, 0.025, -0.36)).dx,
          projection(const _Point(-0.56, 0.025, -0.36)).dy)
      ..lineTo(projection(const _Point(0.56, 0.025, -0.36)).dx,
          projection(const _Point(0.56, 0.025, -0.36)).dy)
      ..lineTo(projection(const _Point(0.88, 0.025, -1.05)).dx,
          projection(const _Point(0.88, 0.025, -1.05)).dy)
      ..lineTo(projection(const _Point(-0.88, 0.025, -1.05)).dx,
          projection(const _Point(-0.88, 0.025, -1.05)).dy)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF103A55));

    for (final x in [-2.38, 1.52]) {
      _drawFace(
        canvas,
        projection,
        [
          _Point(x, 0.02, -0.62),
          _Point(x + 0.86, 0.02, -0.62),
          _Point(x + 0.86, 0.3, -0.62),
          _Point(x, 0.3, -0.62),
        ],
        const Color(0xFF1A596B),
      );
      _drawFace(
        canvas,
        projection,
        [
          _Point(x, 0.3, -0.62),
          _Point(x + 0.86, 0.3, -0.62),
          _Point(x + 0.86, 0.3, -0.18),
          _Point(x, 0.3, -0.18),
        ],
        const Color(0xFF747C6A),
      );
      for (var index = 0; index < 5; index++) {
        final leafX = x + 0.1 + index * 0.15;
        canvas.drawLine(
          projection(_Point(leafX, 0.3, -0.4)),
          projection(
            _Point(leafX + (index.isEven ? -0.06 : 0.06), 0.62, -0.42),
          ),
          Paint()
            ..color =
                index.isEven ? const Color(0xFF93A47A) : const Color(0xFF617F69)
            ..strokeWidth = 1.7,
        );
      }
    }
  }

  void _drawFace(
      Canvas canvas, _Projection projection, List<_Point> points, Color color) {
    final path = Path()
      ..moveTo(projection(points.first).dx, projection(points.first).dy);
    for (final point in points.skip(1)) {
      path.lineTo(projection(point).dx, projection(point).dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BuildingPainter oldDelegate) =>
      oldDelegate.rotation != rotation ||
      oldDelegate.manualRotation != manualRotation;
}

class _Projection {
  const _Projection(this.center, this.scale, this.yaw, this.tilt);

  final Offset center;
  final double scale;
  final double yaw;
  final double tilt;

  double depthOf(List<_Point> points) {
    var depth = 0.0;
    for (final point in points) {
      final horizontalDepth =
          -point.x * math.sin(yaw) + point.z * math.cos(yaw);
      depth += point.y * math.sin(tilt) + horizontalDepth * math.cos(tilt);
    }
    return depth / points.length;
  }

  Offset call(_Point point) {
    final x = point.x * math.cos(yaw) + point.z * math.sin(yaw);
    final horizontalDepth = -point.x * math.sin(yaw) + point.z * math.cos(yaw);
    final depth = point.y * math.sin(tilt) + horizontalDepth * math.cos(tilt);
    final y = point.y * math.cos(tilt) - horizontalDepth * math.sin(tilt);
    final perspective = 12 / (12 + depth);
    return center + Offset(x, -y) * scale * perspective;
  }
}

class _Face {
  const _Face(this.points, this.color);

  final List<_Point> points;
  final Color color;
}

class _Point {
  const _Point(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;
}

