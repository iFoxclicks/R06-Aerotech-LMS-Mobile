import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
// Web-only download path (used when kIsWeb is true)
import 'package:universal_html/html.dart' as html;

const kMimeXlsx = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const kMimePdf = 'application/pdf';
const kMimeCsv = 'text/csv';

/// File-name safe fragment: letters, digits, dot, dash, underscore.
String safeFileName(String s) =>
    s.replaceAll(RegExp(r'[^\w.\-]+'), '_').replaceAll(RegExp(r'_+'), '_').replaceAll(RegExp(r'^_|_$'), '');

/// Saves [bytes] as [filename] and hands it to the user:
///  * Android / iOS: writes to a temp file and opens the share / save sheet
///    (Save to Files, Drive, WhatsApp, email ...).
///  * Web build: triggers a normal browser download.
Future<void> saveAndShareBytes(
  List<int> bytes,
  String filename,
  String mime, {
  String? subject,
}) async {
  if (kIsWeb) {
    final blob = html.Blob([Uint8List.fromList(bytes)], mime);
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..click();
    html.Url.revokeObjectUrl(url);
    return;
  }
  final tmp = await getTemporaryDirectory();
  final file = File('${tmp.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(file.path, mimeType: mime, name: filename)],
    subject: subject ?? filename,
  );
}

String _csvCell(dynamic v) {
  final s = (v ?? '').toString();
  return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// Builds CSV text (with a UTF-8 BOM so Excel opens Indian-language text correctly).
String buildCsv(List<String> headers, List<List<dynamic>> rows) {
  final b = StringBuffer('\uFEFF');
  b.writeln(headers.map(_csvCell).join(','));
  for (final r in rows) {
    b.writeln(r.map(_csvCell).join(','));
  }
  return b.toString();
}

Future<void> exportCsvFile(
  String filename,
  List<String> headers,
  List<List<dynamic>> rows, {
  String? subject,
}) =>
    saveAndShareBytes(utf8.encode(buildCsv(headers, rows)), filename, kMimeCsv, subject: subject);
