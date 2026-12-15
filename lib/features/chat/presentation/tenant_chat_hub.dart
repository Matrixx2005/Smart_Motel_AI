import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../application/chat_unread_providers.dart';
import 'chat_thread_page.dart';
import 'group_chat_list.dart';

class TenantChatHub extends ConsumerStatefulWidget {
  const TenantChatHub(
      {super.key, required this.contractId, required this.active});
  final String contractId;
  final bool active;
  @override
  ConsumerState<TenantChatHub> createState() => _TenantChatHubState();
}

class _TenantChatHubState extends ConsumerState<TenantChatHub> {
  bool _groups = false, _visitedGroups = false;
  @override
  Widget build(BuildContext context) {
    final unread = ref
        .watch(groupChatUnreadProvider(
            (propertyId: null, contractId: widget.contractId)))
        .when(data: (value) => value, error: (_, __) => 0, loading: () => 0);
    final roomUnread = ref
        .watch(contractChatUnreadProvider(widget.contractId))
        .when(data: (value) => value, error: (_, __) => 0, loading: () => 0);
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(spacing: 12, runSpacing: 8, children: [
            ChoiceChip(
                label: Text(roomUnread > 0
                    ? 'Chat riêng phòng tôi ($roomUnread)'
                    : 'Chat riêng phòng tôi'),
                selected: !_groups,
                onSelected: (_) => setState(() => _groups = false)),
            ChoiceChip(
                label: Text(unread > 0 ? 'Nhóm chung ($unread)' : 'Nhóm chung'),
                selected: _groups,
                onSelected: (_) => setState(() {
                      _groups = true;
                      _visitedGroups = true;
                    })),
          ])),
      Expanded(
          child: IndexedStack(index: _groups ? 1 : 0, children: [
        ChatThreadPage(
            contractId: widget.contractId,
            title: 'Chat riêng phòng tôi',
            embedded: true,
            active: widget.active && !_groups),
        if (_visitedGroups)
          GroupChatList(
              contractId: widget.contractId, active: widget.active && _groups)
        else
          const SizedBox.shrink(),
      ])),
    ]);
  }
}
