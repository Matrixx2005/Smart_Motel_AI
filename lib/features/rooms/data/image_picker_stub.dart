/// Dự phòng cho Android/iOS/desktop — chưa có cách chọn ảnh ở các nền
/// tảng này (cần thêm package như `image_picker`, sẽ bổ sung khi build
/// bản app di động thật). [imagePickingSupported] = false để UI báo
/// người dùng biết thao tác chưa khả dụng thay vì gọi vào khoảng không.
library;

import 'picked_image.dart';

const bool imagePickingSupported = false;

Future<List<PickedImage>> pickImages() async => const [];
