/// Xây chuỗi HTML in được cho một hợp đồng đã render từ mẫu (xem
/// `ContractTemplateRenderer`) — cùng kỹ thuật với
/// `invoice_html_builder.dart`: mở tab mới + `window.print()` để
/// người dùng "Lưu dưới dạng PDF" ngay trong hộp thoại in của trình
/// duyệt, không cần thêm package PDF (giữ đúng font tiếng Việt).
String buildContractHtml({
  required String renderedContent,
  required String roomCode,
  String? tenantSignatureBase64,
  String? landlordSignatureBase64,
}) {
  String esc(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  // Nội dung mẫu là văn bản thuần (xuống dòng bằng \n) — chuyển sang
  // HTML bằng cách escape rồi thay \n thành <br>, giữ đúng định dạng
  // người dùng đã soạn trong dialog cài đặt mẫu.
  final contentHtml = esc(renderedContent).replaceAll('\n', '<br>');

  String signatureBlock(String label, String? base64Png) {
    final img = base64Png != null
        ? '<img src="${esc(base64Png)}" class="sig-img" />'
        : '<div class="sig-placeholder">(chưa ký)</div>';
    return '''
      <div class="sig-col">
        <div class="sig-box">$img</div>
        <div class="sig-label">$label</div>
      </div>''';
  }

  return '''
<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="UTF-8">
<title>Hợp đồng thuê phòng ${esc(roomCode)}</title>
<style>
  * { box-sizing: border-box; }
  body {
    font-family: -apple-system, 'Segoe UI', Roboto, Arial, sans-serif;
    color: #1a1a1a;
    margin: 0;
    padding: 32px;
    line-height: 1.6;
  }
  .contract { max-width: 720px; margin: 0 auto; font-size: 14px; }
  .content { white-space: normal; }
  .signatures { display: flex; justify-content: space-between; margin-top: 40px; gap: 24px; }
  .sig-col { flex: 1; text-align: center; }
  .sig-box {
    height: 90px; border: 1px dashed #bbb; border-radius: 6px;
    display: flex; align-items: center; justify-content: center; margin-bottom: 6px;
  }
  .sig-img { max-height: 80px; max-width: 100%; }
  .sig-placeholder { color: #999; font-size: 12px; }
  .sig-label { font-weight: 600; font-size: 13px; }
  .print-bar { text-align: center; margin-bottom: 20px; }
  .print-bar button {
    padding: 10px 20px; font-size: 14px; border: none; border-radius: 6px;
    background: #1565C0; color: white; cursor: pointer;
  }
  @media print {
    .print-bar { display: none; }
    body { padding: 0; }
  }
</style>
</head>
<body>
  <div class="print-bar">
    <button onclick="window.print()">In / Lưu PDF</button>
  </div>
  <div class="contract">
    <div class="content">$contentHtml</div>
    <div class="signatures">
      ${signatureBlock('Bên cho thuê', landlordSignatureBase64)}
      ${signatureBlock('Bên thuê', tenantSignatureBase64)}
    </div>
  </div>
</body>
</html>
''';
}
