import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keyboard behavior shared by contract chat and request conversations.
class MessageComposerField extends StatelessWidget {
  const MessageComposerField({
    super.key,
    required this.controller,
    required this.onSend,
    required this.maxLength,
    this.enabled = true,
    this.sending = false,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final int maxLength;
  final bool enabled, sending;

  void _submit() {
    if (enabled && !sending && controller.text.trim().isNotEmpty) onSend();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        !controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && enabled && !sending) {
      if (keyboard.isShiftPressed) {
        final value = controller.value;
        final selection = value.selection.isValid
            ? value.selection
            : TextSelection.collapsed(offset: value.text.length);
        final text =
            value.text.replaceRange(selection.start, selection.end, '\n');
        controller.value = LengthLimitingTextInputFormatter(maxLength,
                maxLengthEnforcement: MaxLengthEnforcement.enforced)
            .formatEditUpdate(
          value,
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: selection.start + 1),
          ),
        );
      } else {
        _submit();
      }
    }
    // Key repeats and key-up events must not submit another message.
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        onKeyEvent: _handleKey,
        child: TextField(
          controller: controller,
          enabled: enabled,
          readOnly: sending,
          minLines: 1,
          maxLines: 4,
          maxLength: maxLength,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.send,
          onEditingComplete: () {},
          onSubmitted: (_) => _submit(),
          decoration: const InputDecoration(
            labelText: 'Tin nhắn',
            hintText: 'Nhập nội dung trao đổi…',
            helperText: 'Enter gửi · Shift+Enter xuống dòng',
            counterText: '',
            border: OutlineInputBorder(),
          ),
        ),
      );
}
