import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../../shared/widgets/message_composer_field.dart';
import '../../auth/application/auth_providers.dart';
import '../data/chat_repository.dart';
import '../application/chat_unread_providers.dart';
import '../../notifications/application/in_app_notification_providers.dart';

class ChatThreadPage extends ConsumerWidget {
  const ChatThreadPage(
      {super.key,
      required this.contractId,
      required this.title,
      this.embedded = false,
      this.active = true})
      : groupId = null;
  const ChatThreadPage.group(
      {super.key,
      required this.groupId,
      required this.title,
      this.embedded = false,
      this.active = true})
      : contractId = '';
  final String? groupId;
  final String contractId;
  final String title;
  final bool embedded;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    final body = userId == null
        ? const Center(child: Text('Vui lòng đăng nhập để xem tin nhắn.'))
        : _ChatThread(
            key: ValueKey('$userId/${groupId ?? contractId}'),
            contractId: contractId,
            groupId: groupId,
            userId: userId,
            active: active);
    if (embedded) return body;
    return Scaffold(
      appBar:
          WorkspaceAppBar(title: Text(title), automaticallyImplyLeading: true),
      body: body,
    );
  }
}

class _ChatThread extends ConsumerStatefulWidget {
  const _ChatThread(
      {super.key,
      required this.contractId,
      required this.userId,
      this.groupId,
      required this.active});
  final String contractId;
  final String? groupId;
  final String userId;
  final bool active;
  @override
  ConsumerState<_ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends ConsumerState<_ChatThread>
    with WidgetsBindingObserver {
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  Timer? _timer;
  String? _error, _sendError, _attemptId, _attemptBody;
  bool _loading = true, _fetching = false, _sending = false;
  bool _hasOlder = false, _canSend = false, _foreground = true;
  int _lastRead = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) _load();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (_foreground && widget.active) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant _ChatThread oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool older = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final repo = ref.read(chatRepositoryProvider);
      final before = older && _messages.isNotEmpty
          ? (_messages.first['seq'] as num).toInt()
          : null;
      final after = !older && _messages.isNotEmpty
          ? (_messages.last['seq'] as num).toInt()
          : null;
      final result = widget.groupId != null
          ? await repo.groupHistory(widget.groupId!,
              before: before, after: after)
          : await repo.history(widget.contractId, before: before, after: after);
      if (!mounted) return;
      final rows = (result['messages'] as List)
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final nearBottom = !_scroll.hasClients || _scroll.position.pixels < 120;
      setState(() {
        _canSend = result['can_send'] == true;
        if (older || _messages.isEmpty) {
          _hasOlder = result['has_older'] == true;
        }
        final seen = _messages.map((m) => m['seq']).toSet();
        _messages.addAll(rows.where((m) => !seen.contains(m['seq'])));
        _messages.sort((a, b) => (a['seq'] as num).compareTo(b['seq'] as num));
        _loading = false;
        _error = null;
      });
      if (!older && nearBottom && rows.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        });
      }
      if (!older &&
          nearBottom &&
          widget.active &&
          _foreground &&
          _messages.isNotEmpty &&
          (_messages.last['seq'] as num).toInt() > _lastRead) {
        // This acknowledgement never prevents viewing or retrying a message.
        try {
          final lastSeq = (_messages.last['seq'] as num).toInt();
          if (widget.groupId != null) {
            await repo.markGroupRead(widget.groupId!, lastSeq);
          } else {
            await repo.markRead(widget.contractId, lastSeq);
          }
          if (!mounted) return;
          _lastRead = lastSeq;
          if (widget.groupId == null) {
            ref.invalidate(contractChatUnreadProvider(widget.contractId));
          }
          ref.invalidate(groupChatUnreadProvider);
          ref.invalidate(inAppNotificationsProvider);
          ref.invalidate(propertyChatUnreadProvider);
        } catch (_) {}
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _messages.clear();
          _hasOlder = false;
          _loading = false;
          _canSend = false;
          _error = userErrorMessage(error,
              fallback: 'Chưa tải được tin nhắn. Vui lòng thử lại.');
        });
      }
    } finally {
      _fetching = false;
    }
  }

  Future<void> _send() async {
    if (_sending || !_canSend || !widget.active || !_foreground) return;
    final body = _draft.text.trim();
    if (body.isEmpty || body.runes.length > 4000) {
      setState(() => _sendError = 'Nhập tin nhắn từ 1 đến 4.000 ký tự.');
      return;
    }
    if (_attemptBody != body) {
      _attemptBody = body;
      _attemptId = newChatClientId();
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final repo = ref.read(chatRepositoryProvider);
      if (widget.groupId != null) {
        await repo.sendGroup(widget.groupId!, _attemptId!, body);
      } else {
        await repo.send(widget.contractId, _attemptId!, body);
      }
      if (!mounted) return;
      _draft.clear();
      _attemptBody = null;
      _attemptId = null;
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _sendError = userErrorMessage(error,
            fallback: 'Chưa gửi được. Nội dung đã được giữ để bạn thử lại.'));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 850),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(widget.groupId != null
                    ? 'Nhóm chung của nhà trọ: chủ trọ, quản lý và người thuê đang được cấp quyền đều có thể xem và trao đổi. Thành viên mới có thể xem lịch sử nhóm.'
                    : 'Chat riêng của phòng: chỉ chủ trọ, quản lý và người thuê được cấp quyền trong cùng hợp đồng có thể xem.'),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_error!, textAlign: TextAlign.center),
                                  TextButton(
                                      onPressed: () => _load(),
                                      child: const Text('Thử tải lại')),
                                ],
                              ),
                            ),
                          )
                        : _messages.isEmpty
                            ? const Center(
                                child:
                                    Text('Gửi tin nhắn để bắt đầu trao đổi.'))
                            : ListView.builder(
                                controller: _scroll,
                                reverse: true,
                                padding: const EdgeInsets.all(16),
                                itemCount:
                                    _messages.length + (_hasOlder ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index == _messages.length) {
                                    return TextButton(
                                      onPressed: () => _load(older: true),
                                      child: const Text('Xem tin nhắn cũ hơn'),
                                    );
                                  }
                                  final message =
                                      _messages[_messages.length - 1 - index];
                                  return _MessageBubble(
                                    message: message,
                                    mine: message['sender_id'] == widget.userId,
                                  );
                                },
                              ),
              ),
              if (_sendError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(_sendError!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              if (!_loading && _error == null && !_canSend)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(widget.groupId != null
                      ? 'Nhóm đã được lưu trữ. Bạn có thể xem lịch sử.'
                      : 'Hợp đồng đã kết thúc. Bạn có thể xem lịch sử.'),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: MessageComposerField(
                          controller: _draft,
                          enabled: _canSend && widget.active,
                          sending: _sending,
                          onSend: _send,
                          maxLength: 4000,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _canSend && !_sending ? _send : null,
                        child: Text(_sending ? 'Đang gửi…' : 'Gửi'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.mine});
  final Map<String, dynamic> message;
  final bool mine;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final date = DateTime.parse(message['created_at'] as String).toLocal();
    final role = message['sender_role'] == 'management'
        ? 'Chủ trọ / quản lý'
        : 'Người thuê';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color:
              mine ? colors.primaryContainer : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${message['sender_name']} · $role',
                style: Theme.of(context).textTheme.labelSmall),
            const SizedBox(height: 5),
            SelectableText(message['body'] as String),
            const SizedBox(height: 5),
            Text(DateFormat('HH:mm · dd/MM/yyyy').format(date),
                style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}
