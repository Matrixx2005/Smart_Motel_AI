/// Ghép một danh sách các dòng (mỗi dòng là một danh sách giá trị)
/// thành một chuỗi CSV chuẩn (RFC 4180 đơn giản hóa): tự động bọc
/// trong dấu `"..."` và escape dấu `"` thành `""` cho các giá trị có
/// chứa dấu phẩy, dấu `"`, hoặc dấu xuống dòng. Dùng chung cho mọi màn
/// hình cần xuất CSV (hiện tại: trang Báo cáo).
String buildCsv(List<List<Object?>> rows) {
  return rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
}

String _csvCell(Object? value) {
  final text = value?.toString() ?? '';
  final needsQuoting =
      text.contains(',') || text.contains('"') || text.contains('\n');
  if (!needsQuoting) return text;
  return '"${text.replaceAll('"', '""')}"';
}
