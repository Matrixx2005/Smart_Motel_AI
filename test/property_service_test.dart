import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/services/domain/property_service.dart';

void main() {
  group('ServiceBillingType', () {
    test('fromDb parses mỗi giá trị enum Postgres đúng', () {
      expect(ServiceBillingType.fromDb('per_room'), ServiceBillingType.perRoom);
      expect(ServiceBillingType.fromDb('per_person'),
          ServiceBillingType.perPerson);
      expect(ServiceBillingType.fromDb('per_vehicle'),
          ServiceBillingType.perVehicle);
    });

    test('fromDb rơi về perRoom khi giá trị lạ/không nhận diện được', () {
      expect(ServiceBillingType.fromDb('unknown'), ServiceBillingType.perRoom);
    });
  });

  group('PropertyService.fromJson', () {
    test('parse đầy đủ các trường, kể cả is_active = false', () {
      final service = PropertyService.fromJson({
        'id': 's1',
        'property_id': 'p1',
        'name': 'Wifi',
        'unit_price': 100000,
        'billing_type': 'per_room',
        'is_active': false,
        'created_at': '2026-01-01T00:00:00Z',
      });

      expect(service.id, 's1');
      expect(service.name, 'Wifi');
      expect(service.unitPrice, 100000);
      expect(service.billingType, ServiceBillingType.perRoom);
      expect(service.isActive, isFalse);
    });

    test('is_active mặc định true khi thiếu trong JSON', () {
      final service = PropertyService.fromJson({
        'id': 's1',
        'property_id': 'p1',
        'name': 'Gửi xe',
        'unit_price': '50000',
        'billing_type': 'per_vehicle',
        'created_at': '2026-01-01T00:00:00Z',
      });

      expect(service.isActive, isTrue);
      // unit_price trả về dạng String (tùy driver) vẫn phải parse đúng.
      expect(service.unitPrice, 50000);
    });

    test('billing_type mặc định perRoom khi thiếu trong JSON', () {
      final service = PropertyService.fromJson({
        'id': 's1',
        'property_id': 'p1',
        'name': 'Vệ sinh chung',
        'unit_price': 20000,
        'created_at': '2026-01-01T00:00:00Z',
      });

      expect(service.billingType, ServiceBillingType.perRoom);
    });
  });
}
