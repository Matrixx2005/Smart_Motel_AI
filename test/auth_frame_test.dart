import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/shared/widgets/auth_building_scene.dart';
import 'package:quan_li_nha_tro/shared/widgets/auth_frame.dart';
import 'package:quan_li_nha_tro/shared/widgets/auth_neural_scene.dart';
import 'package:quan_li_nha_tro/shared/widgets/auth_tunnel_scene.dart';

void main() {
  testWidgets('auth shell fits narrow, desktop, and enlarged text layouts',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final size in [
      const Size(320, 640),
      const Size(1000, 640),
      const Size(1440, 900)
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: const TextScaler.linear(1.5),
          ),
          child: child!,
        ),
        home: AuthFrame(
            child: Column(children: [
          const Text('Chào mừng trở lại'),
          TextFormField(decoration: const InputDecoration(labelText: 'Email')),
          TextFormField(
              decoration: const InputDecoration(labelText: 'Mật khẩu')),
          FilledButton(onPressed: () {}, child: const Text('Đăng nhập')),
        ])),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Viewport $size');
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('3D scene animates and stops when reduced motion is enabled',
      (tester) async {
    Widget scene(bool reducedMotion) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reducedMotion),
            child: const SizedBox(
                width: 400, height: 300, child: AuthNeuralScene()),
          ),
        );
    await tester.pumpWidget(scene(false));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(scene(true));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login building scene can be dragged and respects reduced motion',
      (tester) async {
    Widget scene(bool reducedMotion) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reducedMotion),
            child: const SizedBox(
                width: 400, height: 300, child: AuthBuildingScene()),
          ),
        );

    await tester.pumpWidget(scene(false));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(find.text('KÉO ĐỂ XOAY'), findsNothing);
    await tester.drag(find.byType(AuthBuildingScene), const Offset(42, -12));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(scene(true));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tunnel backdrop fits mobile and desktop login layouts',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in [const Size(320, 640), const Size(1440, 900)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: AuthFrame(
            buildingScene: true,
            child: SizedBox(
              height: 240,
              child: Center(child: Text('Đăng nhập')),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(AuthTunnelScene), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Viewport $size');
    }
  });
}
