import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/db_error_translator.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../members/application/member_providers.dart';
import '../../rooms/domain/room.dart';
import '../application/room_asset_providers.dart';
import '../data/room_asset_repository.dart';
import '../domain/room_asset.dart';

AppSemanticColor _conditionColor(RoomAssetCondition condition) {
  switch (condition) {
    case RoomAssetCondition.newItem:
    case RoomAssetCondition.good:
      return AppSemanticColor.success;
    case RoomAssetCondition.worn:
      return AppSemanticColor.warning;
    case RoomAssetCondition.damaged:
    case RoomAssetCondition.missing:
      return AppSemanticColor.danger;
  }
}

/// Dialog "Tài sản phòng": kiểm kê nội thất/thiết bị của một phòng cụ
/// thể (giường, tủ lạnh, máy lạnh...), kèm tình trạng và giá trị ước
/// tính — dùng khi giao phòng cho người thuê và đối chiếu lúc kết
/// thúc hợp đồng. Chỉ `owner`/`manager` thêm/sửa/xóa được (xem
/// `canManageProvider`); nhân viên chỉ xem để biết phòng có gì.
class RoomAssetsDialog extends ConsumerWidget {
  const RoomAssetsDialog({super.key, required this.room});

  final Room room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assetsAsync = ref.watch(roomAssetsProvider(room.id));
    final canManage = ref.watch(canManageProvider);

    return AlertDialog(
      title: Text('Tài sản phòng ${room.code}'),
      content: SizedBox(
        width: 480,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: assetsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    Center(child: Text(userErrorMessage(error))),
                data: (assets) {
                  if (assets.isEmpty) {
                    return EmptyState(
                      icon: AppIcons.inventory2,
                      title: 'Chưa có tài sản nào',
                      message: canManage
                          ? 'Bấm "Thêm tài sản" để kiểm kê nội thất/thiết bị của phòng này.'
                          : 'Chủ nhà trọ chưa kiểm kê tài sản cho phòng này.',
                    );
                  }
                  return ListView.separated(
                    itemCount: assets.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final asset = assets[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            '${asset.name}${asset.quantity > 1 ? ' (x${asset.quantity})' : ''}'),
                        subtitle: Row(
                          children: [
                            StatusChip(
                              label: asset.condition.label,
                              color: _conditionColor(asset.condition),
                              dense: true,
                            ),
                            if (asset.estimatedValue != null) ...[
                              const SizedBox(width: 8),
                              Text(formatCurrency(asset.estimatedValue!)),
                            ],
                          ],
                        ),
                        trailing: canManage
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(AppIcons.edit, size: 20),
                                    tooltip: 'Sửa',
                                    onPressed: () => showDialog(
                                      context: context,
                                      builder: (_) => _AssetFormDialog(
                                          roomId: room.id, asset: asset),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(AppIcons.delete, size: 20),
                                    tooltip: 'Xóa',
                                    onPressed: () =>
                                        _confirmDelete(context, ref, asset),
                                  ),
                                ],
                              )
                            : null,
                      );
                    },
                  );
                },
              ),
            ),
            if (canManage) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => _AssetFormDialog(roomId: room.id),
                  ),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Thêm tài sản'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Đóng')),
      ],
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, RoomAsset asset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa tài sản?'),
        content: Text('Xóa "${asset.name}" khỏi danh sách tài sản phòng?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style:
                FilledButton.styleFrom(backgroundColor: context.colors.danger),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(roomAssetRepositoryProvider).deleteAsset(asset.id);
      ref.invalidate(roomAssetsProvider(asset.roomId));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Đã xóa tài sản.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }
}

class _AssetFormDialog extends ConsumerStatefulWidget {
  const _AssetFormDialog({required this.roomId, this.asset});

  final String roomId;
  final RoomAsset? asset;

  @override
  ConsumerState<_AssetFormDialog> createState() => _AssetFormDialogState();
}

class _AssetFormDialogState extends ConsumerState<_AssetFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _quantityCtrl;
  late final TextEditingController _valueCtrl;
  late final TextEditingController _notesCtrl;
  late RoomAssetCondition _condition;
  bool _submitting = false;

  bool get _isEdit => widget.asset != null;

  @override
  void initState() {
    super.initState();
    final a = widget.asset;
    _nameCtrl = TextEditingController(text: a?.name ?? '');
    _quantityCtrl = TextEditingController(text: (a?.quantity ?? 1).toString());
    _valueCtrl =
        TextEditingController(text: a?.estimatedValue?.toString() ?? '');
    _notesCtrl = TextEditingController(text: a?.notes ?? '');
    _condition = a?.condition ?? RoomAssetCondition.good;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _quantityCtrl.dispose();
    _valueCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    final quantity = int.tryParse(_quantityCtrl.text.trim()) ?? 1;
    final value = _valueCtrl.text.trim().isEmpty
        ? null
        : int.tryParse(_valueCtrl.text.trim());
    try {
      final repo = ref.read(roomAssetRepositoryProvider);
      if (_isEdit) {
        await repo.updateAsset(
          assetId: widget.asset!.id,
          name: _nameCtrl.text,
          quantity: quantity,
          condition: _condition,
          estimatedValue: value,
          notes: _notesCtrl.text,
        );
      } else {
        await repo.createAsset(
          roomId: widget.roomId,
          name: _nameCtrl.text,
          quantity: quantity,
          condition: _condition,
          estimatedValue: value,
          notes: _notesCtrl.text,
        );
      }
      ref.invalidate(roomAssetsProvider(widget.roomId));
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is RoomAssetValidationException
                  ? userErrorMessage(error)
                  : translateDbError(error),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEdit ? 'Sửa tài sản' : 'Thêm tài sản'),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tên tài sản *',
                  hintText: 'Ví dụ: Máy lạnh Daikin 1 chiều',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _quantityCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Số lượng *'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final n = int.tryParse(v?.trim() ?? '');
                        if (n == null || n <= 0) return 'Số lớn hơn 0';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _valueCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Giá trị ước tính (đ)'),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = int.tryParse(v.trim());
                        if (n == null || n < 0) return 'Số hợp lệ';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<RoomAssetCondition>(
                initialValue: _condition,
                decoration: const InputDecoration(labelText: 'Tình trạng'),
                items: RoomAssetCondition.values
                    .map(
                        (c) => DropdownMenuItem(value: c, child: Text(c.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _condition = v);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Ghi chú'),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_isEdit ? 'Lưu' : 'Thêm'),
        ),
      ],
    );
  }
}
