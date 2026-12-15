import '../../rooms/data/picked_image.dart';
import '../domain/request_evidence.dart';

Future<List<PickedImage>> pickRequestEvidence({
  required bool camera,
  required int remaining,
}) async {
  throw const TenantRequestValidationException(
    'Chọn/chụp ảnh hiện hỗ trợ trên trình duyệt web.',
  );
}
