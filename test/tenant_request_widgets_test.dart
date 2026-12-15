import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/rooms/data/picked_image.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/application/request_evidence_providers.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/application/tenant_requests_providers.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/data/tenant_request_portal_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/data/tenant_requests_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/request_evidence.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/tenant_request.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/presentation/tenant_requests_page.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/presentation/widgets/request_evidence_gallery.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_portal_request_section.dart';

TenantRequest exampleRequest({
  List<String> photos = const [],
  TenantRequestStatus status = TenantRequestStatus.new_,
  TenantRequestFeedback? feedback,
}) =>
    TenantRequest(
      id: 'r',
      contractId: 'c',
      roomCode: 'P1',
      category: TenantRequestCategory.repair,
      description: 'Vòi nước rò rỉ',
      status: status,
      createdAt: DateTime.utc(2026, 11, 6),
      updatedAt: DateTime.utc(2026, 11, 6, 1),
      landlordNote: 'Đã hẹn thợ',
      photoPaths: photos,
      feedback: feedback,
    );

class OwnerFake extends TenantRequestsRepository {
  OwnerFake(super.client);
  final queries = <TenantRequestQuery>[];
  @override
  Future<TenantRequestPage> fetchRequests(String propertyId,
      {TenantRequestQuery query = const TenantRequestQuery()}) async {
    queries.add(query);
    return TenantRequestPage([exampleRequest()], 43);
  }

  @override
  Future<TenantRequestCounts> fetchCounts(String propertyId) async =>
      const TenantRequestCounts(newCount: 2, inProgress: 1, resolved: 3);
  bool failReply = false;
  String? reply;
  TenantRequestStatus? status;
  DateTime? expectedVersion;
  Completer<void>? pending;
  @override
  Future<void> updateReply({
    required String requestId,
    required DateTime expectedUpdatedAt,
    required String reply,
  }) async {
    if (failReply) {
      throw const TenantRequestValidationException(
        'Yêu cầu vừa được người khác cập nhật.',
      );
    }
    this.reply = reply;
    expectedVersion = expectedUpdatedAt;
  }

  @override
  Future<void> updateStatus({
    required String requestId,
    required DateTime expectedUpdatedAt,
    required TenantRequestStatus status,
  }) async {
    this.status = status;
    expectedVersion = expectedUpdatedAt;
    await pending?.future;
  }
}

class TenantFake extends TenantRequestPortalRepository {
  TenantFake(super.client);
  bool fail = false;
  bool failFeedback = false;
  Completer<String>? pending;
  final ids = <String>[];
  final photoCounts = <int>[];
  int? feedbackRating;
  String? feedbackComment;
  List<TenantRequest> historyRows = [];
  @override
  Future<PortalRequestHistory> history(
    PortalRequestIdentity identity, {
    int page = 0,
  }) async =>
      PortalRequestHistory(
        TenantRequestPage(historyRows, historyRows.length),
        canSubmit: true,
      );
  @override
  Future<String> submit({
    required PortalRequestIdentity identity,
    required String clientRequestId,
    required TenantRequestCategory category,
    required String description,
    required List<PickedImage> photos,
    void Function(int done, int total)? onProgress,
  }) async {
    ids.add(clientRequestId);
    photoCounts.add(photos.length);
    if (fail) {
      throw const TenantRequestValidationException('Mất kết nối. Hãy thử lại.');
    }
    if (pending != null) return pending!.future;
    return 'Đã gửi thành công';
  }

  @override
  Future<void> submitFeedback({
    required String requestId,
    required int rating,
    String? comment,
  }) async {
    if (failFeedback) {
      throw const TenantRequestValidationException('Mất kết nối.');
    }
    feedbackRating = rating;
    feedbackComment = comment;
  }
}

void main() {
  late SupabaseClient client;
  late OwnerFake owner;
  late TenantFake tenant;
  late ProviderContainer container;
  final png = PickedImage(
    bytes: base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jU1kAAAAASUVORK5CYII=',
    ),
    filename: 'minh_chung.png',
    mimeType: 'image/png',
  );
  setUp(() {
    client = SupabaseClient('https://example.invalid', 'test-anon');
    owner = OwnerFake(client);
    tenant = TenantFake(client);
    container = ProviderContainer(
      overrides: [
        currentPropertyProvider.overrideWithValue(Property(
            id: 'p',
            name: 'Test',
            ownerId: 'u',
            defaultBillingDay: 1,
            defaultDueDay: 10,
            currency: 'VND',
            createdAt: DateTime(2026),
            waterBillingMethod: WaterBillingMethod.perM3,
            tenantPortalShowBilling: true,
            tenantPortalAllowRequests: true)),
        canManageProvider.overrideWithValue(true),
        tenantRequestsRepositoryProvider.overrideWithValue(owner),
        tenantRequestPortalRepositoryProvider.overrideWithValue(tenant),
        requestEvidencePickerProvider.overrideWithValue(
          ({required bool camera, required int remaining}) async => [png],
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await client.dispose();
  });
  Future<void> mount(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget portal({bool allow = true}) => TenantPortalRequestSection(
        contractId: 'c',
        roomCode: 'P1',
        phone: '0900000001',
        allowSubmit: allow,
      );
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> draft(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField), 'Vòi nước rò rỉ');
    await tapVisible(tester, find.text('Chọn ảnh (0/5)'));
  }

  testWidgets('debounced search cannot overwrite a newer status filter',
      (tester) async {
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: TenantRequestsPage())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'P1');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Đang xử lý'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(owner.queries.last.status, TenantRequestStatus.inProgress);
    expect(owner.queries.last.search, 'P1');
  });
  testWidgets(
      'paging keeps filters and selecting another status resets to first page',
      (tester) async {
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: TenantRequestsPage())));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sau'));
    await tester.pumpAndSettle();
    expect(owner.queries.last.page, 1);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Đã xử lý'));
    await tester.pumpAndSettle();
    expect(owner.queries.last.page, 0);
    expect(owner.queries.last.status, TenantRequestStatus.resolved);
  });
  testWidgets('staff can read request but has no management controls', (
    tester,
  ) async {
    await mount(
      tester,
      TenantRequestCard(
        request: exampleRequest(),
        canManage: false,
        onChanged: () {},
      ),
    );
    expect(find.text('Vòi nước rò rỉ'), findsOneWidget);
    expect(find.text('Tiếp nhận xử lý'), findsNothing);
    expect(find.text('Phản hồi người thuê'), findsNothing);
    expect(find.text('Đã xử lý'), findsNothing);
  });
  testWidgets(
    'status action locks while saving and passes the current version',
    (tester) async {
      owner.pending = Completer<void>();
      var refreshed = 0;
      await mount(
        tester,
        TenantRequestCard(
          request: exampleRequest(),
          canManage: true,
          onChanged: () => refreshed++,
        ),
      );
      await tester.tap(find.text('Tiếp nhận xử lý'));
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Tiếp nhận xử lý'),
            )
            .onPressed,
        isNull,
      );
      expect(owner.expectedVersion, exampleRequest().version);
      owner.pending!.complete();
      await tester.pumpAndSettle();
      expect(refreshed, 1);
    },
  );
  testWidgets('reply error keeps typed response and dialog open', (
    tester,
  ) async {
    owner.failReply = true;
    await mount(tester, RequestReplyDialog(request: exampleRequest()));
    await tester.enterText(find.byType(TextField), 'Thợ sẽ đến lúc 9 giờ');
    await tester.tap(find.text('Lưu phản hồi'));
    await tester.pumpAndSettle();
    expect(find.text('Yêu cầu vừa được người khác cập nhật.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Thợ sẽ đến lúc 9 giờ',
    );
  });
  testWidgets(
    'tenant selects, previews and removes evidence before submitting',
    (tester) async {
      await mount(tester, portal());
      await draft(tester);
      expect(find.text('minh_chung.png'), findsOneWidget);
      expect(find.text('Chọn ảnh (1/5)'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('Bỏ ảnh 1'));
      expect(find.text('minh_chung.png'), findsNothing);
      expect(find.text('Chọn ảnh (0/5)'), findsOneWidget);
    },
  );
  testWidgets(
    'failed submission keeps text/photos and retry uses the SAME idempotency id',
    (tester) async {
      tenant.fail = true;
      await mount(tester, portal());
      await draft(tester);
      await tapVisible(tester, find.text('Gửi yêu cầu'));
      expect(find.text('Mất kết nối. Hãy thử lại.'), findsOneWidget);
      expect(find.text('minh_chung.png'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        'Vòi nước rò rỉ',
      );
      tenant.fail = false;
      await tapVisible(tester, find.text('Gửi yêu cầu'));
      expect(tenant.ids.length, 2);
      expect(tenant.ids[0], tenant.ids[1]);
      expect(tenant.photoCounts, [1, 1]);
      expect(find.text('Đã gửi thành công'), findsOneWidget);
      expect(find.text('minh_chung.png'), findsNothing);
    },
  );
  testWidgets('editing failed draft creates a new submission identity', (
    tester,
  ) async {
    tenant.fail = true;
    await mount(tester, portal());
    await tester.enterText(find.byType(TextFormField), 'Vòi nước rò rỉ');
    await tapVisible(tester, find.text('Gửi yêu cầu'));
    await tester.enterText(
      find.byType(TextFormField),
      'Bổ sung: vòi nước nhà tắm bị rò',
    );
    await tapVisible(tester, find.text('Gửi yêu cầu'));
    expect(tenant.ids[0], isNot(tenant.ids[1]));
  });
  testWidgets('empty or too-short description makes no submission', (
    tester,
  ) async {
    await mount(tester, portal());
    await tapVisible(tester, find.text('Gửi yêu cầu'));
    expect(tenant.ids, isEmpty);
    expect(find.text('Nội dung phải từ 5 đến 2.000 ký tự.'), findsOneWidget);
  });
  testWidgets('disabled new requests still show tenant history and response', (
    tester,
  ) async {
    tenant.historyRows = [exampleRequest()];
    await mount(tester, portal(allow: false));
    expect(find.text('Gửi yêu cầu'), findsNothing);
    expect(find.text('Vòi nước rò rỉ'), findsOneWidget);
    expect(find.text('Phản hồi của chủ nhà trọ: Đã hẹn thợ'), findsOneWidget);
  });
  testWidgets('resolved request accepts one optional tenant rating', (
    tester,
  ) async {
    tenant.historyRows = [
      exampleRequest(status: TenantRequestStatus.resolved),
    ];
    await mount(tester, portal());
    await tapVisible(tester, find.text('5 sao'));
    final comment = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Góp ý thêm (không bắt buộc)',
    );
    await tester.enterText(comment, 'Đã sửa rất nhanh');
    await tapVisible(tester, find.text('Gửi đánh giá'));
    expect(tenant.feedbackRating, 5);
    expect(tenant.feedbackComment, 'Đã sửa rất nhanh');
    expect(find.text('Cảm ơn bạn đã gửi phản hồi.'), findsOneWidget);
  });
  testWidgets(
    'missing photos show a recoverable error rather than disappearing',
    (tester) async {
      var attempts = 0;
      final key = EvidenceGalleryKey(['missing.jpg']);
      final photoContainer = ProviderContainer(
        overrides: [
          requestEvidenceUrlsProvider(key).overrideWith((ref) async {
            attempts++;
            throw const TenantRequestValidationException('Không tải được ảnh.');
          }),
        ],
      );
      addTearDown(photoContainer.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: photoContainer,
          child: const MaterialApp(
            home: Scaffold(
              body: RequestEvidenceGallery(paths: ['missing.jpg']),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa tải được ảnh. '), findsOneWidget);
      await tester.tap(find.text('Tải lại ảnh'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
    },
  );
  testWidgets('form and evidence controls fit a narrow mobile viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester, portal());
    await draft(tester);
    expect(tester.takeException(), isNull);
  });
}
