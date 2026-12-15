import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_providers.dart';
import '../../properties/application/property_providers.dart';
import '../data/chat_repository.dart';

typedef GroupChatScope = ({String? propertyId, String? contractId});
final groupChatUnreadProvider =
    FutureProvider.autoDispose.family<int, GroupChatScope>((ref, scope) async {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (userId == null) return 0;
  final timer = Timer(const Duration(seconds: 6), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  return ref
      .watch(chatRepositoryProvider)
      .groupUnread(propertyId: scope.propertyId, contractId: scope.contractId);
});

final contractChatUnreadProvider =
    FutureProvider.autoDispose.family<int, String>((ref, contractId) async {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (userId == null) return 0;
  final timer = Timer(const Duration(seconds: 6), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  return ref.watch(chatRepositoryProvider).unread(contractId: contractId);
});

final propertyChatUnreadProvider =
    FutureProvider.autoDispose.family<int, String>((ref, propertyId) async {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (userId == null) return 0;
  final timer = Timer(const Duration(seconds: 6), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  return ref.watch(chatRepositoryProvider).unread(propertyId: propertyId);
});

final newChatUnreadCountProvider = Provider.autoDispose<int?>((ref) {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  final groups = ref
      .watch(
          groupChatUnreadProvider((propertyId: property.id, contractId: null)))
      .when(
        data: (count) => count,
        error: (_, __) => 0,
        loading: () => 0,
      );
  final rooms = ref.watch(propertyChatUnreadProvider(property.id)).when(
        data: (count) => count,
        error: (_, __) => null,
        loading: () => null,
      );
  return rooms == null ? (groups > 0 ? groups : null) : rooms + groups;
});
