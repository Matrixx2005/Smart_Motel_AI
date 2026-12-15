import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../shared/widgets/auth_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/auth_error_translator.dart';
import '../application/auth_providers.dart';

/// Trang đăng ký tài khoản mới.
///
/// Sau khi đăng ký, project Supabase này bắt buộc xác nhận email (đã
/// kiểm tra trong Authentication > Providers), nên KHÔNG tự động đăng
/// nhập — thay vào đó hiển thị màn hình "kiểm tra email" để người dùng
/// bấm link xác nhận rồi quay lại đăng nhập.
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isSubmitting = false;
  bool _registrationSent = false;

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    try {
      final needsEmailConfirmation =
          await ref.read(authRepositoryProvider).signUp(
                email: _emailController.text.trim(),
                password: _passwordController.text,
                fullName: _fullNameController.text.trim(),
              );

      if (!mounted) return;

      if (needsEmailConfirmation) {
        // Chưa có session — hiển thị màn hình "kiểm tra email" thay vì
        // chuyển trang, vì GoRouter sẽ không tự điều hướng khi chưa có
        // phiên đăng nhập.
        setState(() {
          _registrationSent = true;
          _isSubmitting = false;
        });
      } else {
        // Project tắt xác nhận email -> đã có session ngay, router sẽ
        // tự chuyển sang /dashboard nhờ redirect lắng nghe auth state.
        if (!mounted) return;
        context.go('/dashboard');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(translateAuthError(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_registrationSent) {
      return _CheckEmailView(email: _emailController.text.trim());
    }

    return AuthFrame(
        child: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.colors.primary,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
                child: Icon(AppIcons.apartment,
                    color: context.colors.onPrimary, size: 28),
              )),
          const SizedBox(height: 20),
          Text(
            'Tạo tài khoản mới',
            style: AppTheme.light.textTheme.headlineSmall,
            textAlign: TextAlign.start,
          ),
          const SizedBox(height: 28),
          TextFormField(
            controller: _fullNameController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Họ và tên',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Vui lòng nhập họ tên';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              final trimmed = value?.trim() ?? '';
              if (trimmed.isEmpty) return 'Vui lòng nhập email';
              // Kiểm tra định dạng đơn giản, validate đầy đủ do
              // Supabase xử lý ở backend.
              if (!trimmed.contains('@') || !trimmed.contains('.')) {
                return 'Email không hợp lệ';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _passwordController,
            obscureText: true,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Mật khẩu',
              helperText: 'Tối thiểu 6 ký tự',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Vui lòng nhập mật khẩu';
              }
              if (value.length < 6) {
                return 'Mật khẩu cần tối thiểu 6 ký tự';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmPasswordController,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _handleRegister(),
            decoration: const InputDecoration(
              labelText: 'Nhập lại mật khẩu',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              if (value != _passwordController.text) {
                return 'Mật khẩu nhập lại không khớp';
              }
              return null;
            },
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _isSubmitting ? null : _handleRegister,
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Đăng ký'),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _isSubmitting ? null : () => context.go('/login'),
            child: const Text('Đã có tài khoản? Đăng nhập'),
          ),
        ],
      ),
    ));
  }
}

/// Hiển thị sau khi đăng ký thành công, chờ người dùng xác nhận email.
class _CheckEmailView extends StatelessWidget {
  const _CheckEmailView({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.markEmailRead,
                    size: 56, color: context.colors.primary),
                const SizedBox(height: 16),
                Text(
                  'Kiểm tra email của bạn',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.start,
                ),
                const SizedBox(height: 12),
                Text(
                  'Chúng tôi đã gửi link xác nhận tới $email. '
                  'Bấm vào link trong email để kích hoạt tài khoản, '
                  'sau đó quay lại đăng nhập.',
                  textAlign: TextAlign.start,
                  style: TextStyle(color: context.colors.textSecondary),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => context.go('/login'),
                  child: const Text('Quay lại đăng nhập'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
