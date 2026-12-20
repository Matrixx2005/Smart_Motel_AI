import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:quan_li_nha_tro/features/billing/application/billing_providers.dart';
import 'package:quan_li_nha_tro/features/billing/data/billing_repository.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_correction.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_sheet.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_type.dart';
import 'package:quan_li_nha_tro/features/billing/domain/property_rate.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/billing_page.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/meter_entry_tab.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/widgets/meter_correction_dialog.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/core/utils/user_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SavedReading {
  const SavedReading(this.room, this.type, this.value, this.start);
  final String room;
  final MeterType type;
  final double value;
  final double? start;
}

class CorrectionCall {
  const CorrectionCall(
      this.room, this.start, this.end, this.reason, this.apply);
  final String room;
  final double? start;
  final double end;
  final String? reason;
  final bool apply;
}

/// Ảnh đồng hồ đã gắn, đặt trước khi mount.
var fakePhotos = <String, String>{};

class FakeBilling extends BillingRepository {
  FakeBilling({this.frozenRooms = const {}})
      : super(SupabaseClient('https://example.invalid', 'k',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));

  /// Phòng mà chỉ số đã dùng trong hóa đơn và người dùng không phải chủ trọ.
  final Set<String> frozenRooms;

  /// Phòng có hóa đơn bị tính lại khi sửa chỉ số.
  final invoicedRooms = {'C1'};
  final saved = <SavedReading>[];
  final corrections = <CorrectionCall>[];
  final settings = <({int? electricity, int? water})>[];

  @override
  Future<void> saveBillingSettings(
      {required String propertyId,
      required WaterBillingMethod method,
      required DateTime effectiveFrom,
      int? electricityPrice,
      int? waterPrice,
      int? waterPerPerson,
      int? waterFlat}) async {
    settings.add((electricity: electricityPrice, water: waterPrice));
  }

  List<PropertyRate> rates = const [];
  @override
  Future<List<PropertyRate>> fetchRateHistory(String propertyId) async => rates;

  List<MissingMeterInvoice> missing = const [];
  final fillCalls = <bool>[];
  @override
  Future<List<MissingMeterInvoice>> fillMissingMeterLines(
      {required String propertyId, bool apply = false}) async {
    fillCalls.add(apply);
    final result = missing;
    if (apply) missing = const [];
    return result;
  }

  @override
  Future<Map<String, String>> fetchMeterPhotos(
          {required String propertyId, required DateTime period}) async =>
      fakePhotos;

  /// Hóa đơn đã lập còn tính giá cũ, và các lần gọi tính lại (apply).
  List<RepriceInvoice> stale = const [];
  final repriceCalls = <bool>[];

  @override
  Future<List<RepriceInvoice>> repriceMeterInvoices(
      {required String propertyId,
      required DateTime from,
      bool apply = false}) async {
    repriceCalls.add(apply);
    return stale;
  }

  @override
  Future<void> saveMeterReading({
    required String roomId,
    required MeterType type,
    required DateTime periodMonth,
    required double value,
    double? startValue,
    bool clearStart = false,
  }) async {
    if (frozenRooms.contains(roomId)) {
      throw const PostgrestException(
          code: 'P0001',
          message: 'Chỉ số đã dùng trong hóa đơn phát hành. '
              'Đối soát hóa đơn trước khi sửa hoặc xóa.');
    }
    saved.add(SavedReading(roomId, type, value, startValue));
  }

  @override
  Future<MeterCorrectionResult> correctMeterReading({
    required String roomId,
    required MeterType type,
    required DateTime periodMonth,
    required double endValue,
    double? startValue,
    String? reason,
    bool apply = false,
  }) async {
    if (frozenRooms.contains(roomId)) {
      throw const PostgrestException(
          code: 'P0001',
          message: 'Chỉ chủ trọ được sửa chỉ số đã lập hóa đơn.');
    }
    corrections
        .add(CorrectionCall(roomId, startValue, endValue, reason, apply));
    final start = startValue ?? 10;
    return MeterCorrectionResult(
      type: type,
      periodMonth: periodMonth,
      oldStart: 10,
      oldEnd: 20,
      newStart: start,
      newEnd: endValue,
      manualStart: false,
      applied: apply,
      invoices: [
        if (invoicedRooms.contains(roomId))
          MeterCorrectionInvoice(
            invoiceId: 'inv-$roomId',
            periodMonth: periodMonth,
            unitPrice: 3500,
            oldQuantity: 10,
            newQuantity: endValue - start,
            oldTotal: 1035000,
            newTotal: 1000000 + ((endValue - start) * 3500).round(),
            paidAmount: 1035000,
          ),
      ],
    );
  }
}

MeterSheetRow row(String id,
        {double? previous,
        double? current,
        bool locked = false,
        int edits = 0}) =>
    MeterSheetRow(
      roomId: id,
      roomCode: id,
      floor: 1,
      locked: locked,
      meters: {
        for (final type in MeterType.values)
          type: MeterSheetCell(
            type: type,
            previousValue: previous,
            previousPeriod: previous == null ? null : DateTime(2026, 10),
            currentValue: current,
            editCount: edits,
            lastEdit: edits == 0
                ? null
                : MeterEditNote(
                    reason: 'Đọc sai đồng hồ',
                    by: 'Chủ trọ',
                    at: DateTime(2026, 12, 5)),
          ),
      },
    );

PropertyRate rate(MeterType type, int price) => PropertyRate(
    id: type.dbValue,
    propertyId: 'p',
    meterType: type,
    unitPrice: price,
    effectiveFrom: DateTime(2026));

final _capture = GlobalKey();
late WidgetTester tester_;

void main() {
  setUpAll(() async {
    for (final e in {
      'Geist': 'assets/fonts/Geist.ttf',
      'MaterialSymbolsOutlined': 'assets/fonts/MaterialSymbolsOutlined.ttf',
    }.entries) {
      await (FontLoader(e.key)..addFont(rootBundle.load(e.value))).load();
    }
  });

  Future<FakeBilling> mount(WidgetTester tester,
      {WaterBillingMethod water = WaterBillingMethod.perM3,
      Size size = const Size(1280, 900),
      bool owner = false,
      Set<String> frozenRooms = const {},
      List<MeterUsage> usage = const []}) async {
    tester_ = tester;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final property = Property(
      id: 'p',
      name: 'Test',
      ownerId: 'u',
      defaultBillingDay: 1,
      defaultDueDay: 10,
      currency: 'VND',
      createdAt: DateTime(2026),
      tenantPortalShowBilling: true,
      tenantPortalAllowRequests: true,
      waterBillingMethod: water,
      waterPricePerPerson: 100000,
    );
    final fake = FakeBilling(frozenRooms: frozenRooms);
    final now = normalizePeriod(DateTime.now());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentPropertyProvider.overrideWithValue(property),
        canManageProvider.overrideWithValue(true),
        isOwnerProvider.overrideWithValue(owner),
        meterCorrectionsProvider.overrideWith((ref, key) async => const []),
        billingRepositoryProvider.overrideWithValue(fake),
        currentElectricityRateProvider.overrideWith(
            (ref, period) async => rate(MeterType.electricity, 3500)),
        currentWaterRateProvider
            .overrideWith((ref, period) async => rate(MeterType.water, 15000)),
        meterSheetProvider.overrideWith((ref, period) async => period == now
            ? [
                row('A1', previous: 100),
                row('A2', previous: 50, current: 80, edits: 1),
                row('B1'),
                row('C1', previous: 10, current: 20, locked: true),
              ]
            : [row('A1', previous: 1, current: period.month * 100.0)]),
        meterUsageProvider.overrideWith((ref, range) async => usage),
        invoicesForPeriodProvider.overrideWith((ref, period) async => []),
        outstandingInvoicesProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp(
          theme: AppTheme.arcticLight,
          home: RepaintBoundary(key: _capture, child: const BillingPage())),
    ));
    await tester.pumpAndSettle();
    return fake;
  }

  Future<void> screenshot(WidgetTester tester, String name,
      {Finder? of}) async {
    if (Platform.environment['UPDATE_UI_PREVIEWS'] != '1') return;
    await tester.runAsync(() async {
      RenderObject? node = of == null
          ? _capture.currentContext!.findRenderObject()
          : tester.renderObject(of);
      while (node != null && node is! RenderRepaintBoundary) {
        node = node.parent;
      }
      final boundary = node! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/ui_review/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Finder end(String room) => find.byKey(ValueKey('meter-end-$room'));
  TextField start(String room) =>
      tester_.widget<TextField>(find.byKey(ValueKey('meter-start-$room')));

  testWidgets('last month end becomes this month start, usage is live',
      (tester) async {
    final fake = await mount(tester);
    // A1: start auto-filled from October's end, nothing typed yet.
    expect(find.text('Cuối T10/2026'), findsWidgets);
    expect(find.text('80 kWh'), findsNothing);
    await tester.enterText(end('A1'), '180');
    await tester.pump();
    expect(find.text('80 kWh'), findsOneWidget);
    expect(find.text('280.000đ'), findsOneWidget);
    expect(find.text('1 phòng chưa lưu'), findsOneWidget);

    // Going backwards is caught before saving.
    await tester.enterText(end('A1'), '90');
    await tester.pumpAndSettle();
    expect(find.text('Số cuối nhỏ hơn số đầu'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    expect(fake.saved, isEmpty);

    await tester.enterText(end('A1'), '180,5');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    expect(fake.saved.single.room, 'A1');
    expect(fake.saved.single.value, 180.5);
    expect(fake.saved.single.start, isNull);
    expect(fake.saved.single.type, MeterType.electricity);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'price settings show the current price so it can be changed again',
      (tester) async {
    final fake = await mount(tester);
    await tester.tap(find.byTooltip('Cài đặt giá điện/nước'));
    await tester.pumpAndSettle();
    final elec = find.byKey(const ValueKey('billing-electricity-price'));
    final water = find.byKey(const ValueKey('billing-water-price'));
    expect(tester.widget<TextField>(elec).controller!.text, '3.500');
    expect(tester.widget<TextField>(water).controller!.text, '15.000');

    // Only the changed price is saved as a new rate.
    await tester.enterText(elec, '4000');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(fake.settings.single.electricity, 4000);
    expect(fake.settings.single.water, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('price typed as 4.000 saves 4000 and confirms with a message',
      (tester) async {
    final fake = await mount(tester);
    await tester.tap(find.byTooltip('Cài đặt giá điện/nước'));
    await tester.pumpAndSettle();
    final elec = find.byKey(const ValueKey('billing-electricity-price'));
    await tester.enterText(elec, 'abc');
    await tester.pump();
    expect(tester.widget<TextField>(elec).controller!.text, '');
    await tester.enterText(elec, '4000');
    await tester.pump();
    expect(tester.widget<TextField>(elec).controller!.text, '4.000');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(fake.settings.single.electricity, 4000);
    // A manager is not asked to reprice issued invoices.
    expect(fake.repriceCalls, isEmpty);
    expect(find.textContaining('Đã lưu cài đặt giá áp dụng từ kỳ'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner is offered to reprice invoices issued at the old price',
      (tester) async {
    final fake = await mount(tester, owner: true);
    final now = normalizePeriod(DateTime.now());
    fake.stale = [
      RepriceInvoice(
        invoiceId: 'i1',
        roomCode: 'A1',
        periodMonth: now,
        oldTotal: 1035000,
        newTotal: 1040000,
        paidAmount: 0,
        blocked: false,
        lines: const [
          RepriceLine(
              type: MeterType.electricity,
              quantity: 10,
              oldPrice: 3500,
              newPrice: 4000),
        ],
      ),
      RepriceInvoice(
        invoiceId: 'i2',
        roomCode: 'B1',
        periodMonth: now,
        oldTotal: 1035000,
        newTotal: 1030000,
        paidAmount: 1035000,
        blocked: true,
        lines: const [],
      ),
    ];
    await tester.tap(find.byTooltip('Cài đặt giá điện/nước'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('billing-electricity-price')), '4.000');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Hóa đơn đang tính giá cũ'), findsOneWidget);
    expect(find.textContaining('Không tính lại được'), findsOneWidget);
    await screenshot(tester, 'reprice_invoices_dialog',
        of: find.byType(AlertDialog).last);
    await tester.tap(find.byKey(const ValueKey('reprice-apply')));
    await tester.pumpAndSettle();
    expect(fake.repriceCalls, [false, true]);
    expect(find.text('Đã lưu giá và tính lại 1 hóa đơn theo giá mới.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a first reading asks for the start; the start is editable',
      (tester) async {
    final fake = await mount(tester);
    await screenshot(tester, 'meter_entry_desktop');
    // Start is prefilled from last month's end, and stays editable.
    expect(start('A1').controller!.text, '100');
    expect(start('A1').enabled, isTrue);
    expect(start('B1').controller!.text, '');
    // Only the owner may touch a reading used by an issued invoice.
    expect(tester.widget<TextField>(end('C1')).enabled, isFalse);
    expect(start('C1').enabled, isFalse);
    expect(
        find.byTooltip(
            'Đã phát hành hóa đơn kỳ này — chỉ chủ trọ được chỉnh sửa'),
        findsOneWidget);
    await tester.enterText(end('B1'), '40');
    await tester.pump();
    expect(find.text('Cần nhập số đầu kỳ'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('meter-start-B1')), '12');
    await tester.pump();
    expect(find.text('28 kWh'), findsOneWidget);
    // Meter replacement on A1: type a start of its own.
    await tester.enterText(find.byKey(const ValueKey('meter-start-A1')), '0');
    await tester.pump();
    expect(find.text('Nhập tay'), findsOneWidget);
    await tester.enterText(end('A1'), '7');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    final byRoom = {for (final s in fake.saved) s.room: s};
    expect(byRoom['B1']!.start, 12);
    expect(byRoom['A1']!.start, 0);
    expect(byRoom['A1']!.value, 7);
    expect(byRoom.containsKey('C1'), isFalse);
  });

  testWidgets('typing 12 and backspace does not duplicate digits',
      (tester) async {
    await mount(tester);
    final field = end('A1');
    await tester.tap(field);
    for (final text in ['1', '12', '1', '', '12']) {
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text, selection: TextSelection.collapsed(offset: text.length)));
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, text);
    }
  });

  testWidgets('returning to a cached month shows that months readings',
      (tester) async {
    await mount(tester);
    String electricity() =>
        tester.widget<TextField>(end('A1')).controller!.text;
    expect(electricity(), '');
    await tester.tap(find.byIcon(AppIcons.chevronRight));
    await tester.pumpAndSettle();
    final next = DateTime(DateTime.now().year, DateTime.now().month + 1);
    expect(electricity(), '${next.month * 100}');
    await tester.tap(find.byIcon(AppIcons.chevronLeft));
    await tester.pumpAndSettle();
    expect(electricity(), '');
  });

  testWidgets('water has its own tab, or explains per-person billing',
      (tester) async {
    await mount(tester, size: const Size(390, 844));
    await tester.tap(find.text('Nước'));
    await tester.pumpAndSettle();
    expect(find.byType(MeterEntryTab), findsOneWidget);
    expect(find.text('Cuối T10/2026'), findsWidgets);
    await screenshot(tester, 'meter_entry_water_mobile');
    expect(tester.takeException(), isNull);

    await mount(tester, water: WaterBillingMethod.perPerson);
    await tester.tap(find.text('Nước'));
    await tester.pumpAndSettle();
    expect(find.text('Không cần nhập chỉ số nước'), findsOneWidget);
  });

  testWidgets('monthly statistics per room and for the whole house',
      (tester) async {
    final now = normalizePeriod(DateTime.now());
    final prev = DateTime(now.year, now.month - 1);
    MeterUsage u(String room, DateTime m, double start, double end) =>
        MeterUsage(
            roomId: room,
            roomCode: room,
            type: MeterType.electricity,
            period: m,
            startValue: start,
            endValue: end,
            consumption: end - start,
            unitPrice: 3500,
            amount: ((end - start) * 3500).round());
    await mount(tester, usage: [
      u('A1', prev, 0, 100),
      u('A2', prev, 0, 100),
      u('A1', now, 100, 250),
      u('A2', now, 100, 150),
    ]);
    await tester.tap(find.text('Thống kê'));
    await tester.pumpAndSettle();
    expect(find.text('200 kWh'), findsOneWidget);
    expect(find.text('▲ 0% so với T${prev.month}'), findsOneWidget);
    expect(find.text('700.000đ'), findsWidgets);
    await screenshot(tester, 'meter_stats_desktop');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Chốt tháng ${now.month}/${now.year}'), findsOneWidget);
    expect(find.text('Cả trọ'), findsNWidgets(2));
    await screenshot(tester, 'meter_stats_detail');
    expect(tester.takeException(), isNull);
  });

  testWidgets('unusual usage is flagged while typing and in statistics',
      (tester) async {
    final now = normalizePeriod(DateTime.now());
    MeterUsage u(DateTime m, double used) => MeterUsage(
        roomId: 'A1',
        roomCode: 'A1',
        type: MeterType.electricity,
        period: m,
        startValue: 0,
        endValue: used,
        consumption: used,
        unitPrice: 3500,
        amount: (used * 3500).round());
    await mount(tester, usage: [
      for (var i = 1; i <= 3; i++) u(DateTime(now.year, now.month - i), 40),
      u(now, 150),
    ]);
    await tester.enterText(end('A1'), '130');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('meter-alert-A1')), findsNothing);
    await tester.enterText(end('A1'), '200');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('meter-alert-A1')), findsOneWidget);
    expect(
        find.byTooltip('Gấp 2,5 lần trung bình 3 tháng (40 kWh). '
            'Kiểm tra lại đồng hồ hoặc rò rỉ.'),
        findsOneWidget);
    await tester.tap(find.text('Thống kê'));
    await tester.pumpAndSettle();
    expect(find.text('Cần kiểm tra T${now.month}'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-alert-A1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the price dialog lists the price history', (tester) async {
    final fake = await mount(tester);
    final now = normalizePeriod(DateTime.now());
    fake.rates = [
      rate(MeterType.electricity, 3000),
      PropertyRate(
          id: 'new',
          propertyId: 'p',
          meterType: MeterType.electricity,
          unitPrice: 3500,
          effectiveFrom: now),
      PropertyRate(
          id: 'next',
          propertyId: 'p',
          meterType: MeterType.electricity,
          unitPrice: 4000,
          effectiveFrom: DateTime(now.year, now.month + 1)),
    ];
    await tester.tap(find.byTooltip('Cài đặt giá điện/nước'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lịch sử giá'));
    await tester.tap(find.text('Lịch sử giá'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Từ ${now.month}/${now.year}: 3.500đ/kWh'),
        findsOneWidget);
    expect(find.textContaining('· đang áp dụng'), findsOneWidget);
    expect(find.textContaining('sắp áp dụng'), findsOneWidget);
    await screenshot(tester, 'rate_history', of: find.byType(AlertDialog));
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner adds electricity and water missing from invoices',
      (tester) async {
    final fake = await mount(tester, owner: true);
    fake.missing = [
      MissingMeterInvoice(
        invoiceId: 'i1',
        roomCode: 'A1',
        periodMonth: DateTime(2026, 10),
        oldTotal: 2000000,
        newTotal: 2385000,
        paidAmount: 2000000,
        lines: const [
          MissingMeterLine(
              type: MeterType.electricity,
              start: 100,
              end: 200,
              quantity: 100,
              unitPrice: 3500,
              amount: 350000),
          MissingMeterLine(
              type: MeterType.water,
              start: 10,
              end: 12,
              quantity: 2,
              unitPrice: 17500,
              amount: 35000),
        ],
      ),
      MissingMeterInvoice(
        invoiceId: 'i2',
        roomCode: 'B1',
        periodMonth: DateTime(2026, 11),
        oldTotal: 2000000,
        newTotal: 2000000,
        paidAmount: 0,
        lines: const [],
        problem: 'Thiếu số đầu kỳ tiền điện',
      ),
    ];
    await tester.tap(find.descendant(
        of: find.byType(TabBar), matching: find.text('Hóa đơn')));
    await tester.pumpAndSettle();
    expect(find.text('2 hóa đơn có chỉ số nhưng chưa tính tiền điện/nước'),
        findsOneWidget);
    expect(find.text('Đang thu thiếu khoảng 385.000đ.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('missing-meter-lines-open')));
    await tester.pumpAndSettle();
    expect(find.text('Điện: 100 → 200 = 100 kWh × 3.500đ'), findsOneWidget);
    expect(find.text('Chưa tính được: Thiếu số đầu kỳ tiền điện.'),
        findsOneWidget);
    await screenshot(tester, 'missing_meter_lines',
        of: find.byType(AlertDialog));
    await tester.tap(find.byKey(const ValueKey('missing-meter-lines-apply')));
    await tester.pumpAndSettle();
    expect(fake.fillCalls, [false, true, false]);
    expect(
        find.text('Đã bổ sung tiền điện/nước cho 1 hóa đơn.'), findsOneWidget);
    expect(find.byKey(const ValueKey('missing-meter-lines')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved meter photo can be opened from its row', (tester) async {
    fakePhotos = {'A2|electricity': 'a2/photo.jpg'};
    addTearDown(() => fakePhotos = {});
    await mount(tester);
    expect(find.byTooltip('Xem ảnh đồng hồ'), findsOneWidget);
    expect(find.byKey(const ValueKey('meter-photo-A2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing a saved reading needs a reason and is marked edited',
      (tester) async {
    final fake = await mount(tester);
    expect(find.byKey(const ValueKey('meter-edited-A2')), findsOneWidget);
    expect(find.byKey(const ValueKey('meter-edited-A1')), findsNothing);
    expect(find.byKey(const ValueKey('meter-reason-A2')), findsNothing);

    // Both the end and the start of a saved month can be changed.
    await tester.enterText(end('A2'), '85');
    await tester.enterText(find.byKey(const ValueKey('meter-start-A2')), '55');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('meter-reason-A2')), findsOneWidget);
    expect(find.text('Cần ghi lý do chỉnh sửa'), findsOneWidget);
    expect(find.text('1 phòng chưa lưu · 1 cần ghi lý do'), findsOneWidget);
    expect(find.text('30 kWh'), findsOneWidget);
    // Without a reason nothing is sent.
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    expect(fake.corrections, isEmpty);
    expect(fake.saved, isEmpty);

    await tester.enterText(
        find.byKey(const ValueKey('meter-reason-A2')), 'Ghi nhầm số');
    await tester.pumpAndSettle();
    expect(find.text('Cần ghi lý do chỉnh sửa'), findsNothing);
    await screenshot(tester, 'meter_edit_reason');
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    // No invoice depends on A2: saved without an extra question.
    expect(find.byKey(const ValueKey('meter-edit-confirm')), findsNothing);
    expect(fake.corrections.map((c) => c.apply), [false, true]);
    final applied = fake.corrections.last;
    expect(applied.room, 'A2');
    expect(applied.start, 55);
    expect(applied.end, 85);
    expect(applied.reason, 'Ghi nhầm số');
    expect(fake.saved, isEmpty);
    expect(find.textContaining('Đã chỉnh sửa 1 phòng'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner edits an invoiced reading after confirming the change',
      (tester) async {
    final fake = await mount(tester, owner: true);
    final now = normalizePeriod(DateTime.now());
    expect(tester.widget<TextField>(end('C1')).enabled, isTrue);
    await tester.enterText(end('C1'), '25');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('meter-reason-C1')), 'Ghi nhầm số');
    await tester.pumpAndSettle();
    expect(find.text('Hóa đơn kỳ này sẽ được tính lại theo số mới'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    expect(find.text('Chỉnh sửa sẽ tính lại hóa đơn'), findsOneWidget);
    expect(find.text('Phòng C1 · Hóa đơn T${now.month}/${now.year}'),
        findsOneWidget);
    expect(find.text('+17.500đ'), findsOneWidget);
    await screenshot(tester, 'meter_edit_confirm',
        of: find.byType(AlertDialog));
    // Cancelling keeps the typed values and saves nothing.
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(fake.corrections.map((c) => c.apply), [false]);
    expect(tester.widget<TextField>(end('C1')).controller!.text, '25');
    expect(find.textContaining('Chưa lưu phần chỉnh sửa'), findsOneWidget);
    // Let the notice go away before saving again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('meter-edit-confirm')));
    await tester.pumpAndSettle();
    final applied = fake.corrections.last;
    expect(applied.apply, isTrue);
    expect(applied.room, 'C1');
    expect(applied.start, 10);
    expect(applied.end, 25);
    expect(applied.reason, 'Ghi nhầm số');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused edit is shown on its row', (tester) async {
    final fake = await mount(tester, frozenRooms: {'A2'});
    await tester.enterText(end('A2'), '90');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('meter-reason-A2')), 'Ghi nhầm số');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('meter-save-all')));
    await tester.pumpAndSettle();
    expect(fake.corrections, isEmpty);
    expect(find.text('Chỉ chủ trọ được sửa chỉ số đã lập hóa đơn.'),
        findsOneWidget);
    expect(find.textContaining('1 phòng chưa lưu được'), findsOneWidget);
  });

  testWidgets('the invoice correction dialog previews then applies',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeBilling();
    final now = normalizePeriod(DateTime.now());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        billingRepositoryProvider.overrideWithValue(fake),
        meterCorrectionsProvider.overrideWith((ref, key) async => const []),
      ],
      child: MaterialApp(
        theme: AppTheme.arcticLight,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMeterCorrectionDialog(context,
                  roomId: 'C1',
                  roomCode: 'C1',
                  type: MeterType.electricity,
                  period: now,
                  cell: row('C1', previous: 10, current: 20)
                      .cell(MeterType.electricity)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Sửa chỉ số điện · C1 · T${now.month}/${now.year}'),
        findsOneWidget);
    final endField = find.byKey(const ValueKey('meter-correction-end'));
    final preview = find.byKey(const ValueKey('meter-correction-preview'));
    expect(tester.widget<FilledButton>(preview).onPressed, isNull);
    await tester.enterText(endField, '25');
    await tester.tap(find.text('Ghi nhầm số'));
    await tester.pumpAndSettle();
    await screenshot(tester, 'meter_correction_form',
        of: find.byType(AlertDialog));
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Hóa đơn T${now.month}/${now.year}'), findsOneWidget);
    expect(find.text('+17.500đ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('meter-correction-apply')));
    await tester.pumpAndSettle();
    expect(fake.corrections.map((c) => c.apply), [false, true]);
    expect(fake.corrections.last.reason, 'Ghi nhầm số');
    expect(find.textContaining('Đã sửa chỉ số điện phòng C1'), findsOneWidget);
  });

  test('correction refusals from the server reach the user', () {
    for (final message in [
      'Không thể giảm: hóa đơn tháng 10/2026 đã thu 1.300 đ, nhiều hơn tổng '
          'mới 1.200 đ. Điều chỉnh khoản thu trước.',
      'Cần ghi lý do sửa (ít nhất 3 ký tự).',
      'Chỉ số cuối phải lớn hơn hoặc bằng số đầu kỳ.',
      'Chỉ số không thay đổi.',
      'Chưa có chỉ số kỳ này; hãy nhập ở bảng chỉ số.',
    ]) {
      expect(
          userErrorMessage(PostgrestException(code: 'P0001', message: message)),
          message);
    }
    expect(
        userErrorMessage(const PostgrestException(
            code: '42501',
            message: 'Chỉ chủ trọ được mở khóa và sửa chỉ số đã lập hóa đơn.')),
        'Bạn không có quyền thực hiện thao tác này.');
  });
}
