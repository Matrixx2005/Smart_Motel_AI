import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import '../../auth/application/auth_providers.dart';
import '../../properties/application/property_providers.dart';
import '../application/chat_unread_providers.dart';
import '../data/chat_repository.dart';
import 'chat_thread_page.dart';
import 'group_chat_list.dart';
import '../../members/application/member_providers.dart';

class ChatPage extends ConsumerWidget {
  const ChatPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    final userId = ref.watch(currentUserProvider)?.id;
    if (property == null || userId == null) {
      return const Scaffold(
        body: Center(child: Text('Chọn nhà trọ để xem tin nhắn.')),
      );
    }
    final roomUnread = ref
        .watch(propertyChatUnreadProvider(property.id))
        .when(data: (v) => v, error: (_, __) => 0, loading: () => 0);
    final groupUnread = ref
        .watch(groupChatUnreadProvider(
            (propertyId: property.id, contractId: null)))
        .when(data: (v) => v, error: (_, __) => 0, loading: () => 0);
    return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: WorkspaceAppBar(
              title: const Text('Tin nhắn'),
              bottom: TabBar(tabs: [
                _tab('Chat từng phòng', roomUnread),
                _tab('Nhóm chung', groupUnread),
              ])),
          body: TabBarView(children: [
            _ConversationList(
                key: ValueKey('rooms/$userId/${property.id}'),
                propertyId: property.id),
            GroupChatList(
                key: ValueKey('groups/$userId/${property.id}'),
                propertyId: property.id,
                canCreate: ref.watch(canManageProvider)),
          ]),
        ));
  }

  static Widget _tab(String label, int unread) => Tab(
        child: Badge(
          isLabelVisible: unread > 0,
          offset: const Offset(18, -6),
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: Text(label),
        ),
      );
}

class _ConversationList extends ConsumerStatefulWidget {
  const _ConversationList({super.key, required this.propertyId});
  final String propertyId;
  @override
  ConsumerState<_ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends ConsumerState<_ConversationList> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _fetching = false;
  String? _error;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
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
          .conversations(widget.propertyId);
      if (mounted) {
        setState(() {
          _rows = rows;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _rows = [];
          _loading = false;
          _error =
              'Chưa tải được cuộc trò chuyện. Hãy kiểm tra quyền quản lý và thử lại.';
        });
      }
    } finally {
      _fetching = false;
    }
  }

  Future<void> _open(Map<String, dynamic> row) async {
    _timer?.cancel();
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChatThreadPage(
            contractId: row['contract_id'] as String,
            title: 'Tin nhắn · Phòng ${row['room_code']}')));
    if (!mounted) return;
    _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: _loading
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
                  ))
                : _rows.isEmpty
                    ? const Center(
                        child: Text('Chưa có hợp đồng để trao đổi tin nhắn.'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: _rows.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final row = _rows[index];
                            final unread =
                                (row['unread'] as num?)?.toInt() ?? 0;
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                contentPadding: const EdgeInsets.all(16),
                                leading: CircleAvatar(
                                  child: Text(row['room_code'] as String),
                                ),
                                title: Text(
                                    'Phòng ${row['room_code']}${row['active'] == true ? '' : ' · Đã kết thúc'}'),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (row['tenant_names'] != null)
                                      Text(row['tenant_names'] as String,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                    Text(
                                      row['last_body'] as String? ??
                                          'Bắt đầu cuộc trò chuyện',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                                trailing: unread == 0
                                    ? const Icon(Icons.chevron_right)
                                    : Badge(
                                        label: Text(
                                            unread > 99 ? '99+' : '$unread'),
                                        child: const Icon(
                                            Icons.chat_bubble_outline),
                                      ),
                                onTap: () => _open(row),
                              ),
                            );
                          },
                        ),
                      ),
      );
}
