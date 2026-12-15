import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/application/payment_info_providers.dart';
import 'package:quan_li_nha_tro/features/billing/domain/payment_info.dart';
import 'package:quan_li_nha_tro/features/expenses/presentation/payment_settings_panel.dart';

void main() {
  testWidgets('empty payment settings explain scope and allow QR upload',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          paymentInfoProvider('a')
              .overrideWith((ref) async => const PaymentInfo()),
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: PaymentSettingsPanel(
                    propertyId: 'a',
                    propertyName: 'Nhà A',
                    canManage: true)))));
    await tester.pumpAndSettle();
    expect(find.text('Chưa cấu hình tài khoản nhận tiền'), findsOneWidget);
    expect(find.text('Thêm tài khoản & tải QR'), findsOneWidget);
    expect(
        find.textContaining('Dùng chung cho tất cả hóa đơn'), findsOneWidget);
  });

  testWidgets('payment settings change with the selected property on mobile',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==';
    Widget app(String id) => ProviderScope(
            overrides: [
              paymentInfoProvider('a').overrideWith((ref) async => PaymentInfo(
                  bankName: 'VCB',
                  accountNumber: '111111',
                  accountHolder: 'NGUYEN A',
                  qrImage:
                      'data:image/png;base64,${base64Encode(base64Decode(png))}')),
              paymentInfoProvider('b').overrideWith(
                  (ref) async => const PaymentInfo(accountNumber: '222222')),
            ],
            child: MaterialApp(
                home: Scaffold(
                    body: PaymentSettingsPanel(
                        key: ValueKey(id),
                        propertyId: id,
                        propertyName: id,
                        canManage: true))));
    await tester.pumpWidget(app('a'));
    await tester.pumpAndSettle();
    expect(find.text('Số tài khoản: 111111'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(app('b'));
    await tester.pumpAndSettle();
    expect(find.text('Số tài khoản: 111111'), findsNothing);
    expect(find.text('Số tài khoản: 222222'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff cannot load management payment information',
      (tester) async {
    var fetched = false;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          paymentInfoProvider('a').overrideWith((ref) async {
            fetched = true;
            return const PaymentInfo(accountNumber: 'private');
          }),
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: PaymentSettingsPanel(
                    propertyId: 'a',
                    propertyName: 'Nhà A',
                    canManage: false)))));
    await tester.pumpAndSettle();
    expect(fetched, isFalse);
    expect(find.textContaining('Chỉ chủ trọ hoặc quản lý'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
  });

  testWidgets('failed payment load can be retried', (tester) async {
    var calls = 0;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          paymentInfoProvider('a').overrideWith((ref) async {
            if (++calls == 1) throw Exception('network');
            return const PaymentInfo(accountNumber: '123456');
          }),
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: PaymentSettingsPanel(
                    propertyId: 'a',
                    propertyName: 'Nhà A',
                    canManage: true)))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tải lại'));
    await tester.pumpAndSettle();
    expect(find.text('Số tài khoản: 123456'), findsOneWidget);
  });
}
