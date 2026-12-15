import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import '../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/db_error_translator.dart';
import '../application/contract_template_providers.dart';
import '../data/contract_template_repository.dart';
import '../domain/contract_template.dart';
import '../domain/contract_template_renderer.dart';

/// Dialog "Mẫu hợp đồng": cho phép chủ nhà trọ soạn mẫu hợp đồng
/// riêng (chèn placeholder `{{...}}` để tự động điền thông tin từng
/// hợp đồng khi xuất PDF — xem `ContractTemplateRenderer`). Chỉ gọi
/// dialog này từ nơi đã gate `canManageProvider` (xem nút "Mẫu hợp
/// đồng" ở tab Hợp đồng), vì chỉ owner/manager sửa được mẫu.
class ContractTemplateDialog extends ConsumerStatefulWidget {
  const ContractTemplateDialog({super.key, required this.propertyId});

  final String propertyId;

  @override
  ConsumerState<ContractTemplateDialog> createState() =>
      _ContractTemplateDialogState();
}

class _ContractTemplateDialogState
    extends ConsumerState<ContractTemplateDialog> {
  late final TextEditingController _contentCtrl;
  bool _submitting = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _contentCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  void _initFromTemplate(ContractTemplate? template) {
    if (_initialized) return;
    _initialized = true;
    _contentCtrl.text = template?.content ?? defaultContractTemplateContent;
  }

  void _insertPlaceholder(String placeholder) {
    final selection = _contentCtrl.selection;
    final text = _contentCtrl.text;
    final insertAt = selection.isValid ? selection.start : text.length;
    final newText = text.replaceRange(
        insertAt, selection.isValid ? selection.end : insertAt, placeholder);
    _contentCtrl.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: insertAt + placeholder.length),
    );
  }

  Future<void> _save() async {
    setState(() => _submitting = true);
    try {
      await ref.read(contractTemplateRepositoryProvider).saveTemplate(
            propertyId: widget.propertyId,
            content: _contentCtrl.text,
          );
      ref.invalidate(contractTemplateProvider(widget.propertyId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã lưu mẫu hợp đồng.')));
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ContractTemplateValidationException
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
    final templateAsync =
        ref.watch(contractTemplateProvider(widget.propertyId));

    return AlertDialog(
      title: const Text('Mẫu hợp đồng'),
      content: SizedBox(
        width: 600,
        height: 520,
        child: templateAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text(userErrorMessage(error))),
          data: (template) {
            _initFromTemplate(template);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chèn placeholder để tự động điền thông tin khi xuất PDF từng hợp đồng:',
                  style: TextStyle(
                      fontSize: 13, color: context.colors.textSecondary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ContractTemplateRenderer.placeholders
                      .map((p) => ActionChip(
                            label:
                                Text(p, style: const TextStyle(fontSize: 11)),
                            onPressed: () => _insertPlaceholder(p),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: TextField(
                    controller: _contentCtrl,
                    maxLines: null,
                    expands: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                      contentPadding: EdgeInsets.all(12),
                    ),
                    style:
                        const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _save,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Lưu mẫu'),
        ),
      ],
    );
  }
}
