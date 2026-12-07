import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:cross_file/cross_file.dart';
import 'api_client.dart';
import 'api_constants.dart';

/// Everything the teacher-role screens need that mirrors the web portal:
/// GPS + selfie punch-in, class picker, subjects, question-bank uploads,
/// assessment status, leave and profile/KYC.
///
/// All calls go through the shared [ApiClient] (same base URL + token).
class TeacherApi {
  TeacherApi._();
  static final ApiClient _c = ApiClient();

  static Map<String, dynamic> _map(dynamic d) =>
      d is Map ? d.cast<String, dynamic>() : <String, dynamic>{};

  static List<Map<String, dynamic>> _list(dynamic d) => d is List
      ? d.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
      : <Map<String, dynamic>>[];

  /// Turns a server-relative path ("/uploads/...") into a full URL.
  static String? fileUrl(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http')) return path;
    return '${ApiConstants.fileBaseUrl}${path.startsWith('/') ? '' : '/'}$path';
  }

  // =====================================================================
  //  ATTENDANCE (web flow: day punch -> period punch -> mark students)
  // =====================================================================

  /// Today's day-punch + every period (with timing, class label, punch and
  /// "attendanceMarked" flags). Same payload the web page polls.
  static Future<Map<String, dynamic>> getToday(String teacherId) async =>
      _map(await _c.get('${ApiConstants.teacherAttendance}/$teacherId/today'));

  /// Shift-start punch. Location is verified server-side against the campus;
  /// the selfie is required for mobile punches.
  static Future<Map<String, dynamic>> punchDay({
    required String teacherId,
    required Map<String, dynamic> location,
    required XFile photo,
  }) async =>
      _map(await _punch(
        '${ApiConstants.teacherAttendance}/$teacherId/punch-in/day',
        location,
        photo,
      ));

  /// Leaving-college punch. Needs the day punch-in first.
  static Future<Map<String, dynamic>> punchOutDay({
    required String teacherId,
    required Map<String, dynamic> location,
    required XFile photo,
  }) async =>
      _map(await _punch(
        '${ApiConstants.teacherAttendance}/$teacherId/punch-out/day',
        location,
        photo,
      ));

  /// Per-period punch. Unlocks the student list for that period.
  static Future<Map<String, dynamic>> punchPeriod({
    required String teacherId,
    required String periodId,
    required Map<String, dynamic> location,
    required XFile photo,
    // Free period (no class): pass periodId 'free' with the college period ids.
    String? shiftId,
    String? periodDefId,
  }) async =>
      _map(await _punch(
        '${ApiConstants.teacherAttendance}/$teacherId/period/$periodId/punch-in',
        location,
        photo,
        extra: {
          if (shiftId != null) 'shiftId': shiftId,
          if (periodDefId != null) 'periodDefId': periodDefId,
        },
      ));

  static Uint8List _shrinkSelfie(Uint8List raw) {
    try {
      final decoded = img.decodeImage(raw);
      if (decoded == null) return raw;
      final oriented = img.bakeOrientation(decoded);
      final small = oriented.width >= oriented.height
          ? (oriented.width > 720 ? img.copyResize(oriented, width: 720) : oriented)
          : (oriented.height > 720 ? img.copyResize(oriented, height: 720) : oriented);
      return Uint8List.fromList(img.encodeJpg(small, quality: 80));
    } catch (_) {
      return raw;
    }
  }

  static Future<dynamic> _punch(
      String endpoint, Map<String, dynamic> location, XFile photo,
      {Map<String, String> extra = const {}}) async {
    // Phone selfies are several MB; the server (nginx) rejects big uploads
    // with 413, so shrink to a ~720px JPEG first.
    final bytes = await compute(_shrinkSelfie, await photo.readAsBytes());
    return _c.postMultipart(
      endpoint,
      bytes: bytes,
      filename: 'selfie.jpg',
      fileField: 'photo',
      contentType: 'image/jpeg',
      fields: {
        'location': jsonEncode(location),
        'punchedFrom': 'Mobile',
        ...extra,
      },
    );
  }

  static Future<List<Map<String, dynamic>>> getPeriodStudents(
      String teacherId, String periodId) async {
    final d = await _c.get(
        '${ApiConstants.teacherAttendance}/$teacherId/period/$periodId/students');
    return _list(_map(d)['students']);
  }

  /// Powers the class picker: teacher's subjects, shift periods, and every
  /// department -> subjects + classes.
  static Future<Map<String, dynamic>> getClassOptions(String teacherId) async =>
      _map(await _c
          .get('${ApiConstants.teacherAttendance}/$teacherId/class-options'));

  /// "Add class" — a period that isn't on today's timetable.
  static Future<Map<String, dynamic>> addAdhocPeriod({
    required String teacherId,
    required String shiftId,
    required String periodDefId,
    required String departmentId,
    required String classId,
    required String subject,
    bool isSubstitute = false,
    String? note,
  }) async =>
      _map(await _c.post(
        '${ApiConstants.teacherAttendance}/$teacherId/period/adhoc',
        body: {
          'shiftId': shiftId,
          'periodDefId': periodDefId,
          'departmentId': departmentId,
          'classId': classId,
          'subject': subject,
          'isSubstitute': isSubstitute,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      ));

  /// "Change class / subject" on an existing period (until attendance is saved).
  static Future<Map<String, dynamic>> setPeriodClass({
    required String teacherId,
    required String periodId,
    required String departmentId,
    required String classId,
    required String subject,
    bool isSubstitute = false,
    String? note,
  }) async =>
      _map(await _c.patch(
        '${ApiConstants.teacherAttendance}/$teacherId/period/$periodId/class',
        body: {
          'departmentId': departmentId,
          'classId': classId,
          'subject': subject,
          'isSubstitute': isSubstitute,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      ));

  // =====================================================================
  //  SUBJECTS
  // =====================================================================

  static Future<List<Map<String, dynamic>>> getMySubjects() async =>
      _list(_map(await _c.get('${ApiConstants.teachers}/my-subjects'))['subjects']);

  // =====================================================================
  //  QUESTION BANK (upload only — no editor)
  // =====================================================================

  static const _qb = '/api/question-bank-submissions';

  static Future<List<Map<String, dynamic>>> getMyQbSubmissions() async =>
      _list(await _c.get('$_qb/mine'));

  static Future<void> createQbSubmission({
    required String courseId,
    required String subjectId,
    required String unitId,
    required String name,
    required String kind, // "Questions Only" | "With Answers"
    required String difficulty, // Easy | Medium | Hard | Mixed
    required String note,
    required List<int> bytes,
    required String filename,
    required String contentType,
  }) async {
    await _c.postMultipart(
      _qb,
      bytes: bytes,
      filename: filename,
      fileField: 'file',
      contentType: contentType,
      fields: {
        'courseId': courseId,
        'subjectId': subjectId,
        'unitId': unitId,
        'source': 'Upload',
        'name': name,
        'kind': kind,
        'difficulty': difficulty,
        'note': note,
      },
    );
  }

  /// Fix & resubmit after the master asked for a correction. [bytes] is
  /// optional — send only when the teacher picked a replacement file.
  static Future<void> resubmitQbSubmission({
    required String id,
    required String name,
    required String kind,
    required String difficulty,
    required String note,
    List<int>? bytes,
    String? filename,
    String? contentType,
  }) async {
    final fields = {
      'name': name,
      'kind': kind,
      'difficulty': difficulty,
      'note': note,
    };
    if (bytes != null) {
      await _c.postMultipart(
        '$_qb/$id',
        method: 'PATCH',
        bytes: bytes,
        filename: filename ?? 'question-bank.pdf',
        fileField: 'file',
        contentType: contentType ?? 'application/pdf',
        fields: fields,
      );
    } else {
      await _c.patch('$_qb/$id', body: fields);
    }
  }

  static Future<void> deleteQbSubmission(String id) async {
    await _c.delete('$_qb/$id');
  }

  // =====================================================================
  //  ASSESSMENTS (read-only status)
  // =====================================================================

  static Future<List<Map<String, dynamic>>> getMyAssessments() async =>
      _list(_map(await _c.get('${ApiConstants.teachers}/my-assessments'))['rows']);

  static Future<Map<String, dynamic>> getAssessmentClassAttempts(
          String assessmentId, String classId) async =>
      _map(await _c.get(
          '${ApiConstants.teachers}/my-assessments/$assessmentId/classes/$classId/attempts'));

  // =====================================================================
  //  ASSIGNMENT EVALUATION (written assignments: review queue)
  // =====================================================================

  /// GET /api/student-assignments/review-queue — every submitted assignment
  /// for this teacher's subjects (newest first), with the student populated
  /// and the AI `analysis` block. Same call the web page polls.
  static Future<List<Map<String, dynamic>>> getAssignmentsForReview() async =>
      _list(await _c.get('/api/student-assignments/review-queue'));

  /// PATCH /api/student-assignments/:id/review
  /// [action]: 'Approved' | 'Correction Requested' | 'Rejected'.
  static Future<void> reviewAssignment({
    required String assignmentId,
    required String action,
    required String remarks,
    required String userId,
  }) async {
    await _c.patch('/api/student-assignments/$assignmentId/review',
        body: {'action': action, 'remarks': remarks, 'userId': userId});
  }

  /// POST /api/student-assignments/:id/analysis/retry — re-run the AI check.
  static Future<void> retryAssignmentAnalysis(String assignmentId) async {
    await _c.post('/api/student-assignments/$assignmentId/analysis/retry');
  }

  // =====================================================================
  //  LEAVE
  // =====================================================================

  static Future<Map<String, dynamic>> getLeaveRecord(String teacherId) async =>
      _map(await _c.get('${ApiConstants.teacherLeave}/$teacherId'));

  static Future<List<Map<String, dynamic>>> getLeaveTypes(
          String collegeId) async =>
      _list(await _c.get(ApiConstants.leaveTypes,
          queryParams: {'collegeId': collegeId}));

  static Future<void> requestLeave({
    required String teacherId,
    required String leaveTypeId,
    required DateTime fromDate,
    required DateTime toDate,
    required String reason,
    bool isHalfDay = false,
  }) async {
    await _c.post('${ApiConstants.teacherLeave}/$teacherId/leave-requests',
        body: {
          'leaveTypeId': leaveTypeId,
          'fromDate': _ymd(fromDate),
          'toDate': _ymd(toDate),
          'isHalfDay': isHalfDay,
          'reason': reason.trim(),
        });
  }

  static Future<void> requestPermission({
    required String teacherId,
    required DateTime date,
    required String fromTime, // "HH:mm"
    required String toTime,
    required String reason,
  }) async {
    await _c.post('${ApiConstants.teacherLeave}/$teacherId/permission-requests',
        body: {
          'date': _ymd(date),
          'fromTime': fromTime,
          'toTime': toTime,
          'reason': reason.trim(),
        });
  }

  // =====================================================================
  //  PROFILE + KYC
  // =====================================================================

  /// The Teacher document for the logged-in user (profile, personal, documents).
  static Future<Map<String, dynamic>> getMe(String userId) async =>
      _map(await _c.get('${ApiConstants.teachers}/by-user/$userId'));

  static Future<void> updateSelf({
    required String teacherId,
    required String userId,
    required String name,
    required String email,
    required String phone,
  }) async {
    await _c.patch('${ApiConstants.teachers}/$teacherId/self', body: {
      'userId': userId,
      'name': name,
      'email': email,
      'phone': phone,
    });
  }

  static Future<void> updatePersonal({
    required String teacherId,
    required String userId,
    String? dob,
    String? gender,
    String? bloodGroup,
  }) async {
    await _c.patch('${ApiConstants.teachers}/$teacherId/personal', body: {
      'userId': userId,
      'personal': {
        'dob': dob,
        'gender': gender,
        'bloodGroup': bloodGroup,
      },
    });
  }

  static Future<void> uploadProfilePhoto({
    required String teacherId,
    required String userId,
    required List<int> bytes,
    required String filename,
    String? contentType,
  }) async {
    await _c.postMultipart(
      '${ApiConstants.fileBaseUrl}${ApiConstants.teachers}/$teacherId/profile-photo',
      bytes: bytes,
      filename: filename,
      fileField: 'photo',
      contentType: contentType ?? 'image/jpeg',
      fields: {'userId': userId},
    );
  }

  /// Uploads one KYC file, then registers it on the teacher's document list.
  /// [side] is "front"/"back" for Aadhar & PAN, null otherwise.
  static Future<void> uploadKycDocument({
    required String teacherId,
    required String userId,
    required String name,
    required String category,
    required List<int> bytes,
    required String filename,
    required String contentType,
    String? side,
  }) async {
    final up = _map(await _c.postMultipart(
      '${ApiConstants.fileBaseUrl}${ApiConstants.teachers}/$teacherId/documents/upload',
      bytes: bytes,
      filename: filename,
      fileField: 'file',
      contentType: contentType,
      fields: {'userId': userId},
    ));
    final filePath = up['filePath']?.toString();
    if (filePath == null || filePath.isEmpty) {
      throw ApiException(message: 'Upload failed — no file path returned.');
    }
    await _c.post('${ApiConstants.teachers}/$teacherId/documents', body: {
      'userId': userId,
      'name': name,
      'category': category,
      'type': contentType,
      'size': '${(bytes.length / 1024).round().clamp(1, 1 << 30)} KB',
      'filePath': filePath,
      if (side != null) 'side': side,
    });
  }

  // ---- helpers ----
  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // =====================================================================
  //  MY PAYROLL (self-service; only payrolls the master has confirmed)
  // =====================================================================

  static Future<Map<String, dynamic>> getMyPayrollOverview() async =>
      _map(await _c.get('${ApiConstants.teacherPayroll}/me/overview'));

  static Future<Map<String, dynamic>> getMyPayslip(int year, int month) async =>
      _map(await _c.get('${ApiConstants.teacherPayroll}/me/$year/$month'));

  // =====================================================================
  //  HR DOCUMENTS (read-only list; same filter as the web page)
  // =====================================================================

  static Future<List<Map<String, dynamic>>> getHrDocuments() async => _list(
        await _c.get('/api/hr/documents',
            queryParams: {'audience': 'teacher', 'isActive': 'true'}),
      );

  static String hrDocumentUrl(String documentId) =>
      '${ApiConstants.baseUrl}/api/hr/documents/$documentId/stream'
      '?token=${Uri.encodeComponent(_c.token ?? '')}';

  // =====================================================================
  //  POLICY ACCEPTANCE (e.g. Daily Reporting Guidelines; OTP signed)
  // =====================================================================

  static Future<Map<String, dynamic>> getPolicyStatus(String userId) async =>
      _map(await _c.get('/api/teacher-policies/status?userId=$userId'));

  static Future<Map<String, dynamic>> getPolicyMeta(String key) async =>
      _map(await _c.get('/api/teacher-policies/$key/document'));

  static String policyDocumentUrl(String key) =>
      '${ApiConstants.baseUrl}/api/teacher-policies/$key/document/stream'
      '?token=${Uri.encodeComponent(_c.token ?? '')}';

  static Future<void> sendPolicyOtp(String key, String userId) async {
    await _c.post('/api/teacher-policies/$key/send-otp', body: {'userId': userId});
  }

  static Future<void> verifyPolicyOtp(String key, String userId, String code) async {
    await _c.post('/api/teacher-policies/$key/verify-otp',
        body: {'userId': userId, 'code': code});
  }

  static Future<void> acceptPolicy(String key, String userId) async {
    await _c.post('/api/teacher-policies/$key/accept', body: {'userId': userId});
  }

  // =====================================================================
  //  NOTIFICATIONS (assessment alerts) + DASHBOARD LEAVE INBOX
  // =====================================================================

  /// Same feed as the web bell / Notifications page:
  /// malpractice, auto-submitted, completed, written-assignment alerts.
  static Future<List<Map<String, dynamic>>> getMyAlerts() async =>
      _list(await _c.get('${ApiConstants.studentProgress}/my-alerts'));

  /// Class teacher approves / rejects a student's leave from the dashboard.
  static Future<void> decideStudentLeave(String leaveId, {required bool approve}) async {
    await _c.patch('${ApiConstants.leaveRequests}/$leaveId/decide',
        body: {'decision': approve ? 'Approved' : 'Rejected'});
  }
}