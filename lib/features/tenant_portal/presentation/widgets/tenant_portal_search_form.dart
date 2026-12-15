import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

/// Form nhập mã phòng + số điện thoại ở đầu trang tra cứu — tách
/// riêng khỏi `TenantPortalPage` để sửa UI nhập liệu (validate, nhãn,
/// gợi ý...) không đụng tới phần hiển thị kết quả.
class TenantPortalSearchForm extends StatefulWidget {
  const TenantPortalSearchForm({
    super.key,
    required this.loading,
    required this.onSubmit,
  });

  final bool loading;

  /// Gọi khi bấm "Tra cứu" với dữ liệu ĐÃ validate (không rỗng) —
  /// trang cha (`TenantPortalPage`) chịu trách nhiệm gọi
  /// `TenantPortalRepository.lookup` và cập nhật kết quả.
  final void Function(String roomCode, String phone) onSubmit;

  @override
  State<TenantPortalSearchForm> createState() => _TenantPortalSearchFormState();
}

class _TenantPortalSearchFormState extends State<TenantPortalSearchForm> {
  final _formKey = GlobalKey<FormState>();
  final _roomCodeCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  @override
  void dispose() {
    _roomCodeCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    // Trang cha lưu lại 2 giá trị này (qua tham số của onSubmit) để
    // dùng lại khi gọi `tenant_portal_submit_request` ở
    // `TenantPortalRequestSection` — người thuê không phải nhập lại.
    widget.onSubmit(_roomCodeCtrl.text.trim(), _phoneCtrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nhập mã phòng và số điện thoại đã đăng ký với nhà trọ để xem hợp đồng và hóa đơn.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _roomCodeCtrl,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Mã phòng *',
                  hintText: 'Ví dụ: P101',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Vui lòng nhập mã phòng'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Số điện thoại *',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Vui lòng nhập số điện thoại'
                    : null,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: widget.loading ? null : _submit,
                icon: widget.loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(AppIcons.search),
                label: const Text('Tra cứu'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
