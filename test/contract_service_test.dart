import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/services/domain/contract_service.dart';
import 'package:quan_li_nha_tro/features/services/domain/property_service.dart';

void main() {
  group('ContractServiceView.fromJson', () {
    test(
        'parse dịch vụ đang hoạt động, tính đúng amount = quantity × unitPrice',
        () {
      final view = ContractServiceView.fromJson({
        'service_id': 'svc1',
        'quantity': 2,
        'property_services': {
          'name': 'Gửi xe',
          'unit_price': 50000,
          'billing_type': 'per_vehicle',
          'is_active': true,
        },
      });

      expect(view.serviceName, 'Gửi xe');
      expect(view.billingType, ServiceBillingType.perVehicle);
      expect(view.quantity, 2);
      expect(view.unitPrice, 50000);
      expect(view.amount, 100000);
      expect(view.isActive, isTrue);
    });

    test('quantity dạng String (tùy driver trả về cho smallint) vẫn parse đúng',
        () {
      final view = ContractServiceView.fromJson({
        'service_id': 'svc1',
        'quantity': '3',
        'property_services': {
          'name': 'Wifi',
          'unit_price': 100000,
          'billing_type': 'per_room',
          'is_active': true,
        },
      });

      expect(view.quantity, 3);
      expect(view.amount, 300000);
    });

    test(
        'dịch vụ đã ngừng hoạt động (is_active = false) vẫn parse được để hiển thị cảnh báo',
        () {
      final view = ContractServiceView.fromJson({
        'service_id': 'svc1',
        'quantity': 1,
        'property_services': {
          'name': 'Thang máy',
          'unit_price': 30000,
          'billing_type': 'per_room',
          'is_active': false,
        },
      });

      expect(view.isActive, isFalse);
      // amount vẫn tính được (để hiển thị "sẽ không tính vào hóa đơn"),
      // chỉ BillingRepository mới là nơi quyết định bỏ qua khi tạo hóa đơn.
      expect(view.amount, 30000);
    });

    test(
        'property_services null (dịch vụ gốc đã bị xóa) rơi về giá trị mặc định an toàn',
        () {
      final view = ContractServiceView.fromJson({
        'service_id': 'svc1',
        'quantity': 1,
      });

      expect(view.serviceName, '(dịch vụ đã xóa)');
      expect(view.unitPrice, 0);
      expect(view.isActive, isFalse);
      expect(view.amount, 0);
    });
  });
}
