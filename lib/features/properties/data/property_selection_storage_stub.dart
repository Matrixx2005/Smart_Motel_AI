/// Cài đặt dự phòng cho các nền tảng KHÔNG phải web — chưa có nơi lưu
/// lâu dài đơn giản tương đương `localStorage`, nên không lưu được;
/// mỗi lần mở app sẽ quay lại nhà trọ đầu tiên (như hành vi cũ).
String? readSelectedPropertyId() => null;

void writeSelectedPropertyId(String? propertyId) {}
