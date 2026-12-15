import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room.dart';
import 'package:quan_li_nha_tro/features/rooms/presentation/widgets/room_spatial_view.dart';

Room room(String id, int? floor) => Room(
      id: id,
      propertyId: 'p',
      code: id,
      baseRent: 2700000,
      status: RoomStatus.available,
      floor: floor,
      createdAt: DateTime(2026),
    );

void main() {
  testWidgets(
      'unknown floors remain explicit and selection survives data changes',
      (tester) async {
    Future<void> open(List<Room> rooms) => tester.pumpWidget(MaterialApp(
          theme: AppTheme.arctic,
          home: Scaffold(
              body:
                  SingleChildScrollView(child: RoomSpatialView(rooms: rooms))),
        ));
    await open([room('A', null), room('B', -1), room('C', 200)]);
    await tester.pumpAndSettle();
    expect(find.text('Chưa ghi tầng'), findsWidgets);
    final floor = find.byKey(const ValueKey('all'));
    await tester.tap(floor);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tầng 200').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-C')), findsOneWidget);
    await open([room('A', null)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-A')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await open([]);
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(RoomSpatialView),
            matching: find.byType(CustomPaint)),
        findsNothing);
  });

  testWidgets(
      '3D controls fit a narrow screen with enlarged text and reduced motion',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.arctic,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            disableAnimations: true, textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Scaffold(
          body: SingleChildScrollView(
              child: RoomSpatialView(
        rooms: [room('Phòng có mã dài A-123456789', 1)],
      ))),
    ));
    await tester.pumpAndSettle();
    for (final tooltip in [
      'Xoay trái',
      'Xoay phải',
      'Phóng to',
      'Thu nhỏ',
      'Đặt lại góc nhìn'
    ]) {
      final control = find.byTooltip(tooltip);
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Sửa phòng'), findsNothing);
  });
}
