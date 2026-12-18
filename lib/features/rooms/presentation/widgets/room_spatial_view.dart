import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/status_chip.dart';
import '../../domain/room.dart';

/// Schematic blocks derived from real rooms and recorded floors.
/// Block positions and sizes are illustrative, since rooms have no coordinates.
class RoomSpatialView extends StatefulWidget {
  const RoomSpatialView({
    super.key,
    required this.rooms,
    this.initialRoomId,
    this.onOpen,
    this.onEdit,
    this.onPhotos,
    this.detailsBuilder,
    this.compact = false,
  });

  final List<Room> rooms;
  final String? initialRoomId;
  final ValueChanged<Room>? onOpen;
  final ValueChanged<Room>? onEdit;
  final ValueChanged<Room>? onPhotos;

  /// Extra live details (payment, occupants...) shown under the rent of the
  /// selected room. Kept as a slot so this view stays free of data access.
  final Widget Function(BuildContext context, Room room)? detailsBuilder;
  final bool compact;

  @override
  State<RoomSpatialView> createState() => _RoomSpatialViewState();
}

class _RoomSpatialViewState extends State<RoomSpatialView> {
  final _camera = ValueNotifier<_Camera>(const _Camera());
  String _floor = 'all';
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialRoomId;
  }

  @override
  void didUpdateWidget(RoomSpatialView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialRoomId != oldWidget.initialRoomId) {
      _selectedId = widget.initialRoomId;
      _floor = 'all';
    }
    if (!widget.rooms.any((room) => _floorKey(room) == _floor)) _floor = 'all';
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  String _floorKey(Room room) => room.floor?.toString() ?? 'unknown';

  void _rotate(double amount) {
    _camera.value = _camera.value.copyWith(yaw: _camera.value.yaw + amount);
  }

  void _zoom(double amount) {
    _camera.value = _camera.value.copyWith(
      zoom: (_camera.value.zoom + amount).clamp(.7, 1.5),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rooms.isEmpty) return const SizedBox.shrink();
    final floors = widget.rooms.map((room) => room.floor).toSet().toList()
      ..sort((a, b) {
        if (a == null) return b == null ? 0 : 1;
        if (b == null) return -1;
        return a.compareTo(b);
      });
    final visible = widget.rooms
        .where((room) => _floor == 'all' || _floorKey(room) == _floor)
        .toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    final selected =
        visible.where((room) => room.id == _selectedId).firstOrNull ??
            visible.firstOrNull;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(builder: (context, box) {
          final sideBySide = box.maxWidth >= 740;
          final painter = _RoomScenePainter(
            colors: context.colors,
            rooms: visible,
            selectedId: selected?.id,
            camera: _camera,
          );
          final scene = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: math.min(260, box.maxWidth),
                    child: Row(children: [
                      Icon(AppIcons.viewInAr, color: context.colors.lavender),
                      const SizedBox(width: 8),
                      const Expanded(
                          child: Text('Không gian phòng 3D',
                              style: TextStyle(fontWeight: FontWeight.w600))),
                    ]),
                  ),
                  SizedBox(
                    width: 164,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(_floor),
                      initialValue: _floor,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Tầng',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      items: [
                        const DropdownMenuItem(
                            value: 'all', child: Text('Tất cả tầng')),
                        for (final floor in floors)
                          DropdownMenuItem(
                            value: floor?.toString() ?? 'unknown',
                            child: Text(floor == null
                                ? 'Chưa ghi tầng'
                                : 'Tầng $floor'),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _floor = value ?? 'all'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('Sơ đồ khối theo tầng, vị trí và kích thước minh họa.',
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 11)),
              SizedBox(
                height: widget.compact ? 270 : 330,
                width: double.infinity,
                child: RepaintBoundary(
                  child: Semantics(
                    image: true,
                    label:
                        'Sơ đồ ${visible.length} phòng. Chọn tầng và phòng bằng các ô chọn hoặc bấm vào khối phòng.',
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: GestureDetector(
                        onHorizontalDragUpdate: (event) =>
                            _rotate(event.delta.dx * .009),
                        onTapUp: (event) {
                          final id = painter.roomAt(event.localPosition);
                          if (id != null) setState(() => _selectedId = id);
                        },
                        child: CustomPaint(
                            key: const ValueKey('room-spatial-canvas'),
                            painter: painter,
                            size: Size.infinite),
                      ),
                    ),
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final status in RoomStatus.values)
                    StatusChip(
                        label: status.label, color: _statusColor(status)),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 4,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                      tooltip: 'Xoay trái',
                      onPressed: () => _rotate(-.25),
                      icon: const Icon(AppIcons.rotateLeft)),
                  IconButton(
                      tooltip: 'Xoay phải',
                      onPressed: () => _rotate(.25),
                      icon: const Icon(AppIcons.rotateRight)),
                  IconButton(
                      tooltip: 'Phóng to',
                      onPressed: () => _zoom(.1),
                      icon: const Icon(AppIcons.zoomIn)),
                  IconButton(
                      tooltip: 'Thu nhỏ',
                      onPressed: () => _zoom(-.1),
                      icon: const Icon(AppIcons.zoomOut)),
                  IconButton(
                      tooltip: 'Đặt lại góc nhìn',
                      onPressed: () => _camera.value = const _Camera(),
                      icon: const Icon(AppIcons.restartAlt)),
                  if (selected != null)
                    SizedBox(
                      width: math.min(200, box.maxWidth),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('room-${selected.id}'),
                        initialValue: selected.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Chọn phòng', isDense: true),
                        items: [
                          for (final room in visible)
                            DropdownMenuItem(
                                value: room.id, child: Text(room.code)),
                        ],
                        onChanged: (value) =>
                            setState(() => _selectedId = value),
                      ),
                    ),
                ],
              ),
            ],
          );
          final details = selected == null
              ? const SizedBox.shrink()
              : _SpatialRoomDetails(
                  room: selected,
                  onOpen: widget.onOpen,
                  onEdit: widget.onEdit,
                  onPhotos: widget.onPhotos,
                  extra: widget.detailsBuilder?.call(context, selected),
                );
          if (sideBySide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: scene),
              const SizedBox(width: 24),
              SizedBox(width: 248, child: details),
            ]);
          }
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                scene,
                const SizedBox(height: 20),
                const Divider(),
                const SizedBox(height: 16),
                details,
              ]);
        }),
      ),
    );
  }
}

AppSemanticColor _statusColor(RoomStatus status) => switch (status) {
      RoomStatus.available => AppSemanticColor.success,
      RoomStatus.occupied => AppSemanticColor.info,
      RoomStatus.maintenance => AppSemanticColor.warning,
    };

class _SpatialRoomDetails extends StatelessWidget {
  const _SpatialRoomDetails(
      {required this.room,
      this.onOpen,
      this.onEdit,
      this.onPhotos,
      this.extra});

  final Room room;
  final Widget? extra;
  final ValueChanged<Room>? onOpen, onEdit, onPhotos;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('PHÒNG ĐANG CHỌN',
              style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 10,
                  letterSpacing: 1.2)),
          const SizedBox(height: 14),
          Text(room.code, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          StatusChip(
              label: room.status.label, color: _statusColor(room.status)),
          const SizedBox(height: 18),
          Text(room.floor == null ? 'Chưa ghi tầng' : 'Tầng ${room.floor}',
              style: TextStyle(color: context.colors.textSecondary)),
          const SizedBox(height: 7),
          Text(
              room.areaM2 == null
                  ? 'Chưa ghi diện tích'
                  : 'Diện tích ${room.areaM2!.toStringAsFixed(1)} m²',
              style: TextStyle(color: context.colors.textSecondary)),
          const SizedBox(height: 20),
          Text(formatCurrency(room.baseRent),
              style:
                  const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          Text('/ tháng',
              style:
                  TextStyle(color: context.colors.textSecondary, fontSize: 12)),
          if (extra != null) ...[
            const SizedBox(height: 8),
            extra!,
          ],
          if (room.amenities.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(room.amenities.join(' · '),
                style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 12,
                    height: 1.7)),
          ],
          const SizedBox(height: 18),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (onOpen != null)
              FilledButton.icon(
                  onPressed: () => onOpen!(room),
                  icon: const Icon(AppIcons.northEast, size: 17),
                  label: const Text('Mở phòng')),
            if (onPhotos != null)
              OutlinedButton.icon(
                  onPressed: () => onPhotos!(room),
                  icon: const Icon(AppIcons.photoLibrary, size: 17),
                  label: const Text('Ảnh phòng')),
            if (onEdit != null)
              OutlinedButton.icon(
                  onPressed: () => onEdit!(room),
                  icon: const Icon(AppIcons.edit, size: 17),
                  label: const Text('Sửa phòng')),
          ]),
        ]),
      );
}

class _Camera {
  const _Camera({this.yaw = -.65, this.zoom = 1});
  final double yaw, zoom;

  _Camera copyWith({double? yaw, double? zoom}) =>
      _Camera(yaw: yaw ?? this.yaw, zoom: zoom ?? this.zoom);
}

typedef _Point3 = ({double x, double y, double z});
typedef _Projected = ({Offset position, double depth});

class _Face {
  const _Face(
      {required this.path,
      required this.depth,
      required this.room,
      required this.top,
      required this.center});
  final Path path;
  final double depth;
  final Room room;
  final bool top;
  final Offset center;
}

class _RoomScenePainter extends CustomPainter {
  _RoomScenePainter(
      {required this.rooms,
      required this.selectedId,
      required this.camera,
      required this.colors})
      : super(repaint: camera);

  final List<Room> rooms;
  final String? selectedId;
  final ValueNotifier<_Camera> camera;
  final AppPalette colors;
  List<_Face> _faces = [];

  String? roomAt(Offset position) {
    for (final face in _faces.reversed) {
      if (face.path.contains(position)) return face.room.id;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (rooms.isEmpty || size.isEmpty) {
      _faces = [];
      return;
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final floors = rooms.map((room) => room.floor).toSet().toList()
      ..sort((a, b) {
        if (a == null) return b == null ? 0 : 1;
        if (b == null) return -1;
        return a.compareTo(b);
      });
    final corners = <({Room room, List<_Point3> points})>[];
    for (var level = 0; level < floors.length; level++) {
      final group = rooms.where((room) => room.floor == floors[level]).toList();
      final columns = math.min(8, math.sqrt(group.length * 1.6).ceil());
      final rows = (group.length / columns).ceil();
      for (var index = 0; index < group.length; index++) {
        final x = (index % columns - columns / 2) * 92.0;
        final z = (index ~/ columns - rows / 2) * 84.0;
        final y = level * 96.0;
        corners.add((
          room: group[index],
          points: [
            (x: x, y: y, z: z),
            (x: x + 80, y: y, z: z),
            (x: x + 80, y: y, z: z + 70),
            (x: x, y: y, z: z + 70),
            (x: x, y: y + 20, z: z),
            (x: x + 80, y: y + 20, z: z),
            (x: x + 80, y: y + 20, z: z + 70),
            (x: x, y: y + 20, z: z + 70),
          ]
        ));
      }
    }

    _Projected project(_Point3 point) {
      final yaw = camera.value.yaw;
      final x = point.x * math.cos(yaw) - point.z * math.sin(yaw);
      final z = point.x * math.sin(yaw) + point.z * math.cos(yaw);
      return (
        position: Offset(x, -point.y * .84 + z * .54),
        depth: z * .84 + point.y * .54
      );
    }

    final projected = corners
        .map((block) =>
            (room: block.room, points: block.points.map(project).toList()))
        .toList();
    final all = projected
        .expand((block) => block.points)
        .map((point) => point.position);
    var bounds = Rect.fromPoints(all.first, all.first);
    for (final point in all) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    final scale = math.min((size.width - 40) / math.max(1, bounds.width),
            (size.height - 44) / math.max(1, bounds.height)) *
        camera.value.zoom;
    Offset screen(Offset point) =>
        (point - bounds.center) * scale + size.center(Offset.zero);
    final faces = <_Face>[];
    for (final block in projected) {
      const indices = [
        [0, 1, 5, 4],
        [1, 2, 6, 5],
        [2, 3, 7, 6],
        [3, 0, 4, 7],
        [4, 5, 6, 7]
      ];
      for (var index = 0; index < indices.length; index++) {
        final points = indices[index].map((i) => block.points[i]).toList();
        final path = Path()
          ..addPolygon(points.map((p) => screen(p.position)).toList(), true);
        final center = points.fold(
            Offset.zero, (sum, point) => sum + screen(point.position) / 4);
        faces.add(_Face(
            path: path,
            room: block.room,
            top: index == 4,
            center: center,
            depth: points.fold(0.0, (sum, point) => sum + point.depth) / 4));
      }
    }
    faces.sort((a, b) => a.depth.compareTo(b.depth));
    _faces = faces;

    final glow = Paint()
      ..shader =
          const RadialGradient(colors: [Color(0x193D83C2), Color(0x003D83C2)])
              .createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);

    for (final face in faces) {
      final selected = face.room.id == selectedId;
      final color =
          _statusColor(face.room.status).withPalette(colors).foreground;
      canvas.drawPath(face.path,
          Paint()..color = color.withValues(alpha: face.top ? .62 : .22));
      canvas.drawPath(
          face.path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = selected ? 2 : .8
            ..color = selected ? colors.lavender : color.withValues(alpha: .5));
      if (face.top && scale * 80 > 38) {
        final label = TextPainter(
          text: TextSpan(
              text: face.room.code,
              style: TextStyle(
                color: colors.isDark ? colors.onPrimary : colors.textPrimary,
                fontFamily: AppTheme.fontFamily,
                fontSize: (scale * 13).clamp(10.0, 13.0),
                fontWeight: FontWeight.w600,
              )),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: math.max(20, scale * 65));
        label.paint(
            canvas, face.center - Offset(label.width / 2, label.height / 2));
        label.dispose();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoomScenePainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.rooms != rooms ||
      oldDelegate.selectedId != selectedId ||
      oldDelegate.camera != camera;
}
