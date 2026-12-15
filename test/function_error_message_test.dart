import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/utils/user_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('403 from account function keeps the specific business reason', () {
    const reason =
        'Người thuê cần có SĐT di động Việt Nam hợp lệ và đang ở trong hợp đồng.';
    expect(
        userErrorMessage(
            const FunctionException(status: 403, details: {'error': reason})),
        reason);
  });
  test('data-changed conflict is shown instead of the generic fallback', () {
    const msg = 'Dữ liệu hợp đồng đã thay đổi. Hãy tải lại và thử lại.';
    expect(
        userErrorMessage(
            const FunctionException(status: 409, details: {'error': msg})),
        msg);
  });
  test('403 without detail and technical text stay generic', () {
    expect(userErrorMessage(const FunctionException(status: 403)),
        'Bạn không có quyền thực hiện thao tác này.');
    expect(
        userErrorMessage(
            const FunctionException(
                status: 500, details: {'error': 'Could not find RPC tenant_x'}),
            fallback: 'x'),
        'x');
  });
}
