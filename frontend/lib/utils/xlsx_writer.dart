import 'package:archive/archive.dart';

/// Minimal .xlsx writer (no `excel` package, which clashes with archive 4.x).
/// Supports multiple sheets, text / number cells, column widths and bold rows.
class XlsxSheet {
  final String name;
  final List<List<dynamic>> rows;
  final List<double> widths;
  final Set<int> boldRows; // 0-based row indexes drawn bold
  const XlsxSheet(this.name, this.rows, {this.widths = const [], this.boldRows = const {}});
}

String _esc(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _col(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

String _sheetXml(XlsxSheet sh) {
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
  if (sh.widths.isNotEmpty) {
    b.write('<cols>');
    for (var i = 0; i < sh.widths.length; i++) {
      b.write('<col min="${i + 1}" max="${i + 1}" width="${sh.widths[i]}" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < sh.rows.length; r++) {
    final bold = sh.boldRows.contains(r) ? ' s="1"' : '';
    b.write('<row r="${r + 1}">');
    final row = sh.rows[r];
    for (var c = 0; c < row.length; c++) {
      final v = row[c];
      final ref = '${_col(c)}${r + 1}';
      if (v == null || (v is String && v.isEmpty)) continue;
      if (v is num && v.isFinite) {
        b.write('<c r="$ref"$bold><v>$v</v></c>');
      } else {
        b.write('<c r="$ref"$bold t="inlineStr"><is><t xml:space="preserve">${_esc(v.toString())}</t></is></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

List<int> buildXlsx(List<XlsxSheet> sheets) {
  const hdr = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  final ar = Archive();

  final ct = StringBuffer('$hdr<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  for (var i = 0; i < sheets.length; i++) {
    ct.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
  }
  ct.write('</Types>');
  ar.addFile(ArchiveFile.string('[Content_Types].xml', ct.toString()));

  ar.addFile(ArchiveFile.string(
    '_rels/.rels',
    '$hdr<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
  ));

  final wb = StringBuffer('$hdr<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final rels = StringBuffer('$hdr<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < sheets.length; i++) {
    var name = _esc(sheets[i].name.replaceAll(RegExp(r'[\\/?*\[\]:]'), ' '));
    if (name.length > 31) name = name.substring(0, 31);
    wb.write('<sheet name="$name" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    rels.write('<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>');
    ar.addFile(ArchiveFile.string('xl/worksheets/sheet${i + 1}.xml', _sheetXml(sheets[i])));
  }
  wb.write('</sheets></workbook>');
  rels.write('<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>');
  ar.addFile(ArchiveFile.string('xl/workbook.xml', wb.toString()));
  ar.addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', rels.toString()));

  ar.addFile(ArchiveFile.string(
    'xl/styles.xml',
    '$hdr<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
        '</styleSheet>',
  ));

  final out = ZipEncoder().encode(ar);
  return out;
}
