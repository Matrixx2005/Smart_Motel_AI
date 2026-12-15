import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'dart:async';

import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/message_composer_field.dart';
import '../../chat/data/chat_repository.dart' show newChatClientId;
import '../data/request_thread_repository.dart';
import '../domain/tenant_request.dart';

/// Các bước xử lý của một yêu cầu: Đã gửi → Đang xử lý → Đã xử lý.
class RequestStatusSteps extends StatelessWidget {
  const RequestStatusSteps({super.key, required this.status});
  final TenantRequestStatus status;

  @override
  Widget build(BuildContext context) {
    const steps = [
      (TenantRequestStatus.new_, 'Đã gửi'),
      (TenantRequestStatus.inProgress, 'Đang xử lý'),
      (TenantRequestStatus.resolved, 'Hoàn tất'),
    ];
    final current = steps.indexWhere((s) => s.$1 == status);
    final color = Theme.of(context).colorScheme.primary;
    return Row(children: [
      for (var i = 0; i < steps.length; i++) ...[
        Icon(
            i <= current ? AppIcons.checkCircle : AppIcons.radioButtonUnchecked,
            size: 18,
            color: i <= current ? color : context.colors.textSecondary),
        const SizedBox(width: 4),
        Text(steps[i].$2,
            style: TextStyle(
                fontSize: 12,
                fontWeight: i == current ? FontWeight.bold : FontWeight.normal,
                color: i <= current ? null : context.colors.textSecondary)),
        if (i < steps.length - 1)
          const Expanded(child: Divider(indent: 6, endIndent: 6)),
      ],
    ]);
  }
}

/// Hộp thoại trao đổi trong một yêu cầu. [canPost] = false khi chỉ được xem
/// (ví dụ nhân viên không có quyền trả lời).
class RequestThreadDialog extends ConsumerStatefulWidget {
  const RequestThreadDialog({
    super.key,
    required this.requestId,
    required this.title,
    required this.status,
    this.canPost = true,
  });
  final String requestId;
  final String title;
  final TenantRequestStatus status;
  final bool canPost;
  @override
  ConsumerState<RequestThreadDialog> createState() =>
      _RequestThreadDialogState();
}

class _RequestThreadDialogState extends ConsumerState<RequestThreadDialog> {
  final _body = TextEditingController();
  List<RequestMessage> _messages = [];
  bool _loading = true, _sending = false, _fetching = false;
  bool _reloadRequested = false;
  Timer? _timer;
  String? _error, _sendError;
  String? _attemptId, _attemptBody;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!_sending) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_fetching) {
      _reloadRequested = true;
      return;
    }
    _fetching = true;
    try {
      final rows = await ref
          .read(requestThreadRepositoryProvider)
          .thread(widget.requestId);
      if (mounted) {
        setState(() {
          _messages = rows;
          _loading = false;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _messages = [];
          _error = userErrorMessage(error,
              fallback: 'Chưa tải được cuộc trao đổi. Hãy thử lại.');
        });
      }
    } finally {
      _fetching = false;
      if (_reloadRequested && mounted) {
        _reloadRequested = false;
        unawaited(_load());
      }
    }
  }

  Future<void> _send() async {
    final text = _body.text.trim();
    if (_sending ||
        !widget.canPost ||
        _loading ||
        _error != null ||
        text.isEmpty) {
      return;
    }
    if (text.runes.length > 1000) {
      setState(() => _sendError = 'Tin nhắn cần tối đa 1.000 ký tự.');
      return;
    }
    if (_attemptBody != text) {
      _attemptBody = text;
      _attemptId = newChatClientId();
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await ref
          .read(requestThreadRepositoryProvider)
          .post(widget.requestId, text, clientId: _attemptId);
      if (!mounted) return;
      _body.clear();
      _attemptBody = null;
      _attemptId = null;
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _sendError = userErrorMessage(error,
            fallback: 'Chưa gửi được tin nhắn. Hãy thử lại.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd/MM HH:mm');
    return AlertDialog(
      title: Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          RequestStatusSteps(status: widget.status),
          const SizedBox(height: 12),
          if (_loading)
            const LinearProgressIndicator()
          else
            Flexible(
              child: _messages.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Chưa có tin nhắn nào.'))
                  : ListView(shrinkWrap: true, children: [
                      for (final m in _messages)
                        Align(
                          alignment: m.fromLandlord
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 340),
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: m.fromLandlord
                                  ? context.colors.neutralBg
                                  : context.colors.successBg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      '${m.authorName} · ${fmt.format(m.createdAt)}',
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: context.colors.textSecondary)),
                                  const SizedBox(height: 2),
                                  SelectableText(m.body),
                                ]),
                          ),
                        ),
                    ]),
            ),
          if (_error != null || _sendError != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text((_error ?? _sendError)!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error))),
          if (_error != null)
            TextButton(onPressed: _load, child: const Text('Thử tải lại')),
          if (widget.canPost) ...[
            const SizedBox(height: 8),
            MessageComposerField(
              controller: _body,
              enabled: widget.canPost && !_loading && _error == null,
              sending: _sending,
              onSend: _send,
              maxLength: 1000,
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: const Text('Đóng')),
        if (widget.canPost)
          FilledButton(
              onPressed: _sending || _loading || _error != null ? null : _send,
              child: Text(_sending ? 'Đang gửi…' : 'Gửi')),
      ],
    );
  }
}
