import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/core/utils/user_error.dart';
import 'package:quan_li_nha_tro/core/utils/db_error_translator.dart';
import 'package:quan_li_nha_tro/core/utils/auth_error_translator.dart';

void main() {
  test('technical failures never become user-visible backend instructions', () {
    const errors = <Object>[
      PostgrestException(
          message:
              'Could not find public.billing_financial_summary in schema cache',
          code: 'PGRST202'),
      PostgrestException(
          message:
              'Chưa cài backend Supabase; chạy database/tenant_accounts.sql',
          code: 'P0001'),
      AuthException('Database error updating users'),
      'Không thể gọi RPC tenant_accounts_for_contract',
      'Không thể xử lý: secret_api_key=private',
    ];
    for (final error in errors) {
      for (final text in [
        userErrorMessage(error),
        translateDbError(error),
        translateAuthError(error)
      ]) {
        expect(
            text,
            isNot(matches(RegExp(
                r'PGRST|schema|backend|Supabase|RPC|\.sql|api_key|Exception|public\.',
                caseSensitive: false))));
      }
    }
  });
  test('safe business validation and permission feedback stay useful', () {
    expect(
        userErrorMessage(const PostgrestException(
            message: 'Thiếu chỉ số điện', code: 'P0001')),
        'Thiếu chỉ số điện');
    expect(
        userErrorMessage(const PostgrestException(
            message: 'SQL permission denied', code: '42501')),
        contains('không có quyền'));
    expect(
        userErrorMessage(const FunctionException(
            status: 400,
            details: {'error': 'Số tiền vượt quá số dư hóa đơn.'})),
        'Số tiền vượt quá số dư hóa đơn.');
  });
}
