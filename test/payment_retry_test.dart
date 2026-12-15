import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/utils/operation_identity.dart';

void main() {
  test('payment retry keeps identity until the payload changes', () {
    final attempt = OperationIdentity();
    final a = attempt.forPayload(['invoice', 100, 'cash', '2026-01-01', null]);
    expect(attempt.forPayload(['invoice', 100, 'cash', '2026-01-01', null]), a);
    expect(attempt.forPayload(['invoice', 101, 'cash', '2026-01-01', null]),
        isNot(a));
    expect(
        a,
        matches(RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });
}
