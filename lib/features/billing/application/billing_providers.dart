import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/billing_repository.dart';
import '../domain/invoice.dart';
import '../domain/meter_correction.dart';
import '../domain/meter_reading.dart';
import '../domain/meter_sheet.dart';
import '../domain/meter_type.dart';
import '../domain/property_rate.dart';

final billingRepositoryProvider = Provider<BillingRepository>((ref) {
  return BillingRepository(ref.watch(supabaseClientProvider));
});

/// Chuẩn hóa một ngày bất kỳ về ngày 1 đầu tháng — dùng làm khóa cho
/// các provider "theo kỳ" bên dưới, để `DateTime(2026, 3, 15)` và
/// `DateTime(2026, 3, 1)` luôn trỏ cùng một provider instance.
DateTime normalizePeriod(DateTime date) => DateTime(date.year, date.month, 1);

/// Giá điện áp dụng cho kỳ (tháng) đang xem. `null` nếu chưa cài.
/// Toàn bộ các mức giá điện/nước đã lưu của nhà trọ đang chọn.
final rateHistoryProvider =
    FutureProvider.autoDispose<List<PropertyRate>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return const [];
  return ref.watch(billingRepositoryProvider).fetchRateHistory(property.id);
});

final currentElectricityRateProvider =
    FutureProvider.family<PropertyRate?, DateTime>((ref, period) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  return ref.watch(billingRepositoryProvider).fetchCurrentRate(
      propertyId: property.id,
      type: MeterType.electricity,
      period: normalizePeriod(period));
});

/// Giá nước theo m³ áp dụng cho kỳ đang xem (chỉ có ý nghĩa khi
/// `waterBillingMethod == perM3`). `null` nếu chưa cài.
final currentWaterRateProvider =
    FutureProvider.family<PropertyRate?, DateTime>((ref, period) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  return ref.watch(billingRepositoryProvider).fetchCurrentRate(
      propertyId: property.id,
      type: MeterType.water,
      period: normalizePeriod(period));
});

/// Toàn bộ chỉ số điện/nước đã ghi trong kỳ [periodMonth] của nhà trọ
/// đang chọn. Dùng `ref.invalidate(meterReadingsProvider(period))` sau
/// khi lưu chỉ số mới.
final meterReadingsProvider =
    FutureProvider.family<List<MeterReading>, DateTime>(
        (ref, periodMonth) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(billingRepositoryProvider).fetchReadingsForPeriod(
        propertyId: property.id,
        periodMonth: normalizePeriod(periodMonth),
      );
});

/// Bảng nhập chỉ số của kỳ (số đầu tự nối từ lần ghi trước).
final meterSheetProvider = FutureProvider.autoDispose
    .family<List<MeterSheetRow>, DateTime>((ref, periodMonth) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(billingRepositoryProvider).fetchMeterSheet(
        propertyId: property.id,
        periodMonth: normalizePeriod(periodMonth),
      );
});

/// Thống kê tiêu thụ điện nước theo phòng/tháng.
final meterUsageProvider = FutureProvider.autoDispose
    .family<List<MeterUsage>, ({DateTime from, DateTime to})>(
        (ref, range) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(billingRepositoryProvider).fetchMeterUsage(
        propertyId: property.id,
        from: normalizePeriod(range.from),
        to: normalizePeriod(range.to),
      );
});

/// Toàn bộ hóa đơn trong kỳ [periodMonth] của nhà trọ đang chọn.
final invoicesForPeriodProvider =
    FutureProvider.family<List<InvoiceView>, DateTime>(
        (ref, periodMonth) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(billingRepositoryProvider).fetchInvoices(
        propertyId: property.id,
        periodMonth: normalizePeriod(periodMonth),
      );
});

/// Mọi hóa đơn chưa thanh toán xong, không giới hạn theo kỳ — dùng
/// cho tab "Công nợ".
final outstandingInvoicesProvider =
    FutureProvider<List<InvoiceView>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref
      .watch(billingRepositoryProvider)
      .fetchOutstandingInvoices(property.id);
});

/// Doanh thu tháng này + tổng công nợ hiện tại — dùng cho Dashboard.
final dashboardStatsProvider = FutureProvider<DashboardStats?>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  return ref.watch(billingRepositoryProvider).fetchDashboardStats(property.id);
});

/// Outstanding ORIGINAL invoices in the selected billing period, not all periods.
final outstandingInvoicesForPeriodProvider =
    FutureProvider.family<List<InvoiceView>, DateTime>((ref, period) async {
  final invoices = await ref
      .watch(invoicesForPeriodProvider(normalizePeriod(period)).future);
  return invoices
      .where((i) =>
          i.remaining > 0 &&
          (i.status == InvoiceStatus.issued ||
              i.status == InvoiceStatus.partiallyPaid ||
              i.status == InvoiceStatus.overdue))
      .toList()
    ..sort((a, b) =>
        (a.dueDate ?? a.periodMonth).compareTo(b.dueDate ?? b.periodMonth));
});

/// Doanh thu 6 tháng gần nhất (tính cả tháng hiện tại) — dùng vẽ biểu
/// đồ cột ở trang Báo cáo.
final revenueSeriesProvider = FutureProvider<List<MonthlyRevenue>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref
      .watch(billingRepositoryProvider)
      .fetchRevenueSeries(propertyId: property.id);
});

/// Nhật ký sửa chỉ số đã lập hóa đơn của một phòng/loại đồng hồ.
final meterCorrectionsProvider = FutureProvider.autoDispose
    .family<List<MeterCorrectionEntry>, ({String roomId, MeterType type})>(
        (ref, key) {
  return ref
      .watch(billingRepositoryProvider)
      .fetchMeterCorrections(roomId: key.roomId, type: key.type);
});

/// Hóa đơn của nhà trọ có chỉ số nhưng thiếu tiền điện/nước (mọi kỳ).
final missingMeterLinesProvider =
    FutureProvider.autoDispose<List<MissingMeterInvoice>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return const [];
  return ref
      .watch(billingRepositoryProvider)
      .fillMissingMeterLines(propertyId: property.id);
});

/// Ảnh đồng hồ của kỳ [period], theo khóa `roomId|loại`.
final meterPhotosProvider = FutureProvider.autoDispose
    .family<Map<String, String>, DateTime>((ref, period) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return const {};
  return ref.watch(billingRepositoryProvider).fetchMeterPhotos(
      propertyId: property.id, period: normalizePeriod(period));
});
