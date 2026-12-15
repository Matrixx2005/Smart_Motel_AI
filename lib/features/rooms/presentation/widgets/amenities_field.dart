import 'package:flutter/material.dart';

import '../../domain/room.dart';

/// Chọn nhiều tiện nghi từ danh sách cố định [commonRoomAmenities] —
/// dùng trong form thêm/sửa phòng và bộ lọc ở trang danh sách phòng.
class AmenitiesField extends StatelessWidget {
  const AmenitiesField({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tiện nghi', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final amenity in commonRoomAmenities)
              FilterChip(
                label: Text(amenity),
                selected: selected.contains(amenity),
                onSelected: !enabled
                    ? null
                    : (isSelected) {
                        final next = List<String>.from(selected);
                        if (isSelected) {
                          next.add(amenity);
                        } else {
                          next.remove(amenity);
                        }
                        onChanged(next);
                      },
              ),
          ],
        ),
      ],
    );
  }
}
