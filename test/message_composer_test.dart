import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/shared/widgets/message_composer_field.dart';

void main() {
  testWidgets(
      'Enter sends once, Shift+Enter replaces selection with a newline, and IME commits are preserved',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var sent = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MessageComposerField(
          controller: controller,
          onSend: () => sent++,
          maxLength: 1000,
        ),
      ),
    ));
    await tester.enterText(find.byType(TextField), 'Chào bạn');
    controller.selection = const TextSelection(baseOffset: 4, extentOffset: 8);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(controller.text, 'Chào\n');
    expect(sent, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(sent, 1);
    expect(controller.text, 'Chào\n');
    controller.value =
        controller.value.copyWith(composing: const TextRange(start: 0, end: 4));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 1);
    controller.clearComposing();
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    expect(sent, 2);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    expect(sent, 3);
    await tester.enterText(find.byType(TextField), '  ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'sending locks edits and repeated submissions while retaining focus',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var sent = 0;
    var sending = false;
    late StateSetter update;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        update = setState;
        return Scaffold(
          body: MessageComposerField(
            controller: controller,
            sending: sending,
            onSend: () {
              sent++;
              setState(() => sending = true);
            },
            maxLength: 1000,
          ),
        );
      }),
    ));
    await tester.enterText(find.byType(TextField), 'Đang gửi');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    update(() => sending = false);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
