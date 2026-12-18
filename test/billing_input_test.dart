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
import 'package:quan_li_nha_tro/features/billing/domain/meter_sheet.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_type.dart';
import 'package:quan_li_nha_tro/features/billing/domain/property_rate.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/billing_page.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/meter_entry_tab.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SavedReading {
  const SavedReading(this.room, this.type, this.value, this.start);
  final String room;
  final MeterType type;
  final double value;
  final double? start;
}

class FakeBilling extends BillingRepository {
  FakeBilling()
      : super(SupabaseClient('https://example.invalid', 'k',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  final saved = <SavedReading>[];
  @override
  Future<void> saveMeterReading({
    required String roomId,
    required MeterType type,
    required DateTime periodMonth,
    required double value,
    double? startValue,
    bool clearStart = false,
  }) async =>
      saved.add(SavedReading(roomId, type, value, startValue));
}

MeterSheetRow row(String id,
        {double? previous, double? current, bool locked = false}) =>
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
      List<MeterUsage> usage = const []}) async {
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
    final fake = FakeBilling();
    final now = normalizePeriod(DateTime.now());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentPropertyProvider.overrideWithValue(property),
        canManageProvider.overrideWithValue(true),
        billingRepositoryProvider.overrideWithValue(fake),
        currentElectricityRateProvider
            .overrideWith((ref) async => rate(MeterType.electricity, 3500)),
        currentWaterRateProvider
            .overrideWith((ref) async => rate(MeterType.water, 15000)),
        meterSheetProvider.overrideWith((ref, period) async => period == now
            ? [
                row('A1', previous: 100),
                row('A2', previous: 50, current: 80),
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

  Future<void> screenshot(WidgetTester tester, String name) async {
    if (Platform.environment['UPDATE_UI_PREVIEWS'] != '1') return;
    await tester.runAsync(() async {
      final boundary =
          _capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/ui_review/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Finder end(String room) => find.byKey(ValueKey('meter-end-$room'));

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
    await tester.pump();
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

  testWidgets('a first reading asks for the start; issued months are locked',
      (tester) async {
    final fake = await mount(tester);
    await screenshot(tester, 'meter_entry_desktop');
    expect(find.byKey(const ValueKey('meter-start-B1')), findsOneWidget);
    expect(find.byKey(const ValueKey('meter-start-A1')), findsNothing);
    expect(tester.widget<TextField>(end('C1')).enabled, isFalse);
    await tester.enterText(end('B1'), '40');
    await tester.pump();
    expect(find.text('Cần nhập số đầu kỳ'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('meter-start-B1')), '12');
    await tester.pump();
    expect(find.text('28 kWh'), findsOneWidget);
    // Meter replacement on A1: switch to a manual start.
    await tester.tap(find.byTooltip('Sửa số đầu (thay đồng hồ)').first);
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('meter-start-A1')), '0');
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
}
