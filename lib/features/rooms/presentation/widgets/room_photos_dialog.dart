import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/db_error_translator.dart';
import '../../application/room_providers.dart';
import '../../data/image_picker.dart';
import '../../data/picked_image.dart';
import '../../domain/room.dart';
import '../../domain/room_photo.dart';

const _maxPhotoBytes = 5 * 1024 * 1024;

/// Dialog quản lý ảnh của một phòng: xem, thêm, xóa, đặt ảnh đại diện.
/// Ảnh đại diện (đầu danh sách) là ảnh hiển thị ở trang danh sách
/// phòng — nên chụp/chọn ảnh rõ nhất, chụp trước khi giao phòng cho
/// người thuê để có bằng chứng tình trạng phòng lúc bàn giao.
class RoomPhotosDialog extends ConsumerStatefulWidget {
  const RoomPhotosDialog({super.key, required this.room});

  final Room room;

  @override
  ConsumerState<RoomPhotosDialog> createState() => _RoomPhotosDialogState();
}

class _RoomPhotosDialogState extends ConsumerState<RoomPhotosDialog> {
  bool _uploading = false;

  Future<void> _addPhotos() async {
    if (!imagePickingSupported) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
          'Chọn/chụp ảnh chỉ hỗ trợ trên bản web ở phiên bản này.',
        ),
      ));
      return;
    }

    List<PickedImage> picked;
    try {
      picked = await pickImages();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error is FormatException
                ? error.message
                : 'Không đọc được ảnh. Vui lòng chọn lại.')));
      }
      return;
    }
    if (!mounted || picked.isEmpty) return;

    final tooLarge = picked.where((p) => p.bytes.length > _maxPhotoBytes);
    if (tooLarge.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          '${tooLarge.length} ảnh vượt quá 5MB, đã bỏ qua: '
          '${tooLarge.map((p) => p.filename).join(', ')}',
        ),
      ));
    }
    final valid =
        picked.where((p) => p.bytes.length <= _maxPhotoBytes).toList();
    if (valid.isEmpty) return;

    setState(() => _uploading = true);
    final repo = ref.read(roomRepositoryProvider);
    var failures = 0;
    for (final image in valid) {
      try {
        await repo.uploadPhoto(roomId: widget.room.id, image: image);
      } catch (_) {
        failures++;
      }
    }
    ref.invalidate(roomPhotosProvider(widget.room.id));
    ref.invalidate(roomCoverPhotoProvider(widget.room.id));
    if (mounted) {
      setState(() => _uploading = false);
      if (failures > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$failures ảnh tải lên thất bại.')),
        );
      }
    }
  }

  Future<void> _delete(RoomPhoto photo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa ảnh này?'),
        content: const Text('Thao tác này không thể hoàn tác.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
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
      await ref.read(roomRepositoryProvider).deletePhoto(photo);
      ref.invalidate(roomPhotosProvider(widget.room.id));
      ref.invalidate(roomCoverPhotoProvider(widget.room.id));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(translateDbError(error))),
        );
      }
    }
  }

  Future<void> _setCover(RoomPhoto photo) async {
    try {
      await ref
          .read(roomRepositoryProvider)
          .setCoverPhoto(roomId: widget.room.id, photo: photo);
      ref.invalidate(roomPhotosProvider(widget.room.id));
      ref.invalidate(roomCoverPhotoProvider(widget.room.id));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(translateDbError(error))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final photosAsync = ref.watch(roomPhotosProvider(widget.room.id));

    return AlertDialog(
      title: Text('Ảnh phòng ${widget.room.code}'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ảnh đầu tiên là ảnh đại diện, hiển thị ở danh sách phòng. '
              'Chụp/tải ảnh trước khi giao phòng để lưu lại tình trạng phòng lúc bàn giao.',
              style:
                  TextStyle(fontSize: 12, color: context.colors.textSecondary),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: photosAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(
                  child: Text(userErrorMessage(error)),
                ),
                data: (photos) {
                  if (photos.isEmpty) {
                    return const Center(child: Text('Chưa có ảnh nào.'));
                  }
                  return GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      childAspectRatio: 1,
                    ),
                    itemCount: photos.length,
                    itemBuilder: (context, index) {
                      final photo = photos[index];
                      final isCover = index == 0;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: photo.signedUrl == null
                                ? Container(color: context.colors.surfaceRaised)
                                : Image.network(
                                    photo.signedUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(
                                      color: context.colors.surfaceRaised,
                                      child: const Icon(AppIcons.brokenImage),
                                    ),
                                  ),
                          ),
                          if (isCover)
                            Positioned(
                              left: 4,
                              top: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'Đại diện',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 10),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 2,
                            top: 2,
                            child: Row(
                              children: [
                                if (!isCover)
                                  _PhotoActionButton(
                                    icon: AppIcons.star,
                                    tooltip: 'Đặt làm ảnh đại diện',
                                    onPressed: () => _setCover(photo),
                                  ),
                                _PhotoActionButton(
                                  icon: AppIcons.delete,
                                  tooltip: 'Xóa ảnh',
                                  onPressed: () => _delete(photo),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton.icon(
          onPressed: _uploading ? null : _addPhotos,
          icon: _uploading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(AppIcons.addAPhoto),
          label: Text(_uploading ? 'Đang tải lên...' : 'Thêm ảnh'),
        ),
      ],
    );
  }
}

class _PhotoActionButton extends StatelessWidget {
  const _PhotoActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        shape: BoxShape.circle,
      ),
      child: IconButton(
        icon: Icon(icon, size: 16, color: Colors.white),
        tooltip: tooltip,
        padding: const EdgeInsets.all(4),
        constraints: const BoxConstraints(),
        onPressed: onPressed,
      ),
    );
  }
}
