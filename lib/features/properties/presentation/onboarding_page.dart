import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../application/property_providers.dart';

/// Màn hình thiết lập ban đầu: tạo nhà trọ đầu tiên.
///
/// Hiển thị khi tài khoản đã đăng nhập nhưng chưa có `properties` nào
/// (xem `DashboardPage` — nơi dẫn người dùng tới đây). Sau khi tạo
/// xong, toàn bộ tính năng khác (phòng, người thuê, hóa đơn...) mới
/// hoạt động được, vì RLS yêu cầu phải là thành viên của một property.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _billingDayController = TextEditingController(text: '1');
  final _dueDayController = TextEditingController(text: '10');

  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _billingDayController.dispose();
    _dueDayController.dispose();
    super.dispose();
  }

  int? _parseDay(String value) {
    final n = int.tryParse(value.trim());
    if (n == null || n < 1 || n > 28) return null;
    return n;
  }

  Future<void> _handleCreate() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    try {
      final property =
          await ref.read(propertyRepositoryProvider).createProperty(
                name: _nameController.text.trim(),
                address: _addressController.text.trim().isEmpty
                    ? null
                    : _addressController.text.trim(),
                defaultBillingDay: _parseDay(_billingDayController.text) ?? 1,
                defaultDueDay: _parseDay(_dueDayController.text) ?? 10,
              );

      // Nạp lại danh sách property — DashboardPage theo dõi provider
      // này nên sẽ tự chuyển từ màn hình "chưa có nhà trọ" sang
      // dashboard thật ngay khi dữ liệu mới về.
      ref.invalidate(myPropertiesProvider);
      selectProperty(ref, property.id);

      if (!mounted) return;
      context.go('/dashboard');
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_translateError(error))),
      );
    }
  }

  String _translateError(Object error) {
    if (error is PostgrestException) {
      return userErrorMessage(error);
    }
    return userErrorMessage(error);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: context.colors.primary,
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusMd),
                          ),
                          child: Icon(AppIcons.apartment,
                              color: context.colors.onPrimary, size: 28),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Tạo nhà trọ đầu tiên',
                          style: Theme.of(context).textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Thông tin này có thể sửa lại sau trong phần cài đặt.',
                          style: TextStyle(color: context.colors.textSecondary),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        TextFormField(
                          controller: _nameController,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Tên nhà trọ *',
                            hintText: 'Ví dụ: Nhà trọ Hoa Sứ',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Vui lòng nhập tên nhà trọ';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _addressController,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Địa chỉ (tùy chọn)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _billingDayController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Ngày chốt hóa đơn',
                                  helperText: '1–28',
                                  border: OutlineInputBorder(),
                                ),
                                validator: (value) {
                                  if (_parseDay(value ?? '') == null) {
                                    return 'Nhập 1–28';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextFormField(
                                controller: _dueDayController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Hạn đóng tiền',
                                  helperText: '1–28',
                                  border: OutlineInputBorder(),
                                ),
                                validator: (value) {
                                  if (_parseDay(value ?? '') == null) {
                                    return 'Nhập 1–28';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _isSubmitting ? null : _handleCreate,
                          child: _isSubmitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Tạo nhà trọ'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
