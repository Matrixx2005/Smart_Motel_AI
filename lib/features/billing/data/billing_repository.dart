import 'dart:typed_data';

import '../../../core/utils/user_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../properties/domain/property.dart';
import '../domain/invoice.dart';
import '../domain/meter_correction.dart';
import '../domain/meter_reading.dart';
import '../domain/meter_sheet.dart';
import '../domain/meter_type.dart';
import '../domain/property_rate.dart';

/// Kết quả tạo hóa đơn cho MỘT phòng, dùng để báo cáo lại cho chủ nhà
/// sau khi bấm "Tạo hóa đơn cho cả nhà trọ" — vì có thể có phòng thiếu
/// chỉ số, đã có hóa đơn rồi, hoặc thiếu cấu hình giá.
class InvoiceGenerationResult {
  const InvoiceGenerationResult({
    required this.roomCode,
    required this.success,
    required this.message,
  });

  final String roomCode;
  final bool success;
  final String message;
}

/// Máy chủ chưa có phần lưu số đầu nhập tay; báo rõ thay vì lỗi kỹ thuật.
class MeterSetupException implements Exception {
  const MeterSetupException([
    this.message =
        'Cần cập nhật hệ thống để lưu số đầu nhập tay. Hãy báo người quản trị.',
  ]);
  final String message;
  @override
  String toString() => message;
}

bool _missingServerFeature(PostgrestException e) =>
    e.code == 'PGRST202' ||
    e.code == 'PGRST204' ||
    e.code == '42883' ||
    e.code == '42703';

/// Số liệu tổng hợp cho Dashboard.
class DashboardStats {
  const DashboardStats(
      {required this.revenueThisMonth, required this.outstandingDebt});

  /// Tổng số tiền đã THU (payments.amount, kind = 'invoice') có
  /// `paid_at` rơi vào tháng hiện tại — không phụ thuộc hóa đơn đó
  /// thuộc kỳ nào (một hóa đơn tháng trước vẫn có thể được trả tháng
  /// này, và vẫn tính vào doanh thu THÁNG NÀY).
  final int revenueThisMonth;

  /// Tổng `total - paid_amount` của mọi hóa đơn còn phải thu (trạng
  /// thái `issued`/`partially_paid`/`overdue`), không giới hạn theo
  /// kỳ — đây là tổng công nợ hiện tại của cả nhà trọ.
  final int outstandingDebt;
}

/// Doanh thu (tiền đã thu, theo ngày trả) của MỘT tháng — một điểm dữ
/// liệu trong biểu đồ doanh thu theo tháng ở trang Báo cáo.
class MonthlyRevenue {
  const MonthlyRevenue({required this.month, required this.amount});

  /// Luôn là ngày 1 đầu tháng (giờ local), dùng để lấy nhãn tháng/năm.
  final DateTime month;

  /// Tổng `payments.amount` (kind = 'invoice') có `paid_at` rơi vào
  /// tháng này — cùng định nghĩa với `DashboardStats.revenueThisMonth`.
  final int amount;
}

/// Thao tác dữ liệu + nghiệp vụ tính hóa đơn cho `property_rates`,
/// `meter_readings`, `invoices`, `invoice_items`.
///
/// Công thức áp dụng (đúng theo yêu cầu):
/// - Tiền điện = (chỉ số điện mới - chỉ số điện cũ) × đơn giá điện
///   (`property_rates`, meter_type = 'electricity'). Chỉ MỘT cách tính
///   duy nhất.
/// - Tiền nước = tùy [WaterBillingMethod] của nhà trọ:
///   - `perM3`: giống công thức điện, dùng `property_rates` +
///     `meter_readings` với meter_type = 'water'.
///   - `perPerson`: số người đang ở trong phòng (đếm từ
///     `contract_tenants` còn hiệu lực) × `property.waterPricePerPerson`.
///   - `flatPerRoom`: đúng bằng `property.waterFlatPrice`, không phụ
///     thuộc chỉ số hay số người.
/// - Dịch vụ khác (wifi, gửi xe...) = mỗi dịch vụ đang gán cho hợp
///   đồng (`contract_services`, xem `features/services`) được cộng
///   một dòng `item_type = 'service'`, số tiền = `quantity ×
///   unit_price` của dịch vụ đó tại thời điểm tạo hóa đơn. Dịch vụ đã
///   bị chủ nhà ngừng cung cấp (`property_services.is_active = false`)
///   bị bỏ qua, dù hợp đồng vẫn còn gán — xem `_fetchContractServiceItems`.
/// - `invoice_items.amount` và `invoices.subtotal/total` đều do
///   Postgres TỰ TÍNH qua trigger — repository chỉ insert
///   quantity/unit_price, không tự cộng tổng.
class BillingRepository {
  BillingRepository(this._client);

  final SupabaseClient _client;

  // -------------------------------------------------------------
  // Giá điện / nước theo m³ (property_rates)
  // -------------------------------------------------------------

  /// Giá áp dụng cho kỳ [period] (mặc định tháng hiện tại): dòng có
  /// `effective_from` gần nhất không vượt quá đầu kỳ — hoặc `null` nếu chưa
  /// từng cài giá cho loại này.
  ///
  /// Cài lại giá trong cùng một kỳ sẽ thêm dòng mới cùng `effective_from`,
  /// nên phải lấy dòng tạo sau cùng (giống cách máy chủ lập hóa đơn), nếu
  /// không giá vừa sửa có thể không hiện ra.
  Future<PropertyRate?> fetchCurrentRate({
    required String propertyId,
    required MeterType type,
    DateTime? period,
  }) async {
    final now = DateTime.now();
    final p = period ?? DateTime(now.year, now.month, 1);
    final rows = await _client
        .from('property_rates')
        .select()
        .eq('property_id', propertyId)
        .eq('meter_type', type.dbValue)
        .lte('effective_from', _dateOnly(DateTime(p.year, p.month, 1)))
        .order('effective_from', ascending: false)
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(1);

    final list = rows as List;
    if (list.isEmpty) return null;
    return PropertyRate.fromJson(list.first as Map<String, dynamic>);
  }

  /// Tổng hóa đơn đã lập (trừ hóa đơn hủy) theo kỳ, từ [from] đến [to].
  Future<Map<DateTime, int>> fetchBilledByMonth({
    required String propertyId,
    required DateTime from,
    required DateTime to,
  }) async {
    final rows = await _client
        .from('invoices')
        .select('period_month, total, rooms!inner(property_id)')
        .eq('rooms.property_id', propertyId)
        .neq('status', 'void')
        .gte('period_month', _dateOnly(DateTime(from.year, from.month)))
        .lte('period_month', _dateOnly(DateTime(to.year, to.month)));
    final out = <DateTime, int>{};
    for (final r in rows as List) {
      final d = DateTime.parse(r['period_month'] as String);
      final m = DateTime(d.year, d.month);
      out[m] = (out[m] ?? 0) + _asInt(r['total']);
    }
    return out;
  }

  /// Mọi mức giá điện/nước đã lưu của nhà trọ, theo thứ tự lưu.
  Future<List<PropertyRate>> fetchRateHistory(String propertyId) async {
    final rows = await _client
        .from('property_rates')
        .select()
        .eq('property_id', propertyId)
        .order('effective_from')
        .order('created_at')
        .order('id');
    return (rows as List)
        .map((r) => PropertyRate.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  /// Thêm một mức giá mới, mặc định áp dụng từ đầu tháng hiện tại. Không sửa/xóa giá
  /// cũ (xem lưu ý lịch sử giá trong `PropertyRate`).
  Future<void> setCurrentRate({
    required String propertyId,
    required MeterType type,
    required int unitPrice,
    DateTime? effectiveFrom,
  }) async {
    await _client.from('property_rates').insert({
      'property_id': propertyId,
      'meter_type': type.dbValue,
      'unit_price': unitPrice,
      'effective_from': _dateOnly(effectiveFrom ??
          DateTime(DateTime.now().year, DateTime.now().month, 1)),
    });
  }

  Future<void> saveBillingSettings(
      {required String propertyId,
      required WaterBillingMethod method,
      required DateTime effectiveFrom,
      int? electricityPrice,
      int? waterPrice,
      int? waterPerPerson,
      int? waterFlat}) async {
    await _client.rpc('save_billing_settings', params: {
      'p_property_id': propertyId,
      'p_water_method': method.dbValue,
      'p_water_per_person': waterPerPerson,
      'p_water_flat': waterFlat,
      'p_effective_from': _dateOnly(effectiveFrom),
      'p_electricity_price': electricityPrice,
      'p_water_price': waterPrice,
    });
  }

  // -------------------------------------------------------------
  // Chỉ số điện / nước (meter_readings)
  // -------------------------------------------------------------

  /// Toàn bộ chỉ số đã ghi của nhà trọ trong một kỳ (tháng) — dùng để
  /// hiển thị bảng nhập chỉ số.
  Future<List<MeterReading>> fetchReadingsForPeriod({
    required String propertyId,
    required DateTime periodMonth,
  }) async {
    final rows = await _client
        .from('meter_readings')
        .select('*, rooms!inner(property_id)')
        .eq('rooms.property_id', propertyId)
        .eq('period_month', _dateOnly(periodMonth));

    return (rows as List)
        .map((row) => MeterReading.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Ghi/sửa chỉ số của một phòng trong một kỳ. `(room_id, meter_type,
  /// period_month)` là duy nhất nên dùng `.upsert()` — nhập lại chỉ số
  /// cùng phòng/tháng sẽ tự cập nhật thay vì báo lỗi trùng.
  ///
  /// [startValue] là số đầu kỳ nhập tay (phòng mới, thay đồng hồ); để `null`
  /// thì số đầu tự lấy từ số cuối của lần ghi gần nhất trước kỳ.
  Future<void> saveMeterReading({
    required String roomId,
    required MeterType type,
    required DateTime periodMonth,
    required double value,
    double? startValue,
    bool clearStart = false,
  }) async {
    try {
      await _client.from('meter_readings').upsert(
        {
          'room_id': roomId,
          'meter_type': type.dbValue,
          'period_month': _dateOnly(periodMonth),
          'reading_value': value,
          // Chỉ gửi số đầu khi có (hoặc cần xóa số nhập tay cũ), để vẫn lưu
          // được trên máy chủ chưa có cột này.
          if (startValue != null || clearStart) 'start_value': startValue,
        },
        onConflict: 'room_id,meter_type,period_month',
      );
    } on PostgrestException catch (e) {
      if (_missingServerFeature(e)) throw const MeterSetupException();
      rethrow;
    }
  }

  static const _correctionSetup = MeterSetupException(
      'Cần cập nhật hệ thống để mở khóa chỉ số đã lập hóa đơn. Hãy báo người quản trị.');

  /// Sửa chỉ số đã dùng trong hóa đơn (chỉ chủ trọ). [apply] = false chỉ xem
  /// trước ảnh hưởng tới các hóa đơn, không lưu gì. [startValue] `null` = số
  /// đầu tự lấy từ số cuối lần ghi trước.
  Future<MeterCorrectionResult> correctMeterReading({
    required String roomId,
    required MeterType type,
    required DateTime periodMonth,
    required double endValue,
    double? startValue,
    String? reason,
    bool apply = false,
  }) async {
    try {
      final json = await _client.rpc('correct_meter_reading', params: {
        'p_room_id': roomId,
        'p_type': type.dbValue,
        'p_period': _dateOnly(periodMonth),
        'p_end': endValue,
        'p_start': startValue,
        'p_reason': reason,
        'p_apply': apply,
      });
      return MeterCorrectionResult.fromJson(
          Map<String, dynamic>.from(json as Map));
    } on PostgrestException catch (e) {
      if (_missingServerFeature(e)) throw _correctionSetup;
      rethrow;
    }
  }

  /// Hóa đơn từ kỳ [from] trở đi có dòng tiền điện/nước đang tính theo đơn
  /// giá khác giá hiện có hiệu lực (chỉ chủ trọ). [apply] = true thì tính lại
  /// các hóa đơn không bị chặn; trả về danh sách như lúc xem trước.
  Future<List<RepriceInvoice>> repriceMeterInvoices({
    required String propertyId,
    required DateTime from,
    bool apply = false,
  }) async {
    try {
      final json = await _client.rpc('reprice_meter_invoices', params: {
        'p_property_id': propertyId,
        'p_from': _dateOnly(DateTime(from.year, from.month, 1)),
        'p_apply': apply,
      });
      final map = Map<String, dynamic>.from(json as Map);
      return [
        for (final i in (map['invoices'] as List? ?? const []))
          RepriceInvoice.fromJson(Map<String, dynamic>.from(i as Map)),
      ];
    } on PostgrestException catch (e) {
      if (_missingServerFeature(e)) return const [];
      rethrow;
    }
  }

  /// Hóa đơn có chỉ số nhưng thiếu dòng tiền điện/nước. [apply] = true thì
  /// thêm các dòng tính được (chỉ chủ trọ). Máy chủ chưa cài thì trả về rỗng.
  Future<List<MissingMeterInvoice>> fillMissingMeterLines({
    required String propertyId,
    bool apply = false,
  }) async {
    try {
      final json = await _client.rpc('fill_missing_meter_lines',
          params: {'p_property_id': propertyId, 'p_apply': apply});
      final map = Map<String, dynamic>.from(json as Map);
      return [
        for (final i in (map['invoices'] as List? ?? const []))
          MissingMeterInvoice.fromJson(Map<String, dynamic>.from(i as Map)),
      ];
    } on PostgrestException catch (e) {
      if (_missingServerFeature(e)) return const [];
      rethrow;
    }
  }

  /// Đường dẫn ảnh đồng hồ của các chỉ số trong kỳ, theo `roomId|loại`.
  Future<Map<String, String>> fetchMeterPhotos({
    required String propertyId,
    required DateTime period,
  }) async {
    final rows = await _client
        .from('meter_readings')
        .select('room_id, meter_type, photo_url, rooms!inner(property_id)')
        .eq('rooms.property_id', propertyId)
        .eq('period_month', _dateOnly(DateTime(period.year, period.month, 1)))
        .not('photo_url', 'is', null);
    return {
      for (final r in rows as List)
        '${r['room_id']}|${r['meter_type']}': r['photo_url'] as String,
    };
  }

  /// Tải ảnh đồng hồ lên kho riêng rồi gắn vào chỉ số đã lưu. Ảnh cũ (nếu có)
  /// được dọn sau khi gắn ảnh mới thành công.
  Future<void> uploadMeterPhoto({
    required String roomId,
    required MeterType type,
    required DateTime period,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final ext = switch (mimeType) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => 'jpg',
    };
    final month = _dateOnly(DateTime(period.year, period.month, 1));
    final path = '$roomId/$month-${type.dbValue}-'
        '${DateTime.now().microsecondsSinceEpoch}.$ext';
    final bucket = _client.storage.from(_meterPhotosBucket);
    await bucket.uploadBinary(path, bytes,
        fileOptions: FileOptions(contentType: mimeType));
    final String? old;
    try {
      old = await _client.rpc('set_meter_photo', params: {
        'p_room_id': roomId,
        'p_type': type.dbValue,
        'p_period': month,
        'p_path': path,
      }) as String?;
    } catch (_) {
      try {
        await bucket.remove([path]);
      } catch (_) {/* file mồ côi, không ảnh hưởng dữ liệu */}
      rethrow;
    }
    if (old != null && old != path) {
      try {
        await bucket.remove([old]);
      } catch (_) {/* nhân viên không có quyền xóa: giữ file cũ */}
    }
  }

  /// Link xem ảnh đồng hồ có hạn 10 phút.
  Future<String> meterPhotoUrl(String path) =>
      _client.storage.from(_meterPhotosBucket).createSignedUrl(path, 600);

  static const _meterPhotosBucket = 'meter-photos';

  /// Nhật ký các lần sửa chỉ số của một phòng, mới nhất trước. Máy chủ chưa
  /// cài phần sửa chỉ số thì trả về rỗng.
  Future<List<MeterCorrectionEntry>> fetchMeterCorrections({
    required String roomId,
    required MeterType type,
  }) async {
    try {
      final rows = await _client.rpc('meter_correction_history', params: {
            'p_room_id': roomId,
            'p_type': type.dbValue,
          }) as List? ??
          const [];
      return [
        for (final row in rows)
          MeterCorrectionEntry.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
    } on PostgrestException catch (e) {
      if (_missingServerFeature(e)) return const [];
      rethrow;
    }
  }

  /// Bảng nhập chỉ số của kỳ: phòng đang thuê, số đầu (số cuối lần trước) và
  /// số cuối đã lưu (`meter_entry_sheet`).
  Future<List<MeterSheetRow>> fetchMeterSheet({
    required String propertyId,
    required DateTime periodMonth,
  }) async {
    try {
      final rows = await _client.rpc('meter_entry_sheet', params: {
            'p_property_id': propertyId,
            'p_period': _dateOnly(periodMonth),
          }) as List? ??
          const [];
      return [
        for (final row in rows)
          MeterSheetRow.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
    } on PostgrestException catch (e) {
      if (!_missingServerFeature(e)) rethrow;
      return _readMeterSheet(propertyId, periodMonth);
    }
  }

  Future<List<MeterSheetRow>> _readMeterSheet(
      String propertyId, DateTime periodMonth) async {
    final period = DateTime(periodMonth.year, periodMonth.month, 1);
    final monthEnd = DateTime(period.year, period.month + 1, 0);
    final results = await Future.wait<List>([
      _client
          .from('rooms')
          .select('id,code,floor')
          .eq('property_id', propertyId)
          .isFilter('deleted_at', null),
      _client
          .from('contracts')
          .select('room_id,status,start_date,ended_at,rooms!inner(property_id)')
          .eq('rooms.property_id', propertyId)
          .lte('start_date', _dateOnly(monthEnd)),
      _client
          .from('invoices')
          .select('room_id,status,rooms!inner(property_id)')
          .eq('rooms.property_id', propertyId)
          .eq('period_month', _dateOnly(period))
          .not('status', 'in', '(draft,void)'),
      _readMeterRows(propertyId, upTo: period),
    ]);
    final withContract = <String>{
      for (final c in results[1])
        if (c['status'] == 'active' ||
            (c['ended_at'] != null &&
                !DateTime.parse(c['ended_at'] as String).isBefore(period)))
          c['room_id'] as String,
    };
    return buildMeterSheet(
      period: period,
      rooms: [
        for (final r in results[0])
          (
            id: r['id'] as String,
            code: r['code'] as String,
            floor: (r['floor'] as num?)?.toInt()
          ),
      ],
      roomsWithContract: withContract,
      lockedRooms: {for (final i in results[2]) i['room_id'] as String},
      readings: results[3].cast<RawMeterReading>(),
    );
  }

  Future<List<RawMeterReading>> _readMeterRows(String propertyId,
      {required DateTime upTo}) async {
    final out = <RawMeterReading>[];
    for (var offset = 0;; offset += 1000) {
      final rows = await _client
          .from('meter_readings')
          .select('*, rooms!inner(property_id)')
          .eq('rooms.property_id', propertyId)
          .lte('period_month', _dateOnly(upTo))
          .order('id')
          .range(offset, offset + 999);
      out.addAll((rows as List).map((r) =>
          RawMeterReading.fromJson(Map<String, dynamic>.from(r as Map))));
      if (rows.length < 1000) return out;
    }
  }

  /// Tiêu thụ và thành tiền theo phòng/tháng trong [from]..[to] (tối đa 24
  /// tháng) (`meter_usage_report`).
  Future<List<MeterUsage>> fetchMeterUsage({
    required String propertyId,
    required DateTime from,
    required DateTime to,
  }) async {
    try {
      final rows = await _client.rpc('meter_usage_report', params: {
            'p_property_id': propertyId,
            'p_from': _dateOnly(from),
            'p_to': _dateOnly(to),
          }) as List? ??
          const [];
      return [
        for (final row in rows)
          MeterUsage.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
    } on PostgrestException catch (e) {
      if (!_missingServerFeature(e)) rethrow;
      final results = await Future.wait<List>([
        _client.from('rooms').select('id,code').eq('property_id', propertyId),
        _client
            .from('property_rates')
            .select('meter_type,unit_price,effective_from')
            .eq('property_id', propertyId)
            .order('created_at')
            .order('id'),
        _readMeterRows(propertyId, upTo: to),
      ]);
      return buildMeterUsage(
        from: from,
        to: to,
        roomCodes: {
          for (final r in results[0]) r['id'] as String: r['code'] as String
        },
        rates: [
          for (final r in results[1])
            (
              type: MeterType.fromDb(r['meter_type'] as String),
              price: _asInt(r['unit_price']),
              effectiveFrom: DateTime.parse(r['effective_from'] as String),
            ),
        ],
        readings: results[2].cast<RawMeterReading>(),
      );
    }
  }

  // -------------------------------------------------------------
  // Hóa đơn (invoices + invoice_items)
  // -------------------------------------------------------------

  static const _invoiceSelectWithJoins =
      '*, rooms!inner(code, property_id), invoice_items(*)';

  Future<List<InvoiceView>> fetchInvoices({
    required String propertyId,
    DateTime? periodMonth,
  }) async {
    final builder = _client
        .from('invoices')
        .select(_invoiceSelectWithJoins)
        .eq('rooms.property_id', propertyId);

    final filtered = periodMonth != null
        ? builder.eq('period_month', _dateOnly(periodMonth))
        : builder;

    final invoices = <InvoiceView>[];
    const pageSize = 500;
    for (var offset = 0;; offset += pageSize) {
      final rows = await filtered
          .order('created_at', ascending: false)
          .order('id')
          .range(offset, offset + pageSize - 1);
      invoices.addAll((rows as List)
          .map((row) => InvoiceView.fromJson(row as Map<String, dynamic>)));
      if (rows.length < pageSize) break;
    }
    return invoices;
  }

  Future<void> deleteInvoice(String invoiceId) async {
    await _client.from('invoices').delete().eq('id', invoiceId);
  }

  /// Mọi hóa đơn CHƯA thanh toán xong (`issued`/`partially_paid`/
  /// `overdue`), không giới hạn theo kỳ — dùng cho tab "Công nợ".
  /// Sắp xếp theo hạn thanh toán gần nhất trước (hóa đơn trễ hạn lâu
  /// nhất lên đầu).
  Future<List<InvoiceView>> fetchOutstandingInvoices(String propertyId) async {
    final all = await fetchInvoices(propertyId: propertyId);
    final outstanding = all
        .where((inv) =>
            inv.status == InvoiceStatus.issued ||
            inv.status == InvoiceStatus.partiallyPaid ||
            inv.status == InvoiceStatus.overdue)
        .toList()
      ..sort((a, b) {
        final da = a.dueDate ?? a.periodMonth;
        final db = b.dueDate ?? b.periodMonth;
        return da.compareTo(db);
      });
    return outstanding;
  }

  /// Số liệu tổng hợp cho Dashboard (doanh thu tháng này + tổng công
  /// nợ hiện tại). Xem [DashboardStats] để biết chính xác ý nghĩa mỗi
  /// số — đặc biệt là doanh thu tính theo NGÀY TRẢ TIỀN, không theo kỳ
  /// hóa đơn.
  Future<DashboardStats> fetchDashboardStats(String propertyId) async {
    final summary = await _fetchFinancialSummary(propertyId, 1);
    final series = summary['series'] as List;
    return DashboardStats(
        revenueThisMonth: _asInt(series.first['amount']),
        outstandingDebt: _asInt(summary['outstanding_debt']));
  }

  Future<List<MonthlyRevenue>> fetchRevenueSeries(
      {required String propertyId, int months = 6}) async {
    final summary = await _fetchFinancialSummary(propertyId, months);
    return (summary['series'] as List)
        .map((row) => MonthlyRevenue(
            month: DateTime.parse(row['month'] as String),
            amount: _asInt(row['amount'])))
        .toList();
  }

  Future<Map<String, dynamic>> _fetchFinancialSummary(
      String propertyId, int months) async {
    if (months < 1 || months > 24) throw ArgumentError.value(months, 'months');
    final now = DateTime.now();
    final periods = List.generate(months, (i) {
      final start = DateTime(now.year, now.month - months + 1 + i, 1);
      final end = DateTime(start.year, start.month + 1, 1);
      return {
        'month': _dateOnly(start),
        'start': start.toUtc().toIso8601String(),
        'end': end.toUtc().toIso8601String()
      };
    });
    try {
      return await _client.rpc('billing_financial_summary', params: {
        'p_property_id': propertyId,
        'p_periods': periods,
      }) as Map<String, dynamic>;
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202' && error.code != '42883') rethrow;
      return _readFinancialSummary(propertyId, periods);
    }
  }

  Future<Map<String, dynamic>> _readFinancialSummary(
      String propertyId, List<Map<String, String>> periods) async {
    final results = await Future.wait([
      _readSummaryInvoices(propertyId),
      _readSummaryPayments(
          propertyId, periods.first['start']!, periods.last['end']!),
    ]);
    // Legacy invoices may include the previous balance in total. Count original
    // charges once and subtract actual receipts at contract level, including
    // receipts formerly attached to a newer consolidated invoice.
    final debtByContract = <String, int>{};
    for (final row in results[0]) {
      if (row['status'] == 'draft' || row['status'] == 'void') continue;
      final contract = row['contract_id'] as String;
      debtByContract[contract] = (debtByContract[contract] ?? 0) +
          _asInt(row['subtotal']) -
          _asInt(row['paid_amount']);
    }
    final series = periods.map((period) {
      final start = DateTime.parse(period['start']!);
      final end = DateTime.parse(period['end']!);
      final amount = results[1].where((row) {
        final date = DateTime.parse(row['paid_at'] as String);
        return !date.isBefore(start) && date.isBefore(end);
      }).fold<int>(0, (sum, row) => sum + _asInt(row['amount']));
      return {'month': period['month'], 'amount': amount};
    }).toList();
    return {
      'outstanding_debt': debtByContract.values
          .fold<int>(0, (sum, value) => sum + (value > 0 ? value : 0)),
      'series': series
    };
  }

  Future<List<Map<String, dynamic>>> _readSummaryInvoices(
      String propertyId) async {
    final records = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += 500) {
      final rows = await _client
          .from('invoices')
          .select(
              'id,contract_id,subtotal,paid_amount,status,rooms!inner(property_id)')
          .eq('rooms.property_id', propertyId)
          .order('id')
          .range(offset, offset + 499);
      records.addAll(
          (rows as List).map((row) => Map<String, dynamic>.from(row as Map)));
      if (rows.length < 500) return records;
    }
  }

  Future<List<Map<String, dynamic>>> _readSummaryPayments(
      String propertyId, String start, String end) async {
    final records = <Map<String, dynamic>>[];
    for (var offset = 0;; offset += 500) {
      final rows = await _client
          .from('payments')
          .select('id,amount,paid_at,invoices!inner(rooms!inner(property_id))')
          .eq('invoices.rooms.property_id', propertyId)
          .eq('kind', 'invoice')
          .gte('paid_at', start)
          .lt('paid_at', end)
          .order('id')
          .range(offset, offset + 499);
      records.addAll(
          (rows as List).map((row) => Map<String, dynamic>.from(row as Map)));
      if (rows.length < 500) return records;
    }
  }

  /// Tạo hóa đơn cho TẤT CẢ phòng đang có hợp đồng hiệu lực
  /// của [property] có thời gian ở giao với kỳ
  /// [periodMonth]. Mỗi phòng xử lý độc lập — lỗi/thiếu dữ liệu ở một
  /// phòng không chặn các phòng còn lại; kết quả từng phòng được trả
  /// về để hiển thị báo cáo cho chủ nhà.
  Future<List<InvoiceGenerationResult>> generateInvoicesForPeriod({
    required Property property,
    required DateTime periodMonth,
  }) async {
    final period = DateTime(periodMonth.year, periodMonth.month, 1);
    final monthEnd = DateTime(period.year, period.month + 1, 0);
    final rows = await _client
        .from('contracts')
        .select('id, status, ended_at, rooms!inner(code, property_id)')
        .eq('rooms.property_id', property.id)
        .lte('start_date', _dateOnly(monthEnd));
    final results = <InvoiceGenerationResult>[];
    for (final row in rows as List) {
      final contract = row as Map<String, dynamic>;
      final ended = contract['ended_at'] as String?;
      if (contract['status'] == 'ended' &&
          (ended == null || DateTime.parse(ended).isBefore(period))) {
        continue;
      }
      final code =
          (contract['rooms'] as Map<String, dynamic>)['code'] as String;
      try {
        final result =
            await _client.rpc('generate_invoice_for_period', params: {
          'p_contract_id': contract['id'],
          'p_period': _dateOnly(period),
        }) as Map<String, dynamic>;
        results.add(InvoiceGenerationResult(
            roomCode: code,
            success: true,
            message: result['already_exists'] == true
                ? 'Đã có hóa đơn đầy đủ cho phòng này trong kỳ; không tạo trùng.'
                : 'Đã phát hành hóa đơn đầy đủ.'));
      } on PostgrestException catch (error) {
        results.add(InvoiceGenerationResult(
            roomCode: code,
            success: false,
            message: error.code == 'PGRST202'
                ? 'Chưa thể tạo hóa đơn lúc này. Vui lòng thử lại hoặc liên hệ hỗ trợ.'
                : userErrorMessage(error)));
      } catch (_) {
        results.add(InvoiceGenerationResult(
            roomCode: code,
            success: false,
            message:
                'Chưa xác nhận được kết quả. Kiểm tra mạng rồi thử lại; hệ thống không tạo trùng hóa đơn.'));
      }
    }
    if (results.isEmpty) {
      return const [
        InvoiceGenerationResult(
            roomCode: '-',
            success: false,
            message: 'Không có hợp đồng phù hợp trong kỳ này.')
      ];
    }
    return results;
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
