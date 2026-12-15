import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/auth/domain/tenant_phone.dart';

void main() {
  test('local and international Vietnamese mobile logins use one identity', () {
    for (final phone in [
      '0900000001',
      '+84 900 000 001',
      '84900000001',
      '090-000-0001'
    ]) {
      expect(normalizeTenantPhone(phone), '84900000001');
    }
  });
  test('invalid or non-mobile identities are rejected', () {
    for (final phone in [
      '',
      'abc0900000001',
      '090000000',
      '09000000011',
      '0241234567'
    ]) {
      expect(normalizeTenantPhone(phone), isNull);
    }
  });
}
