import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/contract.dart';
import '../domain/contract_expiry.dart';
import 'contract_providers.dart';

/// Re-evaluate reminders at local midnight while a screen is open.
final contractTodayProvider = Provider.autoDispose<DateTime>((ref) {
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(tomorrow.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return contractCalendarDay(now);
});

final contractsNeedingAttentionProvider =
    Provider.autoDispose<AsyncValue<List<ContractView>>>((ref) {
  final today = ref.watch(contractTodayProvider);
  return ref.watch(contractsProvider).whenData((contracts) {
    return contracts
        .where((c) => c.expiryOn(today)?.needsAttention ?? false)
        .toList()
      ..sort((a, b) => a.endDate!.compareTo(b.endDate!));
  });
});
