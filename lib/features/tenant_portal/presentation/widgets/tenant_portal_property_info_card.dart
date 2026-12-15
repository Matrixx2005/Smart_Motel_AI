import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

import '../../domain/tenant_portal_data.dart';

/// Thẻ thông tin nhà trọ (tên/địa chỉ/SĐT liên hệ) — LUÔN hiện, đặt
/// trên cùng kết quả tra cứu vì người thuê có thể cần liên hệ ngay
/// (ví dụ khẩn cấp) mà không cần kéo xuống hết trang. Tách riêng khỏi
/// `TenantPortalContractSummary` vì đây là thông tin NHÀ TRỌ, không
/// phải thông tin HỢP ĐỒNG.
class TenantPortalPropertyInfoCard extends StatelessWidget {
  const TenantPortalPropertyInfoCard({super.key, required this.property});

  final TenantPortalPropertyInfo property;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(AppIcons.home),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(property.name,
                      style: Theme.of(context).textTheme.titleMedium),
                  if (property.address != null &&
                      property.address!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(property.address!),
                  ],
                  if (property.contactPhone != null &&
                      property.contactPhone!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(AppIcons.phone, size: 16),
                        const SizedBox(width: 4),
                        Text(property.contactPhone!),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
