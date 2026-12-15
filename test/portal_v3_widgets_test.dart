import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/billing/domain/payment_info.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_data.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_invoice_dialog.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/data/request_thread_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/tenant_request.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/presentation/request_thread_dialog.dart';

const _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

class FakeThread extends RequestThreadRepository {
  FakeThread()
      : super(SupabaseClient('https://example.invalid', 'k',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  final posted = <String>[];
  final attempts = <String?>[];
  bool failPost = false;
  @override
  Future<List<RequestMessage>> thread(String requestId) async => [
        RequestMessage(
            id: '1',
            authorKind: 'landlord',
            authorName: 'Chủ trọ / Quản lý',
            body: 'Chiều nay thợ sang',
            createdAt: DateTime(2026, 11, 12, 9)),
        for (final p in posted)
          RequestMessage(
              id: p,
              authorKind: 'tenant',
              authorName: 'Binh',
              body: p,
              createdAt: DateTime(2026, 11, 12, 10)),
      ];
  @override
  Future<void> post(String requestId, String body, {String? clientId}) async {
    attempts.add(clientId);
    if (failPost) {
      throw const PostgrestException(
          message: 'Yêu cầu đã xử lý xong. Hãy gửi yêu cầu mới nếu cần.',
          code: 'P0001');
    }
    posted.add(body);
  }
}

class PendingThread extends FakeThread {
  final completion = Completer<void>();
  int calls = 0;
  @override
  Future<void> post(String requestId, String body, {String? clientId}) async {
    calls++;
    await completion.future;
  }
}

class LostReplyThread extends FakeThread {
  String? savedAttempt;
  @override
  Future<void> post(String requestId, String body, {String? clientId}) async {
    attempts.add(clientId);
    if (savedAttempt == clientId) return;
    savedAttempt = clientId;
    posted.add(body);
    throw const FormatException('Connection lost after commit');
  }
}

void main() {
  testWidgets(
      'support retry reuses the same identity after the server saved a message',
      (tester) async {
    final fake = LostReplyThread();
    await tester.pumpWidget(ProviderScope(
      overrides: [requestThreadRepositoryProvider.overrideWithValue(fake)],
      child: const MaterialApp(
        home: Scaffold(
            body: RequestThreadDialog(
                requestId: 'r',
                title: 'Sửa điện',
                status: TenantRequestStatus.inProgress)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Nhờ kiểm tra giúp');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.posted.length, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Nhờ kiểm tra giúp');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.attempts.length, 2);
    expect(fake.attempts[0], isNotNull);
    expect(fake.attempts[0], fake.attempts[1]);
    expect(fake.posted.length, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('invoice dialog shows bank info, QR and the equal split',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final invoice = TenantPortalInvoice.fromJson({
      'id': 'i',
      'period_month': '2026-11-01',
      'due_date': '2026-11-30',
      'subtotal': 1000000,
      'previous_balance': 0,
      'total': 1000000,
      'paid_amount': 0,
      'status': 'issued',
      'items': [
        {
          'item_type': 'rent',
          'description': 'Tiền thuê',
          'quantity': 1,
          'unit_price': 1000000,
          'amount': 1000000
        }
      ],
    });
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => TenantInvoiceDialog(
                          invoice: invoice,
                          roomCode: 'VIP6',
                          propertyName: 'Nhà A',
                          tenantNames: 'Binh, Lan',
                          occupantCount: 2,
                          showReceipts: true,
                          payment: const PaymentInfo(
                              bankName: 'VCB',
                              accountNumber: '0123456789',
                              transferNote: 'Phong {room} {period}',
                              qrImage: _png),
                        )),
                child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0123456789'), findsNothing);
    await tester.ensureVisible(find.text('Chuyển khoản'));
    await tester.tap(find.text('Chuyển khoản'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0123456789'), findsOneWidget);
    expect(find.textContaining('Phong VIP6 Tháng 11/2026'), findsOneWidget);
    expect(find.textContaining('Chia đều 2 người ở'), findsOneWidget);
    expect(find.text('Tải ảnh hóa đơn về'), findsOneWidget);
    expect(find.text('Lịch sử biên lai'), findsOneWidget);
    expect(find.text('In / Lưu PDF'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.ensureVisible(find.text('Phóng to QR'));
    await tester.tap(find.text('Phóng to QR'));
    await tester.pumpAndSettle();
    expect(find.text('QR chuyển khoản'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.text('Đóng').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tải ảnh biên lai lên'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chọn/chụp ảnh'), findsOneWidget);
  });

  testWidgets('conversation shows messages, steps, sends and explains refusals',
      (tester) async {
    final fake = FakeThread();
    await tester.pumpWidget(ProviderScope(
        overrides: [requestThreadRepositoryProvider.overrideWithValue(fake)],
        child: const MaterialApp(
            home: Scaffold(
                body: RequestThreadDialog(
                    requestId: 'r',
                    title: 'Hỏng vòi nước',
                    status: TenantRequestStatus.inProgress)))));
    await tester.pumpAndSettle();
    expect(find.text('Chiều nay thợ sang'), findsOneWidget);
    expect(find.text('Đang xử lý'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Cảm ơn anh');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(fake.posted, isEmpty);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Cảm ơn anh\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.posted, ['Cảm ơn anh']);
    expect(find.text('Cảm ơn anh'), findsOneWidget);

    fake.failPost = true;
    await tester.enterText(find.byType(TextField), 'Thêm nữa');
    await tester.tap(find.text('Gửi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('đã xử lý xong'), findsOneWidget);
    expect(fake.posted.length, 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.textContaining('đã xử lý xong'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Thêm nữa');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('read-only viewers get no message box', (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          requestThreadRepositoryProvider.overrideWithValue(FakeThread())
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: RequestThreadDialog(
                    requestId: 'r',
                    title: 'x',
                    status: TenantRequestStatus.new_,
                    canPost: false)))));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Gửi'), findsNothing);
  });

  testWidgets(
      'closing a pending conversation is safe and repeated Enter stays single-send',
      (tester) async {
    final fake = PendingThread();
    await tester.pumpWidget(ProviderScope(
      overrides: [requestThreadRepositoryProvider.overrideWithValue(fake)],
      child: const MaterialApp(
        home: Scaffold(
          body: RequestThreadDialog(
            requestId: 'r',
            title: 'Sửa vòi nước',
            status: TenantRequestStatus.inProgress,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Nhờ anh kiểm tra giúp');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(fake.calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    fake.completion.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
