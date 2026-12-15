import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/db_error_translator.dart';
import '../../properties/application/property_providers.dart';
import '../../tenants/domain/contract.dart';
import '../application/contract_template_providers.dart';
import '../data/contract_html_builder.dart';
import '../data/contract_print.dart';
import '../domain/contract_template.dart';
import '../domain/contract_template_renderer.dart';

/// Xuất hợp đồng ra HTML in được (dùng mẫu đã soạn ở "Mẫu hợp đồng",
/// hoặc mẫu mặc định nếu nhà trọ chưa soạn) rồi mở tab mới + gọi lệnh
/// in của trình duyệt — cùng cách `_printInvoice` làm trong
/// `billing_page.dart`. Gắn vào nút "In hợp đồng" ở tab Hợp đồng.
Future<void> printContract(
    BuildContext context, WidgetRef ref, ContractView contract) async {
  final property = ref.read(currentPropertyProvider);
  if (property == null) return;

  ContractTemplate? template;
  try {
    template = await ref.read(contractTemplateProvider(property.id).future);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(translateDbError(error))));
    }
    return;
  }

  final rendered = ContractTemplateRenderer.render(
    template: template?.content ?? defaultContractTemplateContent,
    contract: contract,
    property: property,
  );

  final html = buildContractHtml(
    renderedContent: rendered,
    roomCode: contract.roomCode,
    tenantSignatureBase64: contract.tenantSignature,
    landlordSignatureBase64: contract.landlordSignature,
  );
  final ok = printContractHtml(html);

  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Không thể mở tab in hợp đồng — có thể trình duyệt đang chặn pop-up, hoặc thao tác này chỉ hỗ trợ trên phiên bản web.',
        ),
      ),
    );
  }
}
