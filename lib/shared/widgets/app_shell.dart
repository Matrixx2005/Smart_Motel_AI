import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../core/utils/search_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_mode_provider.dart';
import '../../features/members/application/member_providers.dart';
import '../../features/auth/application/auth_providers.dart';
import '../../features/properties/application/property_providers.dart';
import '../../features/properties/domain/property.dart';
import '../../features/tenant_requests/application/tenant_requests_providers.dart';
import '../../features/chat/application/chat_unread_providers.dart';
import '../../features/notifications/presentation/notification_center.dart';
import 'workspace_motion.dart';
import 'workspace_theme_toggle.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.currentPath, required this.child});
  final String currentPath;
  final Widget child;
  static const menu = <WorkspaceDestination>[
    WorkspaceDestination(
        'Tổng quan', AppIcons.spaceDashboard, '/dashboard', 'KHÔNG GIAN'),
    WorkspaceDestination('Phòng', AppIcons.doorFrontDoor, '/rooms', 'VẬN HÀNH'),
    WorkspaceDestination(
        'Người thuê & hợp đồng', AppIcons.people, '/tenants', 'VẬN HÀNH'),
    WorkspaceDestination('Dịch vụ', AppIcons.widgets, '/services', 'VẬN HÀNH'),
    WorkspaceDestination(
        'Bảo trì', AppIcons.homeRepairService, '/maintenance', 'VẬN HÀNH'),
    WorkspaceDestination(
        'Yêu cầu người thuê', AppIcons.forum, '/tenant-requests', 'VẬN HÀNH'),
    WorkspaceDestination('Tin nhắn', AppIcons.forum, '/messages', 'VẬN HÀNH'),
    WorkspaceDestination(
        'Điện nước & Hóa đơn', AppIcons.receiptLong, '/billing', 'TÀI CHÍNH'),
    WorkspaceDestination(
        'Chi phí', AppIcons.payments, '/expenses', 'TÀI CHÍNH'),
    WorkspaceDestination(
        'Sổ quỹ', AppIcons.accountBalanceWallet, '/cash-ledger', 'TÀI CHÍNH'),
    WorkspaceDestination('Báo cáo', AppIcons.insights, '/reports', 'TÀI CHÍNH'),
    WorkspaceDestination(
        'Nhà trọ', AppIcons.apartment, '/properties', 'QUẢN TRỊ'),
    WorkspaceDestination(
        'Nhân viên', AppIcons.manageAccounts, '/members', 'QUẢN TRỊ'),
  ];

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final shellKey = GlobalKey<ScaffoldState>();
  bool _compactNavigation = false;
  bool _signingOut = false;

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Chưa đăng xuất được. Kiểm tra mạng và thử lại.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _findPage(BuildContext context) async {
    final destination = await showDialog<WorkspaceDestination>(
        context: context, builder: (_) => const _NavigationSearch());
    if (destination != null && context.mounted) context.go(destination.path);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final current = ref.watch(currentPropertyProvider);
    final properties =
        ref.watch(myPropertiesProvider).valueOrNull ?? const <Property>[];
    final user = ref.watch(currentUserProvider);
    final name = user?.userMetadata?['full_name'] as String?;
    final account = (name?.trim().isNotEmpty ?? false)
        ? name!
        : user?.email ?? 'Tài khoản quản lý';
    void navigate(String path) {
      shellKey.currentState?.closeDrawer();
      context.go(path);
    }

    final sidebar = _WorkspaceSidebar(
        compact: wide && _compactNavigation,
        currentPath: widget.currentPath,
        account: account,
        onNavigate: navigate,
        onLogout: _signOut);
    final header = Container(
      height: 68,
      decoration: BoxDecoration(
          color: context.colors.navigation,
          border: Border(bottom: BorderSide(color: context.colors.border))),
      padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 12),
      child: Row(children: [
        if (wide)
          IconButton(
              tooltip: _compactNavigation ? 'Mở rộng menu' : 'Thu gọn menu',
              onPressed: () =>
                  setState(() => _compactNavigation = !_compactNavigation),
              icon: const Icon(AppIcons.menu)),
        if (!wide)
          IconButton(
              tooltip: 'Mở danh mục',
              icon: const Icon(AppIcons.menu),
              onPressed: () => shellKey.currentState?.openDrawer()),
        Expanded(
            child: Align(
                alignment: Alignment.centerLeft,
                child:
                    _PropertyPicker(current: current, properties: properties))),
        if (wide) ...[
          OutlinedButton.icon(
              onPressed: () => _findPage(context),
              icon: const Icon(AppIcons.search, size: 18),
              label: Text('Đi đến chức năng…    Ctrl K',
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 12))),
          const SizedBox(width: 16),
        ] else
          IconButton(
              tooltip: 'Tìm chức năng',
              onPressed: () => _findPage(context),
              icon: const Icon(AppIcons.search)),
        const WorkspaceThemeToggle(),
        if (current != null)
          NotificationBell(scope: (propertyId: current.id, contractId: null)),
        _WorkspaceAccountMenu(
          account: account,
          email: user?.email,
          propertyName: current?.name,
          signingOut: _signingOut,
          onNavigate: navigate,
          onLogout: _signOut,
        ),
      ]),
    );
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              _findPage(context),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              _findPage(context),
        },
        child: Scaffold(
          key: shellKey,
          drawer: wide
              ? null
              : Drawer(
                  width: 280,
                  backgroundColor: context.colors.navigation,
                  child: sidebar),
          body: SafeArea(
              child: Row(children: [
            if (wide)
              ClipRect(
                  child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                width: _compactNavigation ? 84 : 248,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: _compactNavigation ? 84 : 248,
                  maxWidth: _compactNavigation ? 84 : 248,
                  child: sidebar,
                ),
              )),
            Expanded(
                child: Column(children: [
              header,
              Expanded(
                  child: WorkspacePageTransition(
                      path: widget.currentPath, child: widget.child))
            ])),
          ])),
        ));
  }
}

class _WorkspaceSidebar extends ConsumerWidget {
  const _WorkspaceSidebar(
      {required this.currentPath,
      this.compact = false,
      required this.account,
      required this.onNavigate,
      required this.onLogout});
  final String currentPath, account;
  final bool compact;
  final ValueChanged<String> onNavigate;
  final VoidCallback onLogout;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(newTenantRequestCountProvider) ?? 0;
    final messages = ref.watch(newChatUnreadCountProvider) ?? 0;
    return ColoredBox(
        color: context.colors.navigation,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: EdgeInsets.fromLTRB(
                  compact ? 22 : 20, 26, compact ? 22 : 16, 25),
              child: Row(children: [
                Container(
                    width: 39,
                    height: 39,
                    decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          context.colors.primary,
                          context.colors.lavender
                        ]),
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(AppIcons.apartment,
                        color: context.colors.navigation, size: 24)),
                if (!compact) const SizedBox(width: 11),
                if (!compact)
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Nhà Trọ',
                            style: TextStyle(
                                color: context.colors.textPrimary,
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.6)),
                      ]),
              ])),
          Expanded(
              child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                for (var i = 0; i < AppShell.menu.length; i++) ...[
                  if (!compact &&
                      (i == 0 ||
                          AppShell.menu[i].group != AppShell.menu[i - 1].group))
                    Padding(
                        padding:
                            EdgeInsets.fromLTRB(12, i == 0 ? 0 : 22, 0, 10),
                        child: Text(AppShell.menu[i].group,
                            style: TextStyle(
                                color: context.colors.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.6))),
                  _NavigationTile(
                      compact: compact,
                      destination: AppShell.menu[i],
                      selected: currentPath.startsWith(AppShell.menu[i].path),
                      count: AppShell.menu[i].path == '/tenant-requests'
                          ? requests
                          : AppShell.menu[i].path == '/messages'
                              ? messages
                              : 0,
                      onTap: () => onNavigate(AppShell.menu[i].path)),
                ],
                const SizedBox(height: 16),
              ])),
          Container(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              padding: const EdgeInsets.only(top: 14),
              decoration: BoxDecoration(
                  border:
                      Border(top: BorderSide(color: context.colors.border))),
              child: Row(children: [
                Icon(AppIcons.accountCircle,
                    color: context.colors.textSecondary, size: 28),
                if (!compact) const SizedBox(width: 9),
                if (!compact)
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(account,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: context.colors.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text('Không gian quản lý',
                            style: TextStyle(
                                color: context.colors.textSecondary,
                                fontSize: 10)),
                      ])),
                if (!compact)
                  IconButton(
                      tooltip: 'Đăng xuất',
                      onPressed: onLogout,
                      icon: Icon(AppIcons.logout,
                          color: context.colors.textSecondary, size: 18)),
              ])),
        ]));
  }
}

class _NavigationTile extends StatelessWidget {
  const _NavigationTile(
      {required this.destination,
      this.compact = false,
      required this.selected,
      required this.count,
      required this.onTap});
  final WorkspaceDestination destination;
  final bool compact;
  final bool selected;
  final int count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Tooltip(
          message: compact ? destination.label : '',
          child: Material(
            color: selected ? context.colors.primarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(9),
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(
                      mainAxisAlignment: compact
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        Badge(
                            isLabelVisible: compact && count > 0,
                            label: Text(count > 99 ? '99+' : '$count'),
                            child: Icon(destination.icon,
                                size: 19,
                                color: selected
                                    ? context.colors.lavender
                                    : context.colors.textSecondary)),
                        if (!compact) const SizedBox(width: 11),
                        if (!compact)
                          Expanded(
                              child: Text(destination.label,
                                  style: TextStyle(
                                      color: selected
                                          ? context.colors.textPrimary
                                          : context.colors.textSecondary,
                                      fontSize: 13,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400))),
                        if (count > 0 && !compact)
                          Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                  color: context.colors.warning,
                                  borderRadius: BorderRadius.circular(5)),
                              child: Text(count > 99 ? '99+' : '$count',
                                  style: TextStyle(
                                      color: context.colors.navigation,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700))),
                      ])),
            ),
          )));
}

class _PropertyPicker extends ConsumerWidget {
  const _PropertyPicker({required this.current, required this.properties});
  final Property? current;
  final List<Property> properties;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
        tooltip: 'Chọn nhà trọ',
        onSelected: (value) {
          if (value == '__all__') {
            context.go('/properties');
          } else {
            selectProperty(ref, value);
          }
        },
        itemBuilder: (context) => [
          for (final property in properties)
            CheckedPopupMenuItem(
                value: property.id,
                checked: current?.id == property.id,
                child: Text(property.name)),
          const PopupMenuDivider(),
          const PopupMenuItem(value: '__all__', child: Text('Quản lý nhà trọ')),
        ],
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (MediaQuery.sizeOf(context).width >= 400) ...[
            Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                    color: context.colors.primarySoft,
                    borderRadius: BorderRadius.circular(9)),
                child: Icon(AppIcons.apartment,
                    color: context.colors.primary, size: 18)),
            const SizedBox(width: 10),
          ],
          Flexible(
              child: Text(current?.name ?? 'Chọn nhà trọ',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600))),
          const SizedBox(width: 6),
          Icon(AppIcons.keyboardArrowDown,
              size: 17, color: context.colors.textSecondary),
        ]),
      );
}

class WorkspaceDestination {
  const WorkspaceDestination(this.label, this.icon, this.path, this.group);
  final String label, path, group;
  final IconData icon;
}

class _WorkspaceAccountMenu extends ConsumerWidget {
  const _WorkspaceAccountMenu({
    required this.account,
    required this.email,
    required this.propertyName,
    required this.signingOut,
    required this.onNavigate,
    required this.onLogout,
  });

  final String account;
  final String? email, propertyName;
  final bool signingOut;
  final ValueChanged<String> onNavigate;
  final Future<void> Function() onLogout;

  static const _quickPaths = {
    '/rooms',
    '/billing',
    '/tenant-requests',
    '/messages',
    '/reports',
    '/properties',
  };

  PopupMenuItem<String> _item(
    BuildContext context, {
    required String value,
    required IconData icon,
    required String label,
    Widget? trailing,
    bool enabled = true,
  }) =>
      PopupMenuItem<String>(
        value: value,
        enabled: enabled,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(icon, size: 20, color: context.colors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
                child: Text(label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: enabled
                            ? context.colors.textPrimary
                            : context.colors.textSecondary,
                        fontSize: 13,
                        fontFamily: AppTheme.fontFamily))),
            if (trailing != null) trailing,
          ]),
        ),
      );

  void _showProfile(BuildContext context) {
    showDialog<void>(
        context: context,
        builder: (context) => Consumer(builder: (context, ref, child) {
              final role = ref.watch(currentMemberRoleProvider).valueOrNull;
              return AlertDialog(
                title: const Text('Thông tin tài khoản'),
                content: SizedBox(
                    width: 360,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(account,
                              style: Theme.of(context).textTheme.titleMedium),
                          if (email != null) ...[
                            const SizedBox(height: 8),
                            SelectableText(email!),
                          ],
                          if (propertyName != null) ...[
                            const SizedBox(height: 20),
                            Text('Nhà trọ đang làm việc',
                                style: TextStyle(
                                    color: context.colors.textSecondary,
                                    fontSize: 12)),
                            const SizedBox(height: 6),
                            Text(propertyName!),
                          ],
                          if (role != null) ...[
                            const SizedBox(height: 12),
                            Text('Vai trò · ${role.label}'),
                          ],
                        ],
                      ),
                    )),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Đóng'))
                ],
              );
            }));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final isDark = mode == ThemeMode.system
        ? context.colors.isDark
        : mode == ThemeMode.dark;
    final size = MediaQuery.sizeOf(context);
    final maxWidth = (size.width - 24).clamp(200.0, 340.0);
    final maxHeight =
        (size.height - MediaQuery.paddingOf(context).vertical - 88)
            .clamp(120.0, 800.0);
    return PopupMenuButton<String>(
      tooltip: 'Tài khoản và truy cập nhanh',
      useRootNavigator: true,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      constraints: BoxConstraints(
          minWidth: maxWidth < 260 ? maxWidth : 260,
          maxWidth: maxWidth,
          maxHeight: maxHeight),
      onSelected: (value) async {
        switch (value) {
          case 'profile':
            _showProfile(context);
            break;
          case 'theme':
            await toggleWorkspaceTheme(context, ref);
            break;
          case 'logout':
            await onLogout();
            break;
          default:
            onNavigate(value);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
            enabled: false,
            height: 76,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(account,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.colors.textPrimary,
                        fontFamily: AppTheme.fontFamily,
                        fontWeight: FontWeight.w600)),
                if (email != null) ...[
                  const SizedBox(height: 5),
                  Text(email!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: context.colors.textSecondary,
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 12)),
                ],
              ],
            )),
        const PopupMenuDivider(),
        _item(context,
            value: 'profile',
            icon: AppIcons.accountCircle,
            label: 'Thông tin tài khoản'),
        for (final destination
            in AppShell.menu.where((item) => _quickPaths.contains(item.path)))
          _item(context,
              value: destination.path,
              icon: destination.icon,
              label: destination.path == '/rooms'
                  ? 'Phòng trọ 3D'
                  : destination.label,
              trailing: destination.path == '/tenant-requests'
                  ? const _AccountRequestCount()
                  : destination.path == '/messages'
                      ? const _AccountRequestCount(messages: true)
                      : null),
        const PopupMenuDivider(),
        _item(context,
            value: 'theme',
            icon: isDark ? AppIcons.lightMode : AppIcons.darkMode,
            label: isDark
                ? 'Chuyển sang giao diện sáng'
                : 'Chuyển sang giao diện tối'),
        _item(context,
            value: 'logout',
            icon: AppIcons.logout,
            label: signingOut ? 'Đang đăng xuất…' : 'Đăng xuất',
            enabled: !signingOut),
      ],
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
            child: CircleAvatar(
          radius: 17,
          backgroundColor: context.colors.primarySoft,
          child: Text(account.characters.first.toUpperCase(),
              style: TextStyle(
                  color: context.colors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
        )),
      ),
    );
  }
}

class _AccountRequestCount extends ConsumerWidget {
  const _AccountRequestCount({this.messages = false});
  final bool messages;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = messages
        ? ref.watch(newChatUnreadCountProvider) ?? 0
        : ref.watch(newTenantRequestCountProvider) ?? 0;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
            color: context.colors.warningBg,
            borderRadius: BorderRadius.circular(6)),
        child: Text(count > 99 ? '99+' : '$count',
            style: TextStyle(
              color: context.colors.warning,
              fontFamily: AppTheme.fontFamily,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            )),
      ),
    );
  }
}

class _NavigationSearch extends StatefulWidget {
  const _NavigationSearch();
  @override
  State<_NavigationSearch> createState() => _NavigationSearchState();
}

class _NavigationSearchState extends State<_NavigationSearch> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final results = AppShell.menu
        .where((item) => normalizeSearchText(item.label)
            .contains(normalizeSearchText(_query)))
        .toList();
    return Dialog(
        child: SizedBox(
            width: 500,
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      autofocus: true,
                      onChanged: (value) => setState(() => _query = value),
                      onSubmitted: (_) {
                        if (results.isNotEmpty) {
                          Navigator.pop(context, results.first);
                        }
                      },
                      decoration: InputDecoration(
                          hintText: 'Tìm phòng, hóa đơn, báo cáo…',
                          prefixIcon: const Icon(AppIcons.search),
                          suffixIcon: IconButton(
                              tooltip: 'Đóng',
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(AppIcons.close)))),
                  const SizedBox(height: 12),
                  Flexible(
                      child: SizedBox(
                          height: 360,
                          child: results.isEmpty
                              ? const Center(
                                  child:
                                      Text('Không tìm thấy chức năng phù hợp.'))
                              : ListView(children: [
                                  for (final item in results)
                                    ListTile(
                                        leading: Icon(item.icon),
                                        title: Text(item.label),
                                        subtitle: Text(item.group,
                                            style:
                                                const TextStyle(fontSize: 10)),
                                        trailing: const Icon(AppIcons.northEast,
                                            size: 15),
                                        onTap: () =>
                                            Navigator.pop(context, item)),
                                ]))),
                ]))));
  }
}
