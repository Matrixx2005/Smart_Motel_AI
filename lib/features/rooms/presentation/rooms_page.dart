import '../../../core/utils/money_input.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../application/room_providers.dart';
import '../domain/room.dart';
import '../domain/room_filter.dart';
import 'widgets/amenities_field.dart';
import 'widgets/room_photos_dialog.dart';
import 'widgets/room_spatial_view.dart';
import 'widgets/room_status_summary.dart';
import '../../../shared/widgets/workspace_motion.dart';

enum _RoomView { spatial, cards, table }

/// Trang quản lý phòng: tìm kiếm/lọc + danh sách (ảnh đại diện, tiện
/// nghi) + thêm (1 phòng hoặc hàng loạt) + sửa + xóa + quản lý ảnh.
/// Toàn bộ thao tác đọc/ghi bảng `rooms`/`room_photos` thật qua
/// Supabase.
class RoomsPage extends ConsumerStatefulWidget {
  const RoomsPage({super.key, this.initialRoomId});

  final String? initialRoomId;

  @override
  ConsumerState<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends ConsumerState<RoomsPage> {
  final _queryController = TextEditingController();
  String _query = '';
  _RoomView _view = _RoomView.spatial;
  RoomStatus? _statusFilter;
  String? _amenityFilter;

  @override
  void didUpdateWidget(RoomsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialRoomId != null &&
        widget.initialRoomId != oldWidget.initialRoomId) {
      _view = _RoomView.spatial;
      _query = '';
      _queryController.clear();
      _statusFilter = null;
      _amenityFilter = null;
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Quản lý phòng')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi thêm phòng.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/dashboard'),
                  child: const Text('Quay lại Tổng quan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final roomsAsync = ref.watch(roomsProvider);
    final canManage = ref.watch(canManageProvider);

    return Scaffold(
      appBar: WorkspaceAppBar(
        title: const Text('Quản lý phòng'),
        actions: canManage
            ? [
                FilledButton.icon(
                    onPressed: () =>
                        _showRoomFormDialog(context, propertyId: property.id),
                    icon: const Icon(AppIcons.add, size: 18),
                    label: const Text('Thêm phòng')),
                IconButton(
                    tooltip: 'Thêm hàng loạt',
                    onPressed: () =>
                        _showBulkAddDialog(context, propertyId: property.id),
                    icon: const Icon(AppIcons.libraryAdd, size: 20)),
              ]
            : null,
      ),
      body: roomsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Text(userErrorMessage(error)),
        ),
        data: (rooms) {
          if (rooms.isEmpty) {
            return EmptyState(
              icon: AppIcons.meetingRoom,
              title: 'Chưa có phòng nào',
              message: canManage
                  ? 'Bấm "Thêm phòng" hoặc "Thêm hàng loạt" để bắt đầu.'
                  : 'Chủ nhà trọ chưa thêm phòng nào.',
              actionLabel: canManage ? 'Thêm phòng' : null,
              onAction: canManage
                  ? () => _showRoomFormDialog(context, propertyId: property.id)
                  : null,
            );
          }

          final filtered = filterRooms(
            rooms,
            query: _query,
            status: _statusFilter,
            amenity: _amenityFilter,
          );

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: _FilterBar(
                  queryController: _queryController,
                  query: _query,
                  status: _statusFilter,
                  amenity: _amenityFilter,
                  onQueryChanged: (v) => setState(() => _query = v),
                  onStatusChanged: (v) => setState(() => _statusFilter = v),
                  onAmenityChanged: (v) => setState(() => _amenityFilter = v),
                ),
              ),
              Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 16, 0),
                  child: Row(children: [
                    Text('${filtered.length} phòng',
                        style: TextStyle(
                            fontSize: 12, color: context.colors.textSecondary)),
                    const Spacer(),
                    IconButton(
                        tooltip: 'Xem sơ đồ 3D',
                        isSelected: _view == _RoomView.spatial,
                        onPressed: () =>
                            setState(() => _view = _RoomView.spatial),
                        icon: const Icon(AppIcons.viewInAr, size: 20)),
                    IconButton(
                        tooltip: 'Xem dạng thẻ',
                        isSelected: _view == _RoomView.cards,
                        onPressed: () =>
                            setState(() => _view = _RoomView.cards),
                        icon: const Icon(AppIcons.gridView, size: 18)),
                    IconButton(
                        tooltip: 'Xem dạng bảng',
                        isSelected: _view == _RoomView.table,
                        onPressed: () =>
                            setState(() => _view = _RoomView.table),
                        icon: const Icon(AppIcons.viewList, size: 20)),
                  ])),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyState(
                        icon: AppIcons.searchOff,
                        title: 'Không có phòng nào khớp bộ lọc',
                        message:
                            'Thử đổi từ khóa hoặc xóa bớt bộ lọc đang chọn.',
                      )
                    : _view == _RoomView.spatial
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                            child: RoomSpatialView(
                              rooms: filtered,
                              initialRoomId: widget.initialRoomId,
                              onOpen: (room) => context.go('/rooms/${room.id}'),
                              detailsBuilder: (context, room) =>
                                  RoomStatusSummary(roomId: room.id),
                              onPhotos: (room) =>
                                  _showPhotosDialog(context, room: room),
                              onEdit: canManage
                                  ? (room) => _showRoomFormDialog(context,
                                      propertyId: property.id, room: room)
                                  : null,
                            ),
                          )
                        : _view == _RoomView.cards
                            ? LayoutBuilder(
                                builder: (context, box) => GridView.builder(
                                    padding: const EdgeInsets.fromLTRB(
                                        24, 12, 24, 24),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount:
                                                ((box.maxWidth - 32) / 290)
                                                    .floor()
                                                    .clamp(1, 5),
                                            mainAxisExtent: 282,
                                            crossAxisSpacing: 16,
                                            mainAxisSpacing: 16),
                                    itemCount: filtered.length,
                                    itemBuilder: (context, index) {
                                      final room = filtered[index];
                                      return _RoomCard(
                                          room: room,
                                          onPhotos: () => _showPhotosDialog(
                                              context,
                                              room: room),
                                          onEdit: canManage
                                              ? () => _showRoomFormDialog(
                                                  context,
                                                  propertyId: property.id,
                                                  room: room)
                                              : null,
                                          onDelete: canManage
                                              ? () => _confirmDelete(context,
                                                  room: room)
                                              : null);
                                    }))
                            : SingleChildScrollView(
                                padding: const EdgeInsets.all(24),
                                child: Card(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: DataTable(
                                      columns: const [
                                        DataColumn(label: Text('')),
                                        DataColumn(label: Text('Mã phòng')),
                                        DataColumn(label: Text('Tầng')),
                                        DataColumn(
                                            label: Text('Diện tích (m²)')),
                                        DataColumn(label: Text('Giá thuê')),
                                        DataColumn(label: Text('Tiện nghi')),
                                        DataColumn(label: Text('Trạng thái')),
                                        DataColumn(label: Text('')),
                                      ],
                                      rows: [
                                        for (final room in filtered)
                                          DataRow(
                                            cells: [
                                              DataCell(_CoverThumbnail(
                                                  roomId: room.id)),
                                              DataCell(Text(room.code)),
                                              DataCell(Text(
                                                  room.floor?.toString() ??
                                                      '—')),
                                              DataCell(Text(room.areaM2
                                                      ?.toStringAsFixed(1) ??
                                                  '—')),
                                              DataCell(Text(formatCurrency(
                                                  room.baseRent))),
                                              DataCell(
                                                ConstrainedBox(
                                                  constraints:
                                                      const BoxConstraints(
                                                          maxWidth: 180),
                                                  child: Text(
                                                    room.amenities.isEmpty
                                                        ? '—'
                                                        : room.amenities
                                                            .join(', '),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    maxLines: 2,
                                                  ),
                                                ),
                                              ),
                                              DataCell(_StatusChip(
                                                  status: room.status)),
                                              DataCell(
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    IconButton(
                                                      icon: const Icon(
                                                          AppIcons.photoLibrary,
                                                          size: 20),
                                                      tooltip: 'Quản lý ảnh',
                                                      onPressed: () =>
                                                          _showPhotosDialog(
                                                              context,
                                                              room: room),
                                                    ),
                                                    if (canManage) ...[
                                                      IconButton(
                                                        icon: const Icon(
                                                            AppIcons.edit,
                                                            size: 20),
                                                        tooltip: 'Sửa',
                                                        onPressed: () =>
                                                            _showRoomFormDialog(
                                                          context,
                                                          propertyId:
                                                              property.id,
                                                          room: room,
                                                        ),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(
                                                            AppIcons.delete,
                                                            size: 20),
                                                        tooltip: 'Xóa',
                                                        onPressed: () =>
                                                            _confirmDelete(
                                                                context,
                                                                room: room),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context,
      {required Room room}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa phòng?'),
        content:
            Text('Xóa phòng "${room.code}"? Thao tác này không thể hoàn tác.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await ref.read(roomRepositoryProvider).deleteRoom(room.id);
      ref.invalidate(roomsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã xóa phòng "${room.code}".')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(translateDbError(error))),
        );
      }
    }
  }

  Future<void> _showRoomFormDialog(
    BuildContext context, {
    required String propertyId,
    Room? room,
  }) {
    return showDialog(
      context: context,
      builder: (_) => _RoomFormDialog(propertyId: propertyId, room: room),
    );
  }

  Future<void> _showBulkAddDialog(
    BuildContext context, {
    required String propertyId,
  }) {
    return showDialog(
      context: context,
      builder: (_) => _BulkAddRoomsDialog(propertyId: propertyId),
    );
  }

  Future<void> _showPhotosDialog(BuildContext context, {required Room room}) {
    return showDialog(
      context: context,
      builder: (_) => RoomPhotosDialog(room: room),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.queryController,
    required this.query,
    required this.status,
    required this.amenity,
    required this.onQueryChanged,
    required this.onStatusChanged,
    required this.onAmenityChanged,
  });

  final String query;
  final TextEditingController queryController;
  final RoomStatus? status;
  final String? amenity;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<RoomStatus?> onStatusChanged;
  final ValueChanged<String?> onAmenityChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
        builder: (context, box) => Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: box.maxWidth < 620 ? box.maxWidth : 260,
                  child: TextField(
                    controller: queryController,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(AppIcons.search),
                      hintText: 'Tìm theo mã phòng, tầng, ghi chú...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: onQueryChanged,
                  ),
                ),
                SizedBox(
                  width: box.maxWidth < 620 ? (box.maxWidth - 12) / 2 : 180,
                  child: DropdownButtonFormField<RoomStatus?>(
                    isExpanded: true,
                    style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12,
                        color: context.colors.textPrimary),
                    initialValue: status,
                    decoration: const InputDecoration(
                      labelText: 'Trạng thái',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('Tất cả trạng thái')),
                      for (final s in RoomStatus.values)
                        DropdownMenuItem(value: s, child: Text(s.label)),
                    ],
                    onChanged: onStatusChanged,
                  ),
                ),
                SizedBox(
                  width: box.maxWidth < 620 ? (box.maxWidth - 12) / 2 : 180,
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12,
                        color: context.colors.textPrimary),
                    initialValue: amenity,
                    decoration: const InputDecoration(
                      labelText: 'Tiện nghi',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                          value: null, child: Text('Tất cả tiện nghi')),
                      for (final a in commonRoomAmenities)
                        DropdownMenuItem(value: a, child: Text(a)),
                    ],
                    onChanged: onAmenityChanged,
                  ),
                ),
                if (query.isNotEmpty || status != null || amenity != null)
                  TextButton.icon(
                    onPressed: () {
                      queryController.clear();
                      onQueryChanged('');
                      onStatusChanged(null);
                      onAmenityChanged(null);
                    },
                    icon: const Icon(AppIcons.clear, size: 18),
                    label: const Text('Xóa lọc'),
                  ),
              ],
            ));
  }
}

class _CoverThumbnail extends ConsumerWidget {
  const _CoverThumbnail({required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coverAsync = ref.watch(roomCoverPhotoProvider(roomId));

    return SizedBox(
      width: 40,
      height: 40,
      child: coverAsync.when(
        loading: () => const SizedBox.shrink(),
        error: (_, __) => const SizedBox.shrink(),
        data: (cover) {
          if (cover?.signedUrl == null) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Container(
                color: context.colors.surfaceRaised,
                child: Icon(AppIcons.meetingRoom,
                    size: 18, color: context.colors.textSecondary),
              ),
            );
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.network(
              cover!.signedUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: context.colors.surfaceRaised,
                child: const Icon(AppIcons.brokenImage, size: 18),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final RoomStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      RoomStatus.available => AppSemanticColor.success,
      RoomStatus.occupied => AppSemanticColor.info,
      RoomStatus.maintenance => AppSemanticColor.warning,
    };

    return StatusChip(label: status.label, color: color);
  }
}

/// Form thêm/sửa 1 phòng. `room == null` -> chế độ thêm mới.
class _RoomFormDialog extends ConsumerStatefulWidget {
  const _RoomFormDialog({required this.propertyId, this.room});

  final String propertyId;
  final Room? room;

  @override
  ConsumerState<_RoomFormDialog> createState() => _RoomFormDialogState();
}

class _RoomFormDialogState extends ConsumerState<_RoomFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _codeController;
  late final TextEditingController _floorController;
  late final TextEditingController _areaController;
  late final TextEditingController _rentController;
  late final TextEditingController _notesController;
  late RoomStatus _status;
  late List<String> _amenities;
  bool _isSubmitting = false;

  bool get _isEditing => widget.room != null;

  @override
  void initState() {
    super.initState();
    final room = widget.room;
    _codeController = TextEditingController(text: room?.code ?? '');
    _floorController =
        TextEditingController(text: room?.floor?.toString() ?? '');
    _areaController =
        TextEditingController(text: room?.areaM2?.toString() ?? '');
    _rentController =
        TextEditingController(text: formatMoneyInput(room?.baseRent));
    _notesController = TextEditingController(text: room?.notes ?? '');
    _status = room?.status ?? RoomStatus.available;
    _amenities = List.of(room?.amenities ?? const []);
  }

  @override
  void dispose() {
    _codeController.dispose();
    _floorController.dispose();
    _areaController.dispose();
    _rentController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    final floor = _floorController.text.trim().isEmpty
        ? null
        : int.tryParse(_floorController.text.trim());
    final area = _areaController.text.trim().isEmpty
        ? null
        : double.tryParse(_areaController.text.trim());
    final rent = parseMoney(_rentController.text)!;
    final notes = _notesController.text.trim().isEmpty
        ? null
        : _notesController.text.trim();

    try {
      final repository = ref.read(roomRepositoryProvider);
      if (_isEditing) {
        await repository.updateRoom(
          roomId: widget.room!.id,
          code: _codeController.text.trim(),
          baseRent: rent,
          status: _status,
          floor: floor,
          areaM2: area,
          notes: notes,
          amenities: _amenities,
        );
      } else {
        await repository.createRoom(
          propertyId: widget.propertyId,
          code: _codeController.text.trim(),
          baseRent: rent,
          floor: floor,
          areaM2: area,
          notes: notes,
          amenities: _amenities,
        );
      }

      ref.invalidate(roomsProvider);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(translateDbError(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEditing ? 'Sửa phòng' : 'Thêm phòng'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _codeController,
                  decoration: const InputDecoration(
                      labelText: 'Mã phòng *', hintText: 'Ví dụ: P101'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _floorController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Tầng'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _areaController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Diện tích (m²)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _rentController,
                  inputFormatters: const [MoneyInputFormatter()],
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Giá thuê (đ/tháng) *'),
                  validator: (v) {
                    final n = parseMoney(v);
                    if (n == null || n < 0) return 'Nhập số tiền hợp lệ';
                    return null;
                  },
                ),
                if (_isEditing) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<RoomStatus>(
                    initialValue: _status,
                    decoration: const InputDecoration(labelText: 'Trạng thái'),
                    items: [
                      const DropdownMenuItem(
                          value: RoomStatus.available, child: Text('Trống')),
                      const DropdownMenuItem(
                          value: RoomStatus.maintenance,
                          child: Text('Đang sửa')),
                      // "Đang thuê" không cho chọn tay — trạng thái này sẽ
                      // tự động được set khi tính năng hợp đồng được xây.
                      if (_status == RoomStatus.occupied)
                        const DropdownMenuItem(
                          value: RoomStatus.occupied,
                          enabled: false,
                          child: Text('Đang thuê (tự động theo hợp đồng)'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _status = value);
                    },
                  ),
                ],
                const SizedBox(height: 16),
                AmenitiesField(
                  selected: _amenities,
                  enabled: !_isSubmitting,
                  onChanged: (next) => setState(() => _amenities = next),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                  maxLines: 2,
                ),
                if (_isEditing) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Thêm/sửa ảnh phòng: dùng nút ảnh ở danh sách phòng sau khi lưu.',
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _handleSubmit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_isEditing ? 'Lưu' : 'Thêm'),
        ),
      ],
    );
  }
}

/// Form tạo nhiều phòng cùng lúc theo mẫu "tiền tố + số thứ tự".
class _BulkAddRoomsDialog extends ConsumerStatefulWidget {
  const _BulkAddRoomsDialog({required this.propertyId});

  final String propertyId;

  @override
  ConsumerState<_BulkAddRoomsDialog> createState() =>
      _BulkAddRoomsDialogState();
}

class _BulkAddRoomsDialogState extends ConsumerState<_BulkAddRoomsDialog> {
  final _formKey = GlobalKey<FormState>();
  final _prefixController = TextEditingController(text: 'P');
  final _fromController = TextEditingController(text: '1');
  final _toController = TextEditingController(text: '6');
  final _floorController = TextEditingController();
  final _rentController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _prefixController.dispose();
    _fromController.dispose();
    _toController.dispose();
    _floorController.dispose();
    _rentController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    final from = int.parse(_fromController.text.trim());
    final to = int.parse(_toController.text.trim());
    if (to < from) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Số kết thúc phải lớn hơn hoặc bằng số bắt đầu.')),
      );
      return;
    }
    if (to - from > 99) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Mỗi lần tạo tối đa 100 phòng. Hãy chia nhỏ ra.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final created = await ref.read(roomRepositoryProvider).createRoomsBulk(
            propertyId: widget.propertyId,
            codePrefix: _prefixController.text.trim(),
            fromNumber: from,
            toNumber: to,
            baseRent: parseMoney(_rentController.text)!,
            floor: _floorController.text.trim().isEmpty
                ? null
                : int.tryParse(_floorController.text.trim()),
          );

      ref.invalidate(roomsProvider);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã tạo ${created.length} phòng.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(translateDbError(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Thêm nhiều phòng cùng lúc'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Ví dụ: tiền tố "P1", từ 1 đến 6 sẽ tạo P11, P12, ..., P16.',
                style: TextStyle(
                    color: context.colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _prefixController,
                decoration:
                    const InputDecoration(labelText: 'Tiền tố mã phòng *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _fromController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Từ số *'),
                      validator: (v) => int.tryParse(v?.trim() ?? '') == null
                          ? 'Số hợp lệ'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _toController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Đến số *'),
                      validator: (v) => int.tryParse(v?.trim() ?? '') == null
                          ? 'Số hợp lệ'
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _floorController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Tầng (áp dụng cho tất cả)'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rentController,
                inputFormatters: const [MoneyInputFormatter()],
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Giá thuê (đ/tháng, áp dụng cho tất cả) *'),
                validator: (v) {
                  final n = parseMoney(v);
                  if (n == null || n < 0) return 'Nhập số tiền hợp lệ';
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _handleSubmit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Tạo'),
        ),
      ],
    );
  }
}

class _RoomCard extends ConsumerWidget {
  const _RoomCard(
      {required this.room, required this.onPhotos, this.onEdit, this.onDelete});
  final Room room;
  final VoidCallback onPhotos;
  final VoidCallback? onEdit, onDelete;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(roomCoverPhotoProvider(room.id)).valueOrNull;
    return WorkspaceHover(
        child: Card(
            clipBehavior: Clip.antiAlias,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                  height: 90,
                  decoration: BoxDecoration(color: context.colors.primarySoft),
                  child: Stack(fit: StackFit.expand, children: [
                    if (photo?.signedUrl != null)
                      Image.network(photo!.signedUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Icon(
                              AppIcons.doorFrontDoor,
                              size: 40,
                              color: context.colors.primary))
                    else
                      Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                              padding: const EdgeInsets.only(right: 20),
                              child: Icon(AppIcons.homeWork,
                                  size: 72,
                                  color: context.colors.primary
                                      .withValues(alpha: .09)))),
                    Positioned(
                        left: 16,
                        top: 16,
                        child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                                color: context.colors.surface,
                                borderRadius: BorderRadius.circular(8)),
                            child: Text(room.code,
                                style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: context.colors.textPrimary)))),
                    Positioned(
                        right: 12,
                        bottom: 12,
                        child: _StatusChip(status: room.status)),
                  ])),
              Expanded(
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Flexible(
                                      child: Text(formatCurrency(room.baseRent),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -.5))),
                                  const SizedBox(width: 4),
                                  Padding(
                                      padding: const EdgeInsets.only(bottom: 2),
                                      child: Text('/ tháng',
                                          style: TextStyle(
                                              fontSize: 10,
                                              color: context
                                                  .colors.textSecondary)))
                                ]),
                            const SizedBox(height: 10),
                            Row(children: [
                              Icon(AppIcons.layers,
                                  size: 14,
                                  color: context.colors.textSecondary),
                              const SizedBox(width: 5),
                              Text(
                                  room.floor == null
                                      ? 'Chưa ghi tầng'
                                      : 'Tầng ${room.floor}',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary)),
                              const SizedBox(width: 14),
                              Icon(AppIcons.squareFoot,
                                  size: 14,
                                  color: context.colors.textSecondary),
                              const SizedBox(width: 5),
                              Text(
                                  room.areaM2 == null
                                      ? '— m²'
                                      : '${room.areaM2!.toStringAsFixed(0)} m²',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary))
                            ]),
                            const SizedBox(height: 10),
                            Text(
                                room.amenities.isEmpty
                                    ? 'Chưa ghi tiện nghi'
                                    : room.amenities.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: context.colors.textSecondary)),
                            const Spacer(),
                            const Divider(),
                            Row(children: [
                              TextButton.icon(
                                  onPressed: onPhotos,
                                  icon: const Icon(AppIcons.photoLibrary,
                                      size: 15),
                                  label: const Text('Ảnh phòng',
                                      style: TextStyle(fontSize: 11))),
                              const Spacer(),
                              if (onEdit != null)
                                IconButton(
                                    tooltip: 'Sửa phòng ${room.code}',
                                    onPressed: onEdit,
                                    icon: const Icon(AppIcons.edit, size: 17)),
                              if (onDelete != null)
                                IconButton(
                                    tooltip: 'Xóa phòng ${room.code}',
                                    onPressed: onDelete,
                                    icon:
                                        const Icon(AppIcons.delete, size: 17)),
                            ]),
                          ]))),
            ])));
  }
}
