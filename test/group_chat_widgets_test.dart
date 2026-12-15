import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/chat/data/chat_repository.dart';
import 'package:quan_li_nha_tro/features/chat/presentation/group_chat_list.dart';

class GroupFake extends ChatRepository {
  GroupFake()
      : super(SupabaseClient('https://example.invalid', 'test',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  final rows = <Map<String, dynamic>>[];
  final calls = <String>[];

  @override
  Future<List<Map<String, dynamic>>> groups(
          {String? propertyId, String? contractId}) async =>
      rows.map((row) => {...row, 'can_manage': propertyId != null}).toList();

  @override
  Future<void> createGroup(String propertyId, String name) async {
    calls.add('create:$name');
    rows.add({
      'id': 'g${rows.length + 1}',
      'name': name,
      'archived': false,
      'unread': 0,
    });
  }

  @override
  Future<void> renameGroup(String groupId, String name) async {
    calls.add('rename:$groupId:$name');
    rows.firstWhere((row) => row['id'] == groupId)['name'] = name;
  }

  @override
  Future<void> archiveGroup(String groupId, bool archived) async {
    calls.add('archive:$groupId:$archived');
    rows.firstWhere((row) => row['id'] == groupId)['archived'] = archived;
  }

  @override
  Future<int> groupUnread({String? propertyId, String? contractId}) async => 0;
}

Widget _app(GroupFake fake, Widget child) => ProviderScope(
    overrides: [chatRepositoryProvider.overrideWithValue(fake)],
    child: MaterialApp(home: Scaffold(body: child)));

void main() {
  testWidgets('owner creates, renames and archives a property group',
      (tester) async {
    final fake = GroupFake();
    await tester.pumpWidget(
        _app(fake, const GroupChatList(propertyId: 'p', canCreate: true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa có nhóm'), findsOneWidget);

    await tester.tap(find.text('Tạo nhóm chung'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cả nhà');
    await tester.pump();
    await tester.tap(find.text('Tạo nhóm'));
    await tester.pumpAndSettle();
    expect(fake.calls, ['create:Cả nhà']);
    expect(find.text('Cả nhà'), findsOneWidget);

    await tester.tap(find.byTooltip('Quản lý nhóm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đổi tên nhóm'));
    await tester.pumpAndSettle();
    // Unchanged names cannot be submitted.
    final save = find.widgetWithText(FilledButton, 'Lưu tên');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Thông báo');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(fake.calls.last, 'rename:g1:Thông báo');
    expect(find.text('Thông báo'), findsOneWidget);

    await tester.tap(find.byTooltip('Quản lý nhóm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu trữ nhóm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(fake.calls.last, 'archive:g1:true');
    expect(find.text('Thông báo · Đã lưu trữ'), findsNothing);

    await tester.tap(find.text('Nhóm đã lưu trữ (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Thông báo · Đã lưu trữ'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tenants see groups without management controls', (tester) async {
    final fake = GroupFake()
      ..rows.add({
        'id': 'g1',
        'name': 'Cả nhà',
        'archived': false,
        'unread': 3,
        'last_body': 'Mai cắt nước',
      });
    await tester
        .pumpWidget(_app(fake, const GroupChatList(contractId: 'contract')));
    await tester.pumpAndSettle();
    expect(find.text('Cả nhà'), findsOneWidget);
    expect(find.text('Mai cắt nước'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Tạo nhóm chung'), findsNothing);
    expect(find.byTooltip('Quản lý nhóm'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
