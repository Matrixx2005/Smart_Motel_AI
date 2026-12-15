import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../application/chat_unread_providers.dart';
import '../data/chat_repository.dart';
import 'chat_thread_page.dart';

enum _GroupAction { rename, archive }

class GroupChatList extends ConsumerStatefulWidget {
  const GroupChatList(
      {super.key,
      this.propertyId,
      this.contractId,
      this.canCreate = false,
      this.active = true});
  final String? propertyId, contractId;
  final bool canCreate, active;
  @override
  ConsumerState<GroupChatList> createState() => _GroupChatListState();
}

class _GroupChatListState extends ConsumerState<GroupChatList> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _fetching = false, _busy = false, _showArchived = false;
  String? _error;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (widget.active && !_busy) _load();
    });
  }

  @override
  void didUpdateWidget(covariant GroupChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_fetching) return;
    _fetching = true;
    try {
      final rows = await ref
          .read(chatRepositoryProvider)
          .groups(propertyId: widget.propertyId, contractId: widget.contractId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _rows = [];
          _loading = false;
          _error = 'Chưa tải được nhóm chung. Hãy kiểm tra kết nối và thử lại.';
        });
      }
    } finally {
      _fetching = false;
    }
  }

  Future<String?> _askName(
      {required String title,
      required String action,
      String initial = '',
      String? hint}) async {
    final input = TextEditingController(text: initial);
    final name = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(builder: (context, update) {
              final value = input.text.trim();
              final valid = value.isNotEmpty && value != initial.trim();
              void submit() {
                if (valid) Navigator.pop(context, value);
              }

              return AlertDialog(
                title: Text(title),
                content: SizedBox(
                    width: 420,
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (hint != null) ...[
                            Text(hint),
                            const SizedBox(height: 16),
                          ],
                          TextField(
                              controller: input,
                              autofocus: true,
                              maxLength: 80,
                              decoration: const InputDecoration(
                                  labelText: 'Tên nhóm',
                                  hintText: 'Ví dụ: Cộng đồng nhà trọ'),
                              onChanged: (_) => update(() {}),
                              onSubmitted: (_) => submit()),
                        ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: valid ? submit : null, child: Text(action)),
                ],
              );
            }));
    // Defer disposal until the closing dialog has finished its animation.
    Future<void>.delayed(const Duration(seconds: 1), input.dispose);
    return name;
  }

  Future<void> _create() async {
    final name = await _askName(
        title: 'Tạo nhóm chung',
        action: 'Tạo nhóm',
        hint:
            'Chủ trọ, quản lý và mọi người thuê đang được cấp quyền trong nhà trọ sẽ tham gia. Thành viên mới có thể xem lịch sử nhóm.');
    if (!mounted || name == null || widget.propertyId == null) return;
    await _run(
        () => ref
            .read(chatRepositoryProvider)
            .createGroup(widget.propertyId!, name),
        success: 'Đã tạo nhóm "$name".');
  }

  Future<void> _rename(Map<String, dynamic> row) async {
    final name = await _askName(
        title: 'Đổi tên nhóm',
        action: 'Lưu tên',
        initial: row['name'] as String? ?? '');
    if (!mounted || name == null) return;
    await _run(
        () => ref
            .read(chatRepositoryProvider)
            .renameGroup(row['id'] as String, name),
        success: 'Đã đổi tên nhóm.');
  }

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ref.invalidate(groupChatUnreadProvider);
      await _load();
      if (mounted && success != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(success)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(userErrorMessage(error,
                fallback:
                    'Chưa thực hiện được. Kiểm tra tên nhóm, quyền quản lý và thử lại.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _archive(Map<String, dynamic> row) async {
    final archived = row['archived'] == true;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(archived ? 'Mở lại nhóm?' : 'Lưu trữ nhóm?'),
              content: Text(archived
                  ? 'Mọi thành viên có thể tiếp tục gửi tin nhắn.'
                  : 'Giữ lại lịch sử và tạm dừng gửi tin nhắn trong nhóm này.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Xác nhận')),
              ],
            ));
    if (!mounted || confirmed != true) return;
    await _run(
        () => ref
            .read(chatRepositoryProvider)
            .archiveGroup(row['id'] as String, !archived),
        success: archived ? 'Đã mở lại nhóm.' : 'Đã lưu trữ nhóm.');
  }

  Future<void> _open(Map<String, dynamic> row) async {
    setState(() => _busy = true);
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage.group(
            groupId: row['id'] as String, title: row['name'] as String)));
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Widget _groupTile(Map<String, dynamic> row) {
    final archived = row['archived'] == true;
    final unread = (row['unread'] as num?)?.toInt() ?? 0;
    return Card(
        child: ListTile(
      leading: CircleAvatar(
          child: Icon(archived ? AppIcons.inventory2 : AppIcons.people)),
      title: Text('${row['name']}${archived ? ' · Đã lưu trữ' : ''}'),
      subtitle: Text(
          row['last_body'] as String? ?? 'Bắt đầu trao đổi với mọi người',
          maxLines: 2,
          overflow: TextOverflow.ellipsis),
      onTap: _busy ? null : () => _open(row),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (unread > 0) Badge(label: Text(unread > 99 ? '99+' : '$unread')),
        if (row['can_manage'] == true)
          PopupMenuButton<_GroupAction>(
              tooltip: 'Quản lý nhóm',
              enabled: !_busy,
              icon: const Icon(AppIcons.settings),
              onSelected: (action) =>
                  action == _GroupAction.rename ? _rename(row) : _archive(row),
              itemBuilder: (_) => [
                    if (!archived)
                      const PopupMenuItem(
                          value: _GroupAction.rename,
                          child: ListTile(
                              leading: Icon(AppIcons.edit),
                              title: Text('Đổi tên nhóm'))),
                    PopupMenuItem(
                        value: _GroupAction.archive,
                        child: ListTile(
                            leading: Icon(
                                archived ? AppIcons.undo : AppIcons.inventory2),
                            title: Text(
                                archived ? 'Mở lại nhóm' : 'Lưu trữ nhóm'))),
                  ]),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final rows =
        _rows.where((r) => _showArchived || r['archived'] != true).toList();
    final archivedCount = _rows.where((r) => r['archived'] == true).length;
    return Column(children: [
      Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.canCreate)
                  FilledButton.icon(
                      onPressed: _busy ? null : _create,
                      icon: const Icon(AppIcons.groupAdd),
                      label: const Text('Tạo nhóm chung')),
                if (archivedCount > 0 || _showArchived)
                  FilterChip(
                      label: Text('Nhóm đã lưu trữ ($archivedCount)'),
                      selected: _showArchived,
                      onSelected: (value) =>
                          setState(() => _showArchived = value)),
                IconButton(
                    tooltip: 'Tải lại nhóm',
                    onPressed: _busy ? null : _load,
                    icon: const Icon(AppIcons.refresh)),
              ])),
      if (_busy) const LinearProgressIndicator(),
      Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                          padding: const EdgeInsets.all(20),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(_error!, textAlign: TextAlign.center),
                            TextButton(
                                onPressed: _load,
                                child: const Text('Thử tải lại'))
                          ])))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          children: [
                            const Text(
                                'Nhóm chung dành cho toàn nhà trọ. Trao đổi cá nhân về hóa đơn hoặc phòng ở mục chat riêng từng phòng.'),
                            const SizedBox(height: 12),
                            if (rows.isEmpty)
                              Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                      widget.canCreate
                                          ? 'Chưa có nhóm. Tạo nhóm chung để mọi người cùng trao đổi.'
                                          : 'Chưa có nhóm chung. Chủ trọ có thể tạo nhóm cho nhà trọ.',
                                      textAlign: TextAlign.center)),
                            for (final row in rows) _groupTile(row),
                          ]))),
    ]);
  }
}
