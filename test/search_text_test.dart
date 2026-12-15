import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/utils/search_text.dart';

void main() {
  test(
      'Vietnamese search supports accents, plain typing and decomposed characters',
      () {
    expect(
        normalizeSearchText('  ĐIỆN   NƯỚC & Hóa đơn '), 'dien nuoc & hoa don');
    expect(
        normalizeSearchText('Người thuê')
            .contains(normalizeSearchText('nguoi thue')),
        isTrue);
    expect(normalizeSearchText('Ho\u0301a'), 'hoa');
  });
}
