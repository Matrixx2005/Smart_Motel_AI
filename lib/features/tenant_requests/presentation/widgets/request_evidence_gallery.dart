import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/request_evidence_providers.dart';
import '../../domain/request_evidence.dart';

class RequestEvidenceGallery extends ConsumerWidget {
  const RequestEvidenceGallery({super.key, required this.paths, this.identity});
  final List<String> paths;
  final PortalRequestIdentity? identity;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (paths.isEmpty) return const SizedBox.shrink();
    final key = EvidenceGalleryKey(paths, identity: identity);
    final result = ref.watch(requestEvidenceUrlsProvider(key));
    Widget retry() => TextButton.icon(
          onPressed: () => ref.invalidate(requestEvidenceUrlsProvider(key)),
          icon: const Icon(AppIcons.refresh),
          label: const Text('Tải lại ảnh'),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ảnh minh chứng (${paths.length})'),
        const SizedBox(height: 8),
        result.when(
          loading: () => const SizedBox(
            height: 72,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [const Text('Chưa tải được ảnh. '), retry()],
          ),
          data: (urls) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < paths.length; i++)
                SizedBox(
                  width: 92,
                  height: 92,
                  child: urls[paths[i]] == null
                      ? retry()
                      : InkWell(
                          key: ValueKey('evidence-${paths[i]}'),
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (_) =>
                                _EvidenceViewer(galleryKey: key, initial: i),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              urls[paths[i]]!,
                              width: 92,
                              height: 92,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => retry(),
                            ),
                          ),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EvidenceViewer extends ConsumerStatefulWidget {
  const _EvidenceViewer({required this.galleryKey, required this.initial});
  final EvidenceGalleryKey galleryKey;
  final int initial;
  @override
  ConsumerState<_EvidenceViewer> createState() => _EvidenceViewerState();
}

class _EvidenceViewerState extends ConsumerState<_EvidenceViewer> {
  late final _controller = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = ref.watch(requestEvidenceUrlsProvider(widget.galleryKey));
    final count = widget.galleryKey.paths.length;
    Widget retry() => TextButton.icon(
          onPressed: () =>
              ref.invalidate(requestEvidenceUrlsProvider(widget.galleryKey)),
          icon: const Icon(AppIcons.refresh),
          label: const Text('Tải lại ảnh'),
        );
    return Dialog(
      child: SizedBox(
        width: 900,
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(child: Text('Ảnh minh chứng ${_index + 1}/$count')),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(AppIcons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: urls.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => Center(child: retry()),
                data: (values) => PageView.builder(
                  controller: _controller,
                  itemCount: count,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) {
                    final url = values[widget.galleryKey.paths[i]];
                    return url == null
                        ? Center(child: retry())
                        : InteractiveViewer(
                            minScale: .5,
                            maxScale: 5,
                            child: Image.network(
                              url,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  Center(child: retry()),
                            ),
                          );
                  },
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Ảnh trước',
                  onPressed: _index == 0
                      ? null
                      : () => _controller.previousPage(
                            duration: const Duration(milliseconds: 150),
                            curve: Curves.easeInOut,
                          ),
                  icon: const Icon(AppIcons.chevronLeft),
                ),
                Text('${_index + 1}/$count'),
                IconButton(
                  tooltip: 'Ảnh sau',
                  onPressed: _index == count - 1
                      ? null
                      : () => _controller.nextPage(
                            duration: const Duration(milliseconds: 150),
                            curve: Curves.easeInOut,
                          ),
                  icon: const Icon(AppIcons.chevronRight),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
