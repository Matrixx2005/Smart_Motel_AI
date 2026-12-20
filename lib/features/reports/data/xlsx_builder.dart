import 'dart:convert';
import 'dart:typed_data';

/// Một trang tính: hàng đầu tiên được in đậm làm tiêu đề cột.
class XlsxSheet {
  const XlsxSheet(this.name, this.rows, {this.columnWidths = const []});

  /// Tên trang (tối đa 31 ký tự, không chứa : \ / ? * [ ]).
  final String name;

  /// Ô là `num` (ghi số, Excel cộng/trừ được), `String` hoặc `null` (trống).
  final List<List<Object?>> rows;

  /// Độ rộng cột theo số ký tự; thiếu thì dùng 14.
  final List<double> columnWidths;
}

/// Tạo file Excel .xlsx (Office Open XML) mở được bằng Excel, Google Sheets
/// và LibreOffice, không cần thêm thư viện. File zip dùng kiểu "stored" (không
/// nén) cho đơn giản: báo cáo chỉ vài chục KB.
Uint8List buildXlsx(List<XlsxSheet> sheets) {
  if (sheets.isEmpty) throw ArgumentError('Cần ít nhất một trang tính.');
  final files = <String, String>{
    '[Content_Types].xml': _contentTypes(sheets.length),
    '_rels/.rels': _rootRels,
    'xl/workbook.xml': _workbook(sheets),
    'xl/_rels/workbook.xml.rels': _workbookRels(sheets.length),
    'xl/styles.xml': _styles,
    for (var i = 0; i < sheets.length; i++)
      'xl/worksheets/sheet${i + 1}.xml': _sheet(sheets[i]),
  };
  return _zip({
    for (final e in files.entries) e.key: utf8.encode(e.value),
  });
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    // Ký tự điều khiển không hợp lệ trong XML.
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

String _sheetName(String name, int index) {
  final clean = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  final cut = clean.length > 31 ? clean.substring(0, 31) : clean;
  return cut.isEmpty ? 'Trang ${index + 1}' : cut;
}

String _col(int index) {
  var n = index + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

String _contentTypes(int count) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '${[
      for (var i = 1; i <= count; i++)
        '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
    ].join()}'
    '</Types>';

const _rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>';

String _workbook(List<XlsxSheet> sheets) {
  final used = <String>{};
  final names = <String>[];
  for (var i = 0; i < sheets.length; i++) {
    var name = _sheetName(sheets[i].name, i);
    while (!used.add(name.toLowerCase())) {
      name = _sheetName(
          '${name.substring(0, name.length.clamp(0, 27))} ${i + 1}', i);
    }
    names.add(name);
  }
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      '${[
    for (var i = 0; i < names.length; i++)
      '<sheet name="${_esc(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'
  ].join()}'
      '</sheets></workbook>';
}

String _workbookRels(int count) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '${[
      for (var i = 1; i <= count; i++)
        '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'
    ].join()}'
    '<Relationship Id="rId${count + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '</Relationships>';

// Kiểu 0: thường. 1: đậm (tiêu đề). 2: số có dấu ngăn nghìn. 3: số đậm.
const _styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="4">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="3" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="3" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';

String _sheet(XlsxSheet sheet) {
  final b = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
  final cols = sheet.rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
  if (cols > 0) {
    b.write('<cols>');
    for (var c = 0; c < cols; c++) {
      final w = c < sheet.columnWidths.length ? sheet.columnWidths[c] : 14.0;
      b.write(
          '<col min="${c + 1}" max="${c + 1}" width="$w" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < sheet.rows.length; r++) {
    final row = sheet.rows[r];
    final bold = r == 0;
    b.write('<row r="${r + 1}">');
    for (var c = 0; c < row.length; c++) {
      final v = row[c];
      final ref = '${_col(c)}${r + 1}';
      if (v == null) continue;
      if (v is num && v.isFinite) {
        // Số nguyên (tiền, số phòng) có dấu ngăn nghìn; số lẻ (tỷ lệ %) để
        // kiểu chung cho khỏi bị làm tròn khi hiển thị.
        final style = v is int || v == v.roundToDouble()
            ? (bold ? 3 : 2)
            : (bold ? 1 : 0);
        b.write('<c r="$ref" s="$style"><v>$v</v></c>');
      } else {
        b.write('<c r="$ref" t="inlineStr"${bold ? ' s="1"' : ''}>'
            '<is><t xml:space="preserve">${_esc(v.toString())}</t></is></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

// --- Zip (stored) -----------------------------------------------------------

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final byte in data) {
    c = _crcTable[(c ^ byte) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List _zip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final data = e.value;
    final crc = _crc32(data);
    final offset = out.length;
    // Local file header.
    u32(out, 0x04034b50);
    u16(out, 20); // version needed
    u16(out, 0x0800); // UTF-8 names
    u16(out, 0); // stored
    u16(out, 0); // time
    u16(out, 0x21); // date: 1980-01-01
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, name.length);
    u16(out, 0);
    out.add(name);
    out.add(data);
    // Central directory entry.
    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0x0800);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, data.length);
    u32(central, data.length);
    u16(central, name.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(name);
  }
  final centralOffset = out.length;
  final centralBytes = central.takeBytes();
  out.add(centralBytes);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, files.length);
  u16(out, files.length);
  u32(out, centralBytes.length);
  u32(out, centralOffset);
  u16(out, 0);
  return out.takeBytes();
}
