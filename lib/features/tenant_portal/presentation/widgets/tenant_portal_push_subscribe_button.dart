import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/push/push_subscription_helper.dart';
import '../../../../core/push/vapid_public_key.dart';
import '../../application/tenant_portal_providers.dart';

/// Registers browser push for the signed-in user's authorized contract.
class TenantPortalPushSubscribeButton extends ConsumerStatefulWidget {
  const TenantPortalPushSubscribeButton({
    super.key,
    required this.contractId,
  });

  final String contractId;

  @override
  ConsumerState<TenantPortalPushSubscribeButton> createState() =>
      _TenantPortalPushSubscribeButtonState();
}

class _TenantPortalPushSubscribeButtonState
    extends ConsumerState<TenantPortalPushSubscribeButton> {
  bool _loading = false;

  Future<void> _subscribe() async {
    if (!pushSupported) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Thông báo trình duyệt chỉ hỗ trợ trên bản web ở phiên bản này.'),
      ));
      return;
    }
    setState(() => _loading = true);
    try {
      final info = await subscribePush(vapidPublicKey);
      final result =
          await ref.read(tenantPortalRepositoryProvider).subscribePush(
                contractId: widget.contractId,
                info: info,
              );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result.message)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: OutlinedButton.icon(
        onPressed: _loading ? null : _subscribe,
        icon: _loading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(AppIcons.notifications),
        label: const Text('Bật thông báo nhắc nợ'),
      ),
    );
  }
}
