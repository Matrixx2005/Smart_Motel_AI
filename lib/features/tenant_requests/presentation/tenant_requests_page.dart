import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../members/application/member_providers.dart';
import '../../properties/application/property_providers.dart';
import '../application/tenant_requests_providers.dart';
import '../data/tenant_requests_repository.dart';
import '../domain/tenant_request.dart';
import 'request_thread_dialog.dart';
import 'widgets/request_evidence_gallery.dart';
import 'widgets/request_status_widgets.dart';

class TenantRequestsPage extends ConsumerWidget {
  const TenantRequestsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    if (property == null) {
      return const Scaffold(
        body: Center(child: Text('Chọn hoặc tạo nhà trọ để xem yêu cầu.')),
      );
    }
    return _RequestsBody(
      key: ValueKey(property.id),
      propertyId: property.id,
      allowRequests: property.tenantPortalAllowRequests,
    );
  }
}

class _RequestsBody extends ConsumerStatefulWidget {
  const _RequestsBody({
    super.key,
    required this.propertyId,
    required this.allowRequests,
  });
  final String propertyId;
  final bool allowRequests;
  @override
  ConsumerState<_RequestsBody> createState() => _RequestsBodyState();
}

class _RequestsBodyState extends ConsumerState<_RequestsBody> {
  final _search = TextEditingController();
  Timer? _debounce;
  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _filter({
    TenantRequestStatus? status,
    TenantRequestCategory? category,
    int page = 0,
  }) {
    _debounce?.cancel();
    ref.read(tenantRequestQueryProvider(widget.propertyId).notifier).state =
        TenantRequestQuery(
      status: status,
      category: category,
      search: _search.text.trim(),
      page: page,
    );
  }

  void _refresh() => refreshTenantRequests(ref, widget.propertyId);
  @override
  Widget build(BuildContext context) {
    final query = ref.watch(tenantRequestQueryProvider(widget.propertyId));
    final requests = ref.watch(tenantRequestsProvider(widget.propertyId));
    final counts = ref.watch(tenantRequestCountsProvider(widget.propertyId));
    final canManage = ref.watch(canManageProvider);
    return Scaffold(
      appBar: WorkspaceAppBar(
        title: const Text('Yêu cầu người thuê'),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: _refresh,
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.allowRequests)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Đang tắt nhận yêu cầu mới. Bạn vẫn có thể xem và xử lý lịch sử.',
                    ),
                  ),
                counts.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => TextButton(
                    onPressed: _refresh,
                    child: const Text('Không tải được số lượng. Thử lại'),
                  ),
                  data: (c) => Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: Text('Mới: ${c.newCount}'),
                        onPressed: () => _filter(
                          status: TenantRequestStatus.new_,
                          category: query.category,
                        ),
                      ),
                      ActionChip(
                        label: Text('Đang xử lý: ${c.inProgress}'),
                        onPressed: () => _filter(
                          status: TenantRequestStatus.inProgress,
                          category: query.category,
                        ),
                      ),
                      ActionChip(
                        label: Text('Đã xử lý: ${c.resolved}'),
                        onPressed: () => _filter(
                          status: TenantRequestStatus.resolved,
                          category: query.category,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _search,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Tìm phòng, người gửi hoặc nội dung',
                    prefixIcon: Icon(AppIcons.search),
                    counterText: '',
                  ),
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 350), () {
                      if (mounted) {
                        _filter(status: query.status, category: query.category);
                      }
                    });
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Tất cả'),
                      selected: query.status == null,
                      onSelected: (_) => _filter(category: query.category),
                    ),
                    for (final status in TenantRequestStatus.values)
                      ChoiceChip(
                        label: Text(status.label),
                        selected: query.status == status,
                        onSelected: (_) =>
                            _filter(status: status, category: query.category),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<TenantRequestCategory>(
                  isExpanded: true,
                  key: ValueKey(query.category),
                  initialValue: query.category,
                  decoration: const InputDecoration(labelText: 'Loại yêu cầu'),
                  items: [
                    const DropdownMenuItem<TenantRequestCategory>(
                      value: null,
                      child: Text('Tất cả loại yêu cầu',
                          overflow: TextOverflow.ellipsis),
                    ),
                    ...TenantRequestCategory.values.map(
                      (c) => DropdownMenuItem(
                          value: c,
                          child:
                              Text(c.label, overflow: TextOverflow.ellipsis)),
                    ),
                  ],
                  onChanged: (c) => _filter(status: query.status, category: c),
                ),
              ],
            ),
          ),
          Expanded(
            child: requests.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tenantRequestError(error),
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: _refresh,
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (page) => Column(
                children: [
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () async {
                        _refresh();
                        await ref.read(
                          tenantRequestsProvider(widget.propertyId).future,
                        );
                      },
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: page.items.isEmpty ? 1 : page.items.length,
                        itemBuilder: (_, index) {
                          if (page.items.isEmpty) {
                            return const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'Không có yêu cầu phù hợp. Thử đổi bộ lọc hoặc làm mới danh sách.',
                              ),
                            );
                          }
                          final request = page.items[index];
                          return TenantRequestCard(
                            key: ValueKey(request.id),
                            request: request,
                            canManage: canManage,
                            onChanged: _refresh,
                          );
                        },
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Text('${page.total} yêu cầu • Trang ${query.page + 1}'),
                        TextButton(
                          onPressed: query.page == 0
                              ? null
                              : () => _filter(
                                    status: query.status,
                                    category: query.category,
                                    page: query.page - 1,
                                  ),
                          child: const Text('Trước'),
                        ),
                        TextButton(
                          onPressed:
                              (query.page + 1) * TenantRequestQuery.pageSize >=
                                      page.total
                                  ? null
                                  : () => _filter(
                                        status: query.status,
                                        category: query.category,
                                        page: query.page + 1,
                                      ),
                          child: const Text('Sau'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TenantRequestCard extends ConsumerStatefulWidget {
  const TenantRequestCard({
    super.key,
    required this.request,
    required this.canManage,
    required this.onChanged,
  });
  final TenantRequest request;
  final bool canManage;
  final VoidCallback onChanged;
  @override
  ConsumerState<TenantRequestCard> createState() => _TenantRequestCardState();
}

class _TenantRequestCardState extends ConsumerState<TenantRequestCard> {
  bool _busy = false;
  Future<void> _status(TenantRequestStatus status) async {
    if (_busy) return;
    if (status == TenantRequestStatus.resolved ||
        widget.request.status == TenantRequestStatus.resolved) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            status == TenantRequestStatus.resolved
                ? 'Đánh dấu đã xử lý?'
                : 'Mở lại yêu cầu?',
          ),
          content: const Text(
            'Người thuê sẽ thấy trạng thái mới trên cổng tra cứu.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(tenantRequestsRepositoryProvider).updateStatus(
            requestId: widget.request.id,
            expectedUpdatedAt: widget.request.version,
            status: status,
          );
      if (mounted) {
        widget.onChanged();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã cập nhật trạng thái.')),
        );
      }
    } catch (error) {
      if (mounted) {
        widget.onChanged();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tenantRequestError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Phòng ${r.roomCode}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Chip(label: Text(r.category.label)),
                RequestStatusChip(status: r.status),
              ],
            ),
            Text(
              '${r.senderName ?? 'Người thuê'} • ${requestDate(r.createdAt)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            SelectableText(r.description),
            if (r.evidencePaths.isNotEmpty) ...[
              const SizedBox(height: 12),
              RequestEvidenceGallery(paths: r.evidencePaths),
            ],
            if (r.landlordNote?.isNotEmpty ?? false) ...[
              const SizedBox(height: 12),
              Text('Phản hồi cho người thuê: ${r.landlordNote}'),
            ],
            if (r.resolvedAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Hoàn thành: ${requestDate(r.resolvedAt!)}'),
              ),
            if (r.feedback != null) ...[
              const SizedBox(height: 8),
              Text(
                'Đánh giá người thuê: ${r.feedback!.rating}/5 sao'
                '${r.feedback!.comment?.isNotEmpty == true ? ' • ${r.feedback!.comment}' : ''}',
              ),
            ],
            const SizedBox(height: 8),
            RequestStatusSteps(status: r.status),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => RequestThreadDialog(
                    requestId: r.id,
                    title: r.description,
                    status: r.status,
                    canPost: widget.canManage,
                  ),
                ),
                icon: const Icon(AppIcons.forum),
                label: const Text('Trao đổi với người thuê'),
              ),
            ),
            if (widget.canManage) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (r.status != TenantRequestStatus.inProgress)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _status(TenantRequestStatus.inProgress),
                      child: Text(
                        r.status == TenantRequestStatus.resolved
                            ? 'Mở lại'
                            : 'Tiếp nhận xử lý',
                      ),
                    ),
                  if (r.status != TenantRequestStatus.resolved)
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _status(TenantRequestStatus.resolved),
                      child: const Text('Đã xử lý'),
                    ),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final saved = await showDialog<bool>(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => RequestReplyDialog(request: r),
                            );
                            if (mounted && saved == true) widget.onChanged();
                          },
                    icon: const Icon(AppIcons.reply),
                    label: const Text('Phản hồi người thuê'),
                  ),
                  if (_busy)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ],
            if (r.events.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Lịch sử xử lý'),
                children: [
                  for (final e in r.events)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${e.actor} • ${e.status.label}${e.replyChanged ? ' • Cập nhật phản hồi' : ''}',
                      ),
                      subtitle: Text(requestDate(e.createdAt)),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class RequestReplyDialog extends ConsumerStatefulWidget {
  const RequestReplyDialog({super.key, required this.request});
  final TenantRequest request;
  @override
  ConsumerState<RequestReplyDialog> createState() => _RequestReplyDialogState();
}

class _RequestReplyDialogState extends ConsumerState<RequestReplyDialog> {
  late final _text = TextEditingController(text: widget.request.landlordNote);
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(tenantRequestsRepositoryProvider).updateReply(
            requestId: widget.request.id,
            expectedUpdatedAt: widget.request.version,
            reply: _text.text,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = tenantRequestError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: const Text('Phản hồi cho người thuê'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Nội dung này hiển thị trên cổng tra cứu của người thuê.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _text,
                    enabled: !_saving,
                    minLines: 3,
                    maxLines: 7,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Nội dung phản hồi',
                    ),
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Đang lưu…' : 'Lưu phản hồi'),
            ),
          ],
        ),
      );
}
