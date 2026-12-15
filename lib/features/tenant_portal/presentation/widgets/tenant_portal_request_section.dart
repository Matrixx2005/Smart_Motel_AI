import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../rooms/data/picked_image.dart';
import '../../../tenant_requests/application/request_evidence_providers.dart';
import '../../../tenant_requests/application/tenant_requests_providers.dart';
import '../../../tenant_requests/data/tenant_requests_repository.dart';
import '../../../tenant_requests/domain/request_evidence.dart';
import '../../../tenant_requests/domain/tenant_request.dart';
import '../../../tenant_requests/presentation/request_thread_dialog.dart';
import '../../../tenant_requests/presentation/widgets/tenant_request_feedback_form.dart';
import '../../../tenant_requests/presentation/widgets/request_evidence_gallery.dart';
import '../../../tenant_requests/presentation/widgets/request_status_widgets.dart';

class TenantPortalRequestSection extends ConsumerStatefulWidget {
  const TenantPortalRequestSection({
    super.key,
    required this.contractId,
    required this.roomCode,
    required this.phone,
    required this.allowSubmit,
  });
  final String contractId, roomCode, phone;
  final bool allowSubmit;
  @override
  ConsumerState<TenantPortalRequestSection> createState() =>
      _TenantPortalRequestSectionState();
}

class _TenantPortalRequestSectionState
    extends ConsumerState<TenantPortalRequestSection> {
  final _form = GlobalKey<FormState>();
  final _description = TextEditingController();
  TenantRequestCategory _category = TenantRequestCategory.repair;
  final _photos = <PickedImage>[];
  String _requestId = newRequestId();
  bool _submitting = false, _picking = false, _expired = false;
  String? _error, _success;
  int _uploaded = 0, _uploadTotal = 0, _page = 0;
  PortalRequestIdentity get _identity => PortalRequestIdentity(
        contractId: widget.contractId,
        roomCode: widget.roomCode,
        phone: widget.phone,
      );
  bool get _busy => _submitting || _picking;
  @override
  void initState() {
    super.initState();
    _description.addListener(_draftChanged);
  }

  void _draftChanged() {
    if (!_submitting && mounted) {
      setState(() {
        _requestId = newRequestId();
        _expired = false;
        _error = null;
        _success = null;
      });
    }
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _pick(bool camera) async {
    if (_busy || _photos.length >= requestPhotoLimit) return;
    setState(() => _picking = true);
    try {
      final images = await ref.read(requestEvidencePickerProvider)(
        camera: camera,
        remaining: requestPhotoLimit - _photos.length,
      );
      if (!mounted || images.isEmpty) return;
      validateEvidence([..._photos, ...images]);
      setState(() => _photos.addAll(images));
      _draftChanged();
    } catch (error) {
      if (mounted) setState(() => _error = tenantRequestError(error));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
      _success = null;
      _uploaded = 0;
      _uploadTotal = _photos.length;
    });
    try {
      final message =
          await ref.read(tenantRequestPortalRepositoryProvider).submit(
                identity: _identity,
                clientRequestId: _requestId,
                category: _category,
                description: _description.text,
                photos: List.of(_photos),
                onProgress: (done, total) {
                  if (mounted) {
                    setState(() {
                      _uploaded = done;
                      _uploadTotal = total;
                    });
                  }
                },
              );
      if (!mounted) return;
      _description.clear();
      setState(() {
        _photos.clear();
        _requestId = newRequestId();
        _success = message;
        _page = 0;
        _expired = false;
      });
      ref.invalidate(portalRequestHistoryProvider);
      ref.invalidate(tenantRequestsProvider);
      ref.invalidate(tenantRequestCountsProvider);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = tenantRequestError(error);
          _expired =
              _error!.contains('hết hạn') || _error!.contains('lượt gửi mới');
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final historyKey = PortalRequestQuery(_identity, _page);
    final history = ref.watch(portalRequestHistoryProvider(historyKey));
    final canSend =
        widget.allowSubmit && (history.valueOrNull?.canSubmit ?? true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Yêu cầu & ảnh minh chứng',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (canSend)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<TenantRequestCategory>(
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'Loại yêu cầu',
                      ),
                      items: TenantRequestCategory.values
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c.label),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (c) {
                              if (c != null) {
                                setState(() => _category = c);
                                _draftChanged();
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _description,
                      enabled: !_busy,
                      minLines: 3,
                      maxLines: 6,
                      maxLength: requestDescriptionMaxLength,
                      validator: (value) =>
                          validateRequestDescription(value ?? ''),
                      decoration: const InputDecoration(
                        labelText: 'Nội dung yêu cầu *',
                        hintText: 'Mô tả sự việc, vị trí và thời điểm xảy ra.',
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Ảnh minh chứng (tùy chọn) • Tối đa 5 ảnh, mỗi ảnh 5MB • JPG, PNG, WebP',
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _photos.length; i++)
                          SizedBox(
                            width: 100,
                            child: Column(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.memory(
                                    _photos[i].bytes,
                                    width: 100,
                                    height: 84,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox(
                                      height: 84,
                                      child: Center(
                                        child: Icon(
                                          AppIcons.brokenImage,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _photos[i].filename,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Bỏ ảnh ${i + 1}',
                                      onPressed: _busy
                                          ? null
                                          : () {
                                              setState(
                                                () => _photos.removeAt(i),
                                              );
                                              _draftChanged();
                                            },
                                      icon:
                                          const Icon(AppIcons.close, size: 18),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed:
                              _busy || _photos.length == requestPhotoLimit
                                  ? null
                                  : () => _pick(false),
                          icon: const Icon(AppIcons.photoLibrary),
                          label: Text('Chọn ảnh (${_photos.length}/5)'),
                        ),
                        OutlinedButton.icon(
                          onPressed:
                              _busy || _photos.length == requestPhotoLimit
                                  ? null
                                  : () => _pick(true),
                          icon: const Icon(AppIcons.photoCamera),
                          label: const Text('Chụp ảnh'),
                        ),
                      ],
                    ),
                    if (_picking)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('Đang đọc ảnh…'),
                      ),
                    if (_submitting) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(),
                      Text(
                        _uploadTotal > 0
                            ? 'Đã tải $_uploaded/$_uploadTotal ảnh…'
                            : 'Đang gửi yêu cầu…',
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    if (_expired)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                setState(() {
                                  _requestId = newRequestId();
                                  _expired = false;
                                  _error = null;
                                });
                              },
                        child: const Text(
                          'Tạo lượt gửi mới, giữ nội dung và ảnh',
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _busy || _expired ? null : _submit,
                      icon: const Icon(AppIcons.send),
                      label: Text(_submitting ? 'Đang gửi…' : 'Gửi yêu cầu'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Hiện không thể gửi yêu cầu mới cho hợp đồng này. Lịch sử và phản hồi vẫn hiển thị bên dưới.',
              ),
            ),
          ),
        if (_success != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_success!,
                style: TextStyle(color: context.colors.success)),
          ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                'Yêu cầu đã gửi',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Làm mới lịch sử',
              onPressed: () =>
                  ref.invalidate(portalRequestHistoryProvider(historyKey)),
              icon: const Icon(AppIcons.refresh),
            ),
          ],
        ),
        history.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) => Column(
            children: [
              Text(tenantRequestError(error)),
              TextButton(
                onPressed: () =>
                    ref.invalidate(portalRequestHistoryProvider(historyKey)),
                child: const Text('Tải lại lịch sử'),
              ),
            ],
          ),
          data: (result) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (result.page.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Chưa có yêu cầu nào.'),
                ),
              for (final r in result.page.items)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Chip(label: Text(r.category.label)),
                            RequestStatusChip(status: r.status),
                          ],
                        ),
                        Text(
                          requestDate(r.createdAt),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        RequestStatusSteps(status: r.status),
                        const SizedBox(height: 6),
                        Text(r.description),
                        if (r.evidencePaths.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          RequestEvidenceGallery(
                            paths: r.evidencePaths,
                            identity: _identity,
                          ),
                        ],
                        if (r.landlordNote?.isNotEmpty ?? false) ...[
                          const SizedBox(height: 8),
                          Text('Phản hồi của chủ nhà trọ: ${r.landlordNote}'),
                        ],
                        if (r.resolvedAt != null)
                          Text('Đã xử lý: ${requestDate(r.resolvedAt!)}'),
                        if (r.status == TenantRequestStatus.resolved)
                          TenantRequestFeedbackForm(
                            key: ValueKey(
                              'feedback/${r.id}/${r.resolvedAt?.toIso8601String()}',
                            ),
                            requestId: r.id,
                            feedback: r.feedback,
                            onSubmitted: () => ref.invalidate(
                              portalRequestHistoryProvider(historyKey),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => RequestThreadDialog(
                                requestId: r.id,
                                title: r.description,
                                status: r.status,
                                canPost:
                                    r.status != TenantRequestStatus.resolved,
                              ),
                            ),
                            icon: const Icon(AppIcons.forum),
                            label: const Text('Trao đổi'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${result.page.total} yêu cầu • Trang ${_page + 1}'),
                  TextButton(
                    onPressed:
                        _page == 0 ? null : () => setState(() => _page--),
                    child: const Text('Trước'),
                  ),
                  TextButton(
                    onPressed: (_page + 1) * 10 >= result.page.total
                        ? null
                        : () => setState(() => _page++),
                    child: const Text('Sau'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
