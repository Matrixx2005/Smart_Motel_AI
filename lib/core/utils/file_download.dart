/// Tải tệp về máy — chọn cài đặt web (anchor + Blob) hoặc bản dự phòng.
library;

export 'file_download_stub.dart'
    if (dart.library.js_interop) 'file_download_web.dart';
