/// Chụp/chọn ảnh đồng hồ. Trên web: mở camera sau của điện thoại (hoặc chọn
/// file trên máy tính) rồi thu nhỏ ảnh thành JPEG trước khi tải lên.
library;

export 'meter_photo_picker_stub.dart'
    if (dart.library.html) 'meter_photo_picker_web.dart';
