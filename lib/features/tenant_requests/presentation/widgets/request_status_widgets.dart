import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/status_chip.dart';
import '../../domain/tenant_request.dart';

class RequestStatusChip extends StatelessWidget {
  const RequestStatusChip({super.key, required this.status});
  final TenantRequestStatus status;
  @override
  Widget build(BuildContext context) => StatusChip(
        label: status.label,
        color: switch (status) {
          TenantRequestStatus.new_ => AppSemanticColor.danger,
          TenantRequestStatus.inProgress => AppSemanticColor.warning,
          TenantRequestStatus.resolved => AppSemanticColor.success,
        },
        dense: true,
      );
}

String requestDate(DateTime date) {
  final d = date.toLocal();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
