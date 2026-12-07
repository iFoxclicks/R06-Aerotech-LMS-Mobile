import 'dart:typed_data';
import 'api_client.dart';
import 'api_constants.dart';

/// Teacher material uploads (/api/material-submissions). Uploads wait for
/// master approval; only then do they appear in the course.
class MaterialSubmissionApi {
  static final ApiClient _c = ApiClient();
  static const _base = '/api/material-submissions';

  static const types = ['Video', 'PPT', 'PDF', 'Document'];

  /// Extension -> material type (same rules as the web detectType()).
  static String detectType(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    if (const ['mp4', 'mov', 'avi', 'webm'].contains(ext)) return 'Video';
    if (const ['ppt', 'pptx'].contains(ext)) return 'PPT';
    if (ext == 'pdf') return 'PDF';
    if (const ['doc', 'docx', 'txt'].contains(ext)) return 'Document';
    return '';
  }

  /// The server only accepts known MIME types, and a picked file has none
  /// attached, so derive it from the extension.
  static String mimeFor(String fileName) {
    switch (fileName.split('.').last.toLowerCase()) {
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'avi':
        return 'video/x-msvideo';
      case 'webm':
        return 'video/webm';
      case 'pdf':
        return 'application/pdf';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      default:
        return 'text/plain';
    }
  }

  static const pickerExtensions = [
    'pdf', 'ppt', 'pptx', 'doc', 'docx', 'txt', 'mp4', 'mov', 'avi', 'webm'
  ];

  static Future<List<Map<String, dynamic>>> getMine({String? subjectId}) async {
    final data = await _c.get('$_base/mine',
        queryParams: subjectId != null ? {'subjectId': subjectId} : null);
    final list = data is List ? data : (data is Map ? data['data'] : null);
    return (list as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static Future<void> create({
    required String courseId,
    required String subjectId,
    String? unitId,
    String? newUnitName,
    required String type,
    required String name,
    String note = '',
    String? filePath,         // Made nullable for Web
    Uint8List? fileBytes,     // Added for Web
    required String fileName,
  }) async {
    await _c.upload(
      _base,
      method: 'POST',
      filePath: filePath,
      fileBytes: fileBytes,
      filename: fileName,
      contentType: mimeFor(fileName),
      fields: {
        'courseId': courseId,
        'subjectId': subjectId,
        if (unitId != null) 'unitId': unitId else 'newUnitName': newUnitName ?? '',
        'type': type,
        'name': name,
        'note': note,
      },
    );
  }

  /// Fix what the master asked for and send it back for review.
  static Future<void> resubmit({
    required String id,
    String? name,
    String? type,
    String? filePath,         // Made nullable for Web
    Uint8List? fileBytes,     // Added for Web
    String? fileName,
  }) async {
    await _c.upload(
      '$_base/$id',
      method: 'PATCH',
      filePath: filePath,
      fileBytes: fileBytes,
      filename: fileName,
      contentType: fileName != null ? mimeFor(fileName) : null,
      fields: {
        if (name != null) 'name': name,
        if (type != null) 'type': type,
      },
    );
  }

  static Future<void> delete(String id) async {
    await _c.delete('$_base/$id');
  }

  // ---- links opened outside the app (authenticated with ?token=) ----
  static String submissionFileUrl(String id) =>
      '${ApiConstants.baseUrl}$_base/$id/file?token=${Uri.encodeComponent(_c.token ?? '')}';

  static String liveMaterialUrl(String courseId, String unitId, String materialId) =>
      '${ApiConstants.baseUrl}${ApiConstants.courses}/$courseId/units/$unitId/materials/$materialId/stream'
      '?token=${Uri.encodeComponent(_c.token ?? '')}';

  /// Approved material already in the course, grouped under each unit.
  /// Returns unitId -> materials. Empty if the course can't be read.
  static Future<Map<String, List<Map<String, dynamic>>>> getLiveMaterials(
      String courseId, String subjectId) async {
    final out = <String, List<Map<String, dynamic>>>{};
    try {
      final course = await _c.get('${ApiConstants.courses}/$courseId');
      if (course is! Map) return out;
      for (final y in (course['years'] as List? ?? [])) {
        for (final sm in ((y as Map)['semesters'] as List? ?? [])) {
          for (final sb in ((sm as Map)['subjects'] as List? ?? [])) {
            if ((sb as Map)['_id']?.toString() != subjectId) continue;
            for (final u in (sb['units'] as List? ?? [])) {
              out[(u as Map)['_id'].toString()] = (u['materials'] as List? ?? [])
                  .whereType<Map>()
                  .map((m) => Map<String, dynamic>.from(m))
                  .toList();
            }
          }
        }
      }
    } catch (_) {}
    return out;
  }
}