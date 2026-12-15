import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/user_error.dart';
import '../../application/request_evidence_providers.dart';
import '../../domain/tenant_request.dart';

class TenantRequestFeedbackForm extends ConsumerStatefulWidget {
  const TenantRequestFeedbackForm({
    super.key,
    required this.requestId,
    required this.feedback,
    required this.onSubmitted,
  });

  final String requestId;
  final TenantRequestFeedback? feedback;
  final VoidCallback onSubmitted;

  @override
  ConsumerState<TenantRequestFeedbackForm> createState() =>
      _TenantRequestFeedbackFormState();
}

class _TenantRequestFeedbackFormState
    extends ConsumerState<TenantRequestFeedbackForm> {
  final _comment = TextEditingController();
  int? _rating;
  bool _busy = false;
  bool _submitted = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final rating = _rating;
    if (_busy || rating == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(tenantRequestPortalRepositoryProvider).submitFeedback(
            requestId: widget.requestId,
            rating: rating,
            comment: _comment.text,
          );
      if (!mounted) return;
      setState(() => _submitted = true);
      widget.onSubmitted();
    } catch (error) {
      if (mounted) {
        setState(() => _error = userErrorMessage(
              error,
              fallback: 'Chưa gửi được đánh giá. Vui lòng thử lại.',
            ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.feedback;
    final complete = saved != null || _submitted;
    final rating = saved?.rating ?? _rating;
    final comment =
        saved?.comment ?? (_submitted ? _comment.text.trim() : null);

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          Text(
            complete
                ? 'Đánh giá của bạn'
                : 'Yêu cầu đã xử lý — bạn thấy thế nào?',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (complete) ...[
            const SizedBox(height: 6),
            Text(
                '${'★' * (rating ?? 0)}${'☆' * (5 - (rating ?? 0))}  $rating/5'),
            if (comment?.isNotEmpty ?? false)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(comment!),
              ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Cảm ơn bạn đã gửi phản hồi.'),
            ),
          ] else ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var value = 1; value <= 5; value++)
                  ChoiceChip(
                    label: Text('$value sao'),
                    selected: _rating == value,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                              _rating = value;
                              _error = null;
                            }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _comment,
              enabled: !_busy,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Góp ý thêm (không bắt buộc)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _busy || _rating == null ? null : _submit,
                child: Text(_busy ? 'Đang gửi…' : 'Gửi đánh giá'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
