import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'file_export.dart';
import 'xlsx_writer.dart';

/// Port of the web `attendanceReports/exporters.js`.
/// [format] is 'xlsx' or 'pdf'. Both exporters are fed exactly the rows /
/// days that are on screen, so what is downloaded is what the master sees.

const _navy = PdfColor.fromInt(0xFF142C57);
const _gold = PdfColor.fromInt(0xFFD4A06A);
const _ink = PdfColor.fromInt(0xFF282C3A);
const _stripe = PdfColor.fromInt(0xFFF9F7F5);

String _s(dynamic v) => (v ?? '').toString().trim();

/// Helvetica in the PDF package is Latin-1 only, so strip anything else.
String _ascii(dynamic v) => _s(v)
    .replaceAll(RegExp(r'[\u2013\u2014]'), '-')
    .replaceAll('\u00b7', '|')
    .replaceAll(RegExp(r'[^\x20-\x7E\u00A0-\u00FF]'), '');

String _stamp() {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final n = DateTime.now();
  final h = n.hour % 12 == 0 ? 12 : n.hour % 12;
  return '${n.day.toString().padLeft(2, '0')} ${m[n.month - 1]} ${n.year}, '
      '${h.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')} ${n.hour >= 12 ? 'pm' : 'am'}';
}

String _fmtTime(dynamic iso) {
  final raw = _s(iso);
  if (raw.isEmpty) return '';
  final d = DateTime.tryParse(raw)?.toLocal();
  if (d == null) return raw;
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${h.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'pm' : 'am'}';
}

String _weekday(dynamic ymd) {
  final d = DateTime.tryParse('${_s(ymd)}T00:00:00Z');
  if (d == null) return '';
  return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];
}

num? _num(dynamic v) => v is num ? v : num.tryParse(_s(v));

String _pctText(dynamic v) {
  final n = _num(v);
  if (n == null) return '-';
  return n == n.roundToDouble() ? '${n.toInt()}%' : '${n.toStringAsFixed(1)}%';
}

PdfColor _pctColor(num? v) => v == null
    ? const PdfColor.fromInt(0xFFB7B9C6)
    : v >= 95
        ? const PdfColor.fromInt(0xFF179360)
        : v >= 85
            ? const PdfColor.fromInt(0xFF21B5B8)
            : v >= 75
                ? const PdfColor.fromInt(0xFFD99200)
                : const PdfColor.fromInt(0xFFEF4B5F);

PdfColor _statusColor(String s) {
  if (RegExp(r'absent|missed', caseSensitive: false).hasMatch(s)) return const PdfColor.fromInt(0xFFEF4B5F);
  if (RegExp(r'late', caseSensitive: false).hasMatch(s)) return const PdfColor.fromInt(0xFFC08E58);
  if (RegExp(r'present|punched', caseSensitive: false).hasMatch(s)) return const PdfColor.fromInt(0xFF179360);
  if (RegExp(r'leave', caseSensitive: false).hasMatch(s)) return const PdfColor.fromInt(0xFFB5794A);
  return const PdfColor.fromInt(0xFF6B6E7D);
}

class _Cols {
  final List<String> head;
  final List<dynamic> Function(Map<String, dynamic> r, int i) row;
  final int? pctCol;
  final int? statusCol;
  const _Cols(this.head, this.row, {this.pctCol, this.statusCol});
}

_Cols _columnsFor(String mode, String kind) {
  if (kind == 'director') {
    return _Cols(['#', 'Name', 'Colleges'], (r, i) => [i + 1, r['name'], r['college']]);
  }
  final isT = kind == 'teacher';
  if (mode == 'hourly') {
    return _Cols(
      ['#', 'Name', isT ? 'Employee ID' : 'Roll no.', 'College', 'Branch', 'Department', 'Period', 'Subject', 'Status', 'Late (min)', 'Room', 'Marked by', 'Time'],
      (r, i) => [i + 1, r['name'], r['code'], r['college'], r['branch'], r['department'], r['period'], r['subject'], r['status'], r['late'] ?? 0, r['room'], r['markedBy'], _fmtTime(r['time'])],
      statusCol: 8,
    );
  }
  return _Cols(
    ['#', 'Name', isT ? 'Employee ID' : 'Roll no.', isT ? 'Designation' : 'Batch / Section', 'College', 'Branch', 'Department', 'Today', 'Working days', 'Present', 'Half day', 'Leave', 'Absent', 'Late periods', 'Attendance %'],
    (r, i) => [
      i + 1, r['name'], r['code'], r['extra'], r['college'], r['branch'], r['department'],
      _s(r['todayStatus']).isEmpty ? 'Not marked' : r['todayStatus'],
      r['workingDays'] ?? '', r['present'] ?? '', r['half'] ?? '', r['leave'] ?? '', r['absent'] ?? '', r['late'] ?? '',
      _num(r['pct']) ?? '-',
    ],
    pctCol: 14,
  );
}

class AttendanceReportMeta {
  final String kindLabel; // Teacher | Student | Director
  final String windowLabel; // Today | Week | Hourly ...
  final String rangeLabel;
  final String period; // hourly only
  final List<String> scope;
  final int selectedCount;
  final int count;
  final num? avgPct;
  const AttendanceReportMeta({
    required this.kindLabel,
    required this.windowLabel,
    required this.rangeLabel,
    this.period = '',
    this.scope = const [],
    this.selectedCount = 0,
    required this.count,
    this.avgPct,
  });

  String get scopeText => selectedCount > 0
      ? '$selectedCount selected ${kindLabel.toLowerCase()}'
      : (scope.isEmpty ? 'All colleges' : scope.join(' / '));

  bool get hourly => windowLabel == 'Hourly';
}

List<List<String>> _metaLines(AttendanceReportMeta m) => [
      ['Report', '${m.kindLabel} attendance - ${m.windowLabel}'],
      ['Period', m.rangeLabel + (m.period.isNotEmpty ? ' | ${m.period}' : (m.hourly ? ' | All periods' : ''))],
      ['Scope', m.scopeText],
      ['Records', '${m.count}'],
      if (m.avgPct != null) [m.hourly ? 'Attended' : 'Average attendance', _pctText(m.avgPct)],
      ['Generated', _stamp()],
    ];

pw.Widget _cell(String text, {bool head = false, PdfColor? color, bool bold = false, double size = 7.5, pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3.5),
      child: pw.Text(
        _ascii(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: size,
          color: head ? PdfColors.white : (color ?? _ink),
          fontWeight: (head || bold) ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );

pw.Table _table(List<String> head, List<List<dynamic>> body, {int? pctCol, int? statusCol, double size = 7.5, Map<int, pw.TableColumnWidth>? widths}) {
  return pw.Table(
    columnWidths: widths,
    defaultColumnWidth: const pw.FlexColumnWidth(),
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: _navy),
        children: [for (final h in head) _cell(h, head: true, size: size)],
      ),
      for (var r = 0; r < body.length; r++)
        pw.TableRow(
          decoration: pw.BoxDecoration(color: r.isOdd ? _stripe : PdfColors.white),
          children: [
            for (var c = 0; c < body[r].length; c++)
              if (pctCol == c)
                _cell(_pctText(body[r][c]), color: _pctColor(_num(body[r][c])), bold: true, size: size)
              else if (statusCol == c)
                _cell(_s(body[r][c]), color: _statusColor(_s(body[r][c])), bold: true, size: size)
              else
                _cell(_s(body[r][c]), size: size),
          ],
        ),
    ],
  );
}

pw.Widget _footer(pw.Context ctx, {String left = 'Confidential - generated from the R06 Aerotech LMS'}) => pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(left, style: const pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF8C90A0))),
        pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF8C90A0))),
      ],
    );

/// ---------------------------------------------------------------------
/// List report (Attendance Reports screen)
/// ---------------------------------------------------------------------
Future<void> exportAttendanceReport({
  required String format,
  required String mode, // 'hourly' | 'range'
  required String kind, // teacher | student | director
  required List<Map<String, dynamic>> rows,
  required AttendanceReportMeta meta,
}) async {
  final cols = _columnsFor(mode, kind);
  final body = [for (var i = 0; i < rows.length; i++) cols.row(rows[i], i)];
  final name = safeFileName('attendance_${meta.kindLabel}_${meta.windowLabel}_${meta.rangeLabel}'
      '${meta.period.isNotEmpty ? '_${meta.period}' : ''}${meta.selectedCount > 0 ? '_selected' : ''}');

  if (format == 'xlsx') {
    final top = _metaLines(meta);
    final widths = <double>[
      for (var i = 0; i < cols.head.length; i++)
        () {
          var w = cols.head[i].length + 2;
          for (final r in body.take(200)) {
            final len = _s(r[i]).length + 2;
            if (len > w) w = len;
          }
          return (w > 34 ? 34 : w).toDouble();
        }()
    ];
    final bytes = buildXlsx([
      XlsxSheet(
        'Attendance',
        [...top, <dynamic>[], cols.head, ...body],
        widths: widths,
        boldRows: {top.length + 1},
      ),
    ]);
    await saveAndShareBytes(bytes, '$name.xlsx', kMimeXlsx, subject: '${meta.kindLabel} attendance report');
    return;
  }

  final doc = pw.Document(title: '${meta.kindLabel} Attendance Report');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(24, 24, 24, 30),
      header: (ctx) => ctx.pageNumber > 1
          ? pw.SizedBox()
          : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Container(
                padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
                color: _navy,
                child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Text(_ascii('${meta.kindLabel} Attendance Report'), style: pw.TextStyle(fontSize: 17, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(height: 3),
                    pw.Text(_ascii('${meta.windowLabel}  |  ${meta.rangeLabel}${meta.period.isNotEmpty ? '  |  ${meta.period}' : ''}'), style: const pw.TextStyle(fontSize: 9.5, color: _gold)),
                  ]),
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                    pw.Text('R06 Aerotech - Master Console', style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.white)),
                    pw.SizedBox(height: 3),
                    pw.Text(_ascii('Generated ${_stamp()}'), style: const pw.TextStyle(fontSize: 9, color: PdfColor.fromInt(0xFFC8D0E0))),
                  ]),
                ]),
              ),
              pw.Container(height: 3, color: _gold),
              pw.SizedBox(height: 8),
              pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                pw.Text(_ascii('Scope: ${meta.scopeText}'), style: const pw.TextStyle(fontSize: 9, color: PdfColor.fromInt(0xFF3C4050))),
                pw.Text(
                  _ascii('Records: ${meta.count}${meta.avgPct != null ? '     ${meta.hourly ? 'Attended' : 'Average'}: ${_pctText(meta.avgPct)}' : ''}'),
                  style: const pw.TextStyle(fontSize: 9, color: PdfColor.fromInt(0xFF3C4050)),
                ),
              ]),
              pw.SizedBox(height: 8),
            ]),
      footer: (ctx) => _footer(ctx),
      build: (ctx) => [
        _table(
          cols.head,
          body,
          pctCol: cols.pctCol,
          statusCol: cols.statusCol,
          widths: kind == 'director' ? null : {0: pw.FixedColumnWidth(22), 1: pw.FlexColumnWidth(2.2)},
        ),
      ],
    ),
  );
  await saveAndShareBytes(await doc.save(), '$name.pdf', kMimePdf, subject: '${meta.kindLabel} attendance report');
}

/// ---------------------------------------------------------------------
/// One person's record (Person attendance screen)
/// ---------------------------------------------------------------------
Future<void> exportAttendancePerson({
  required String format,
  required String kind, // teacher | student | director
  required Map<String, dynamic> profile,
  required String rangeLabel,
  required Map<String, dynamic> stats,
  required List<Map<String, dynamic>> days,
}) async {
  final isT = kind == 'teacher';
  final name = safeFileName('attendance_${_s(profile['name'])}_$rangeLabel');

  List<Map<String, dynamic>> periodsOf(Map<String, dynamic> d) =>
      (d['periods'] is List ? d['periods'] as List : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  const attended = ['Present', 'Punched In', 'Late', 'Half Day'];

  final dailyHead = ['Date', 'Day', 'Status', 'Periods', 'Attended', 'Late', 'First in', 'Remarks'];
  final daily = <List<dynamic>>[];
  final perHead = ['Date', 'Period', 'Subject', 'Status', 'Late (min)', 'Room', 'Marked by', 'Time', 'Note'];
  final per = <List<dynamic>>[];
  for (final d in days) {
    final ps = periodsOf(d);
    final att = ps.where((p) => attended.contains(_s(p['st']))).length;
    final late = ps.where((p) => _s(p['st']) == 'Late' || (_num(p['late']) ?? 0) > 0).length;
    final firstT = _s(d['in']).isNotEmpty ? d['in'] : ps.firstWhere((p) => _s(p['t']).isNotEmpty, orElse: () => <String, dynamic>{})['t'];
    daily.add([d['d'], _weekday(d['d']), d['s'], ps.length, att, late, _fmtTime(firstT), d['rm'] ?? '']);
    for (final p in ps) {
      per.add([
        d['d'], p['p'], p['sub'], p['st'], p['late'] ?? 0, p['room'], p['by'], _fmtTime(p['t']),
        [if (p['sp'] == true) 'Special class', if (p['sb'] == true) 'Substitute', if (_s(p['rm']).isNotEmpty) _s(p['rm'])].join(', '),
      ]);
    }
  }

  final kv = <List<dynamic>>[
    ['Name', profile['name']],
    [isT ? 'Employee ID' : 'Roll no.', profile['code']],
    ['College', profile['college']],
    ['Branch', profile['branch']],
    ['Department', profile['department']],
    [isT ? 'Designation' : 'Batch / Section', profile['extra']],
    ['Period', rangeLabel],
    ['Attendance', _pctText(stats['pct'])],
    ['Working days', stats['workingDays']],
    ['Present', stats['present']],
    ['Half days', stats['half']],
    ['Leave', stats['leave']],
    ['Absent', stats['absent']],
    ['Periods attended', '${stats['periodsAttended']} of ${stats['periodsTotal']}'],
    ['Late periods', stats['late']],
    ['Generated', _stamp()],
  ];

  if (format == 'xlsx') {
    final bytes = buildXlsx([
      XlsxSheet('Summary', kv, widths: const [20, 40], boldRows: {for (var i = 0; i < kv.length; i++) i}),
      XlsxSheet('Daily', [dailyHead, ...daily], widths: const [12, 6, 18, 9, 10, 7, 10, 30], boldRows: const {0}),
      if (per.isNotEmpty)
        XlsxSheet('Periods', [perHead, ...per], widths: const [12, 14, 28, 14, 10, 10, 20, 10, 30], boldRows: const {0}),
    ]);
    await saveAndShareBytes(bytes, '$name.xlsx', kMimeXlsx, subject: 'Attendance record - ${_s(profile['name'])}');
    return;
  }

  final pct = _num(stats['pct']);
  final cards = <List<dynamic>>[
    ['Working days', stats['workingDays']], ['Present', stats['present']], ['Half days', stats['half']],
    ['Leave', stats['leave']], ['Absent', stats['absent']], ['Late periods', stats['late']],
  ];
  final doc = pw.Document(title: 'Attendance record - ${_s(profile['name'])}');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 30),
      footer: (ctx) => _footer(ctx, left: _ascii('Generated ${_stamp()}')),
      build: (ctx) => [
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(14, 14, 14, 14),
          color: _navy,
          child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(_ascii(profile['name']), style: pw.TextStyle(fontSize: 18, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Text(_ascii([_s(profile['code']), _s(profile['extra'])].where((e) => e.isNotEmpty).join('  |  ')), style: const pw.TextStyle(fontSize: 9.5, color: _gold)),
                pw.SizedBox(height: 3),
                pw.Text(_ascii([_s(profile['department']), _s(profile['branch']), _s(profile['college'])].where((e) => e.isNotEmpty).join('  |  ')), style: const pw.TextStyle(fontSize: 9.5, color: PdfColor.fromInt(0xFFD2D8E6))),
                pw.SizedBox(height: 3),
                pw.Text(_ascii('Attendance record - $rangeLabel'), style: const pw.TextStyle(fontSize: 9.5, color: PdfColor.fromInt(0xFFD2D8E6))),
              ]),
            ),
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text(_pctText(pct), style: pw.TextStyle(fontSize: 30, color: _pctColor(pct), fontWeight: pw.FontWeight.bold)),
              pw.Text('ATTENDANCE', style: const pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFFD2D8E6))),
            ]),
          ]),
        ),
        pw.Container(height: 3, color: _gold),
        pw.SizedBox(height: 14),
        pw.Row(children: [
          for (var i = 0; i < cards.length; i++) ...[
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.symmetric(vertical: 8),
                decoration: pw.BoxDecoration(color: const PdfColor.fromInt(0xFFF6F4F1), borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(children: [
                  pw.Text('${cards[i][1] ?? 0}', style: pw.TextStyle(fontSize: 15, color: _navy, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 2),
                  pw.Text(cards[i][0] as String, style: const pw.TextStyle(fontSize: 7.5, color: PdfColor.fromInt(0xFF6E7282))),
                ]),
              ),
            ),
            if (i < cards.length - 1) pw.SizedBox(width: 8),
          ],
        ]),
        pw.SizedBox(height: 14),
        _table(dailyHead, daily, statusCol: 2, size: 8),
        if (per.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.Text('Period-wise detail', style: pw.TextStyle(fontSize: 12, color: _navy, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          _table(perHead, per, statusCol: 3, size: 7.5),
        ],
      ],
    ),
  );
  await saveAndShareBytes(await doc.save(), '$name.pdf', kMimePdf, subject: 'Attendance record - ${_s(profile['name'])}');
}
