import 'package:cross_file/cross_file.dart';
import '../models/college_model.dart';
import '../models/teacher_model.dart';
import '../models/student_model.dart';
import '../models/director_model.dart';
import '../models/master_dashboard_model.dart'; // <-- ADDED
import 'api_client.dart';
import 'api_constants.dart';

/// Thin, typed wrapper around the shared [ApiClient] for non-auth resources
class ApiService {
  static final ApiClient _client = ApiClient();

  static List<T> _parseList<T>(
    dynamic data,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (data is List) {
      return data.map((e) => fromJson(e as Map<String, dynamic>)).toList();
    } else if (data is Map && data['data'] is List) {
      return (data['data'] as List)
          .map((e) => fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  // ===== MASTER INSIGHTS (same endpoints the web master console uses) =====
  static Future<Map<String, dynamic>> _masterGet(String path, {Map<String, String>? query}) async {
    final data = await _client.get('${ApiConstants.masterDashboard}$path', queryParams: query);
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> getMasterStudentStats() => _masterGet('/student-stats');
  static Future<Map<String, dynamic>> getMasterStaffStats() => _masterGet('/staff-stats');

  /// One call for the Payroll Overview page. [month] is `YYYY-MM`; null = latest month that has payroll.
  static Future<Map<String, dynamic>> getMasterPayrollOverview({String? month}) =>
      _masterGet('/payroll-overview', query: (month == null || month.isEmpty) ? null : {'month': month});
  static Future<Map<String, dynamic>> getMasterAssessmentReports() => _masterGet('/assessment-reports');
  static Future<Map<String, dynamic>> getMasterAssessmentReportDetail(String id) =>
      _masterGet('/assessment-reports/$id');

  /// kind: teacher | student | director
  /// window: today | weekly | monthly | quarterly | annual | hourly | custom
  ///   - For `hourly`, pass [date] and optionally [period] (a period label or `__all__`).
  ///   - For `custom`, pass [from] and [to] (both `yyyy-MM-dd`).
  ///   - For any other window, [date] pins the anchor day (empty = current).
  static Future<Map<String, dynamic>> getMasterAttendanceReport({
    required String kind,
    required String window,
    String? date,
    String? from,
    String? to,
    String? period,
    String? collegeId,
    String? branchId,
    String? departmentId,
    String? q,
    String? ids, // comma-separated person ids (selection export; ignores filters)
    bool all = false, // true = every matching row (used by exports)
    String sort = 'name',
    int page = 1,
    int limit = 20,
  }) {
    final query = <String, String>{
      'kind': kind,
      'window': window,
      'sort': sort,
      'page': '$page',
      'limit': '$limit',
      if (date != null && date.isNotEmpty) 'date': date,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
      if (period != null && period.isNotEmpty) 'period': period,
      if (collegeId != null && collegeId.isNotEmpty) 'collegeId': collegeId,
      if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
      if (departmentId != null && departmentId.isNotEmpty) 'departmentId': departmentId,
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (ids != null && ids.isNotEmpty) 'ids': ids,
      if (all) 'all': '1',
    };
    return _masterGet('/attendance-report', query: query);
  }

  /// Per-person attendance for the master reports drill-down.
  /// Returns `{ today, tracked, profile: {...}, days: [ {...}, ... ] }`.
  /// Mirrors the web `useGetMasterPersonAttendanceQuery` call.
  static Future<Map<String, dynamic>> getMasterPersonAttendance({
    required String kind, // teacher | student | director
    required String id,   // person _id
    required int year,    // calendar year (page merges 2 across a range)
  }) =>
      _masterGet(
        '/attendance-report/person/$kind/${Uri.encodeComponent(id)}',
        query: {'year': '$year'},
      );

  // ===== MASTER APPROVALS (teacher material + question-bank submissions) =====
  static String _subBase(bool questionBank) =>
      questionBank ? '/api/question-bank-submissions' : '/api/material-submissions';

  static Future<List<Map<String, dynamic>>> getSubmissions({
    required bool questionBank,
    String? status,
  }) async {
    final data = await _client.get(
      _subBase(questionBank),
      queryParams: {if (status != null && status.isNotEmpty) 'status': status},
    );
    return (data is List ? data : const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  static Future<Map<String, dynamic>> getSubmissionCounts({required bool questionBank}) async {
    final data = await _client.get('${_subBase(questionBank)}/counts');
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// action: approve | reject | request-correction  (reject / request-correction need a note)
  static Future<void> reviewSubmission({
    required bool questionBank,
    required String id,
    required String action,
    String note = '',
  }) async {
    await _client.post('${_subBase(questionBank)}/$id/$action', body: {'note': note});
  }

  static String submissionPreviewUrl({required bool questionBank, required String id}) =>
      '${ApiConstants.baseUrl}${_subBase(questionBank)}/$id/file${_tokenQs()}';

  // ===== MASTER DASHBOARD API =====
  static Future<MasterDashboardModel?> getMasterDashboard() async {
    try {
      final data = await _client.get(ApiConstants.masterDashboard);
      if (data is Map<String, dynamic>) {
        return MasterDashboardModel.fromJson(data);
      }
      return null;
    } catch (e) {
      print('Error fetching master dashboard: $e');
      return null;
    }
  }

  // ===== COLLEGE API =====
  static Future<List<College>> getColleges() async {
    try {
      final data = await _client.get(ApiConstants.colleges);
      return _parseList(data, College.fromJson);
    } catch (e) {
      print('Error fetching colleges: $e');
      return [];
    }
  }

  static Future<College> getCollegeById(String collegeId) async {
    final data = await _client.get('${ApiConstants.colleges}/$collegeId');
    return College.fromJson(data);
  }

  static Future<College> createCollege(Map<String, dynamic> collegeData) async {
    final data = await _client.post(ApiConstants.colleges, body: collegeData);
    return College.fromJson(data);
  }

  static Future<void> deleteCollege(String collegeId) async {
    await _client.delete('${ApiConstants.colleges}/$collegeId');
  }

  static Future<College> updateCollegeStatus(String collegeId, String status) async {
    final data = await _client.patch(
      '${ApiConstants.colleges}/$collegeId/status',
      body: {'status': status},
    );
    return College.fromJson(data);
  }

  static Future<College> addBranch({
    required String collegeId,
    required String label,
    String? address,
    required String city,
    required String state,
    required String pincode,
    required String userId,
  }) async {
    final data = await _client.post(
      '${ApiConstants.colleges}/$collegeId/branches',
      body: {
        'label': label,
        'address': address ?? label,
        'city': city,
        'state': state,
        'pincode': pincode,
        'userId': userId,
      },
    );
    return College.fromJson(data);
  }

  // ===== TEACHER API =====
  static Future<List<Teacher>> getTeachers({String? collegeId}) async {
    try {
      final data = await _client.get(
        ApiConstants.teachers,
        queryParams: collegeId != null ? {'collegeId': collegeId} : null,
      );
      return _parseList(data, Teacher.fromJson);
    } catch (e) {
      print('Error fetching teachers: $e');
      return [];
    }
  }

  static Future<Teacher> getTeacherById(String teacherId) async {
    final data = await _client.get('${ApiConstants.teachers}/$teacherId');
    return Teacher.fromJson(data);
  }

  static Future<Map<String, dynamic>?> getTeacherRaw(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId');
      return data is Map<String, dynamic> ? data : null;
    } catch (e) {
      print('Error fetching raw teacher record: $e');
      return null;
    }
  }

  static Future<String?> getTeacherByUserId(String userId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/by-user/$userId');
      if (data is Map<String, dynamic>) return data['_id'] as String?;
      return null;
    } catch (e) {
      print('Error resolving teacherId from userId: $e');
      return null;
    }
  }

  static Future<Teacher> createTeacher(Map<String, dynamic> teacherData) async {
    final data = await _client.post(ApiConstants.teachers, body: teacherData);
    return Teacher.fromJson(data);
  }

  static Future<Teacher> updateTeacherStatus(String teacherId, String status) async {
    final data = await _client.patch(
      '${ApiConstants.teachers}/$teacherId/status',
      body: {'status': status},
    );
    return Teacher.fromJson(data);
  }

  static Future<Map<String, dynamic>> getTeacherDashboardSummary() async {
    try {
      final data = await _client.get('${ApiConstants.teacherDashboard}/summary');
      return data is Map<String, dynamic> ? data : {};
    } catch (e) {
      print('Error fetching teacher dashboard summary: $e');
      return {};
    }
  }

  // ===== TEACHER – SUBJECTS, MATERIALS, ASSESSMENTS, ETC. =====
  static Future<List<Map<String, dynamic>>> getTeacherSubjects(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/subjects');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher subjects: $e');
      return [];
    }
  }

  static Future<bool> addTeacherSubject({
    required String teacherId,
    required String subject,
    String? classId,
    String? className,
    String? room,
  }) async {
    try {
      await _client.post(
        '${ApiConstants.teachers}/$teacherId/subjects',
        body: {
          'subject': subject,
          if (classId != null) 'classId': classId,
          if (className != null) 'className': className,
          if (room != null) 'room': room,
        },
      );
      return true;
    } catch (e) {
      print('Error adding teacher subject: $e');
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> getTeacherMaterials(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/materials');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher materials: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getTeacherQuestions(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/questions');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher questions: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getTeacherAssessments(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/assessments');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher assessments: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getTeacherAssignments(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/assignments');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher assignments: $e');
      return [];
    }
  }

  // ---- Remarks & Feedback (teacher -> student) ----
  static List<Map<String, dynamic>> _mapList(dynamic v) =>
      (v is List) ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : <Map<String, dynamic>>[];

  /// Remarks this teacher has written, newest first.
  static Future<List<Map<String, dynamic>>> getTeacherRemarks(String teacherId) async {
    final data = await _client.get('${ApiConstants.studentRemarks}/teacher/$teacherId');
    return _mapList(data);
  }

  /// Active students this teacher may write remarks about (class + subject classes).
  static Future<List<Map<String, dynamic>>> getRemarkStudents(String teacherId) async {
    final data = await _client.get('${ApiConstants.studentRemarks}/my-students/$teacherId');
    return _mapList(data is Map ? data['students'] : null);
  }

  static Future<void> createStudentRemark({
    required String teacherId,
    required String studentId,
    required String sentiment,
    required String category,
    String? subject,
    required String message,
  }) async {
    await _client.post(ApiConstants.studentRemarks, body: {
      'teacherId': teacherId,
      'studentId': studentId,
      'sentiment': sentiment,
      'category': category,
      if (subject != null && subject.isNotEmpty) 'subject': subject,
      'message': message,
    });
  }

  static Future<void> deleteStudentRemark(String remarkId) async {
    await _client.delete('${ApiConstants.studentRemarks}/$remarkId');
  }

  static Future<List<Map<String, dynamic>>> getTeacherLeaveRequests(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/leave-requests');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher leave requests: $e');
      return [];
    }
  }

  static Future<Map<String, dynamic>?> getTeacherLeaveRecord(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teacherLeave}/$teacherId');
      return data is Map<String, dynamic> ? data : null;
    } catch (e) {
      print('Error fetching teacher leave record: $e');
      return null;
    }
  }

  static Future<bool> decideTeacherLeaveRequest({
    required String teacherId,
    required String requestId,
    required bool approve,
  }) async {
    try {
      await _client.patch(
        '${ApiConstants.teacherLeave}/$teacherId/leave-requests/$requestId/decide',
        body: {'status': approve ? 'approved' : 'rejected'},
      );
      return true;
    } catch (e) {
      print('Error deciding leave request: $e');
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> getLeaveTypes(String collegeId) async {
    try {
      final data = await _client.get(ApiConstants.leaveTypes, queryParams: {'collegeId': collegeId});
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching leave types: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getTeacherNotifications(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teachers}/$teacherId/notifications');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher notifications: $e');
      return [];
    }
  }

  // ===== STUDENT API =====
  static Future<List<Student>> getStudents({
    String? collegeId,
    String? branchId,
    String? departmentId,
    String? batchId,
    String? sectionId,
    String? classId,
  }) async {
    try {
      final query = <String, String>{
        if (collegeId != null) 'collegeId': collegeId,
        if (branchId != null) 'branchId': branchId,
        if (departmentId != null) 'departmentId': departmentId,
        if (batchId != null) 'batchId': batchId,
        if (sectionId != null) 'sectionId': sectionId,
        if (classId != null) 'classId': classId,
      };
      final data = await _client.get(
        ApiConstants.students,
        queryParams: query.isEmpty ? null : query,
      );
      return _parseList(data, Student.fromJson);
    } catch (e) {
      print('Error fetching students: $e');
      return [];
    }
  }

  static Future<Student> getStudentById(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId');
    return Student.fromJson(data);
  }

  static Future<String?> getStudentByUserId(String userId) async {
    try {
      final data = await _client.get('${ApiConstants.students}/by-user/$userId');
      if (data is Map<String, dynamic>) return data['_id'] as String?;
      return null;
    } catch (e) {
      print('Error resolving studentId from userId: $e');
      return null;
    }
  }

  static Future<Student> updateStudentStatus(String studentId, String status) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/status',
      body: {'status': status},
    );
    return Student.fromJson(data);
  }

  // ===== STUDENT KYC DOCUMENTS =====
  static Future<Map<String, dynamic>> uploadStudentFile({
    required String studentId,
    required XFile file,
    required String userId,
  }) async {
    final bytes = await file.readAsBytes();
    final lower = file.name.toLowerCase();
    final inferredType = lower.endsWith('.pdf')
        ? 'application/pdf'
        : lower.endsWith('.png')
            ? 'image/png'
            : 'image/jpeg';
    final data = await _client.postMultipart(
      // Backend route is /upload-file (the old '/upload' path does not exist).
      '${ApiConstants.fileBaseUrl}${ApiConstants.students}/$studentId/upload-file',
      bytes: bytes,
      filename: file.name.isNotEmpty ? file.name : 'upload',
      fileField: 'file',
      contentType: file.mimeType ?? inferredType,
      fields: {
        'userId': userId,
      },
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> updateStudentDocuments({
    required String studentId,
    required List<dynamic> documents,
    required String userId,
  }) async {
    final data = await _client.put(
      '${ApiConstants.students}/$studentId/documents',
      body: {
        'documents': documents,
        'userId': userId,
      },
    );
    return data is Map<String, dynamic> ? data : {};
  }

  // ===== STUDENT – TIMETABLE, UNIT PROGRESS, ASSIGNMENTS =====
  static Future<List<Map<String, dynamic>>> getStudentTimetable(String studentId) async {
    try {
      final data = await _client.get('${ApiConstants.students}/$studentId/timetable/today');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) {
        return (data['data'] as List).cast<Map<String, dynamic>>();
      }
      return [];
    } catch (e) {
      print('Error fetching student timetable: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getStudentUnitProgress(String studentId) async {
    try {
      final data = await _client.get('${ApiConstants.students}/$studentId/unit-progress');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) {
        return (data['data'] as List).cast<Map<String, dynamic>>();
      }
      return [];
    } catch (e) {
      print('Error fetching student unit progress: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getStudentAssignmentsDue(String studentId) async {
    try {
      final data = await _client.get('${ApiConstants.students}/$studentId/assignments/due');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) {
        return (data['data'] as List).cast<Map<String, dynamic>>();
      }
      return [];
    } catch (e) {
      print('Error fetching assignments due: $e');
      return [];
    }
  }

  // ===== STUDENT: certificates + resume =====
  static Future<List<Map<String, dynamic>>> getStudentCertificates(String studentId) async {
    final data = await _client.get('${ApiConstants.studentProgress}/$studentId/certificates');
    return data is List ? data.cast<Map<String, dynamic>>() : [];
  }

  static String certificateUrl(String studentId, Map<String, dynamic> c) =>
      '${ApiConstants.fileBaseUrl}${ApiConstants.studentProgress}/$studentId/subjects/${c['subjectId']}'
      '/units/${c['unitId']}/attempts/${c['attemptId']}/certificate'
      '?token=${Uri.encodeComponent(_client.token ?? '')}';

  static Future<Map<String, dynamic>> getStudentResume(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId/resume');
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> updateStudentResume(
      String studentId, String userId, Map<String, dynamic> fields) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/resume',
      body: {...fields, 'userId': userId},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> updateStudentResumeTemplate(
      String studentId, String userId, String template) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/resume/template',
      body: {'selectedTemplate': template, 'userId': userId},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> getStudentProfileByUserId(String userId) async {
    final data = await _client.get('${ApiConstants.students}/by-user/$userId');
    return data is Map<String, dynamic> ? data : {};
  }

  // DASHBOARD EXTRAS METHOD
  static Future<Map<String, dynamic>> getStudentDashboardExtras(String studentId) async {
    try {
      final data = await _client.get('/api/student-dashboard/extras/$studentId');
      return data is Map<String, dynamic> ? data : {};
    } catch (e) {
      print('Error fetching student dashboard extras: $e');
      return {};
    }
  }

  static Future<Map<String, dynamic>> getStudentTimetableFull(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId/timetable');
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> getStudentMarksProgress(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId/marks-progress');
    return data is Map<String, dynamic> ? data : {};
  }

  /// Single subject assignment (same route the web "View pages" uses).
  static Future<Map<String, dynamic>> getStudentAssignment(String studentId, String subjectId) async {
    final data = await _client.get('${ApiConstants.studentAssignments}/$studentId/subjects/$subjectId');
    return data is Map<String, dynamic> ? data : {};
  }

  /// Page image URL with the auth token appended (harmless if the server ignores it).
  static String assignmentPageUrl(String path) {
    final u = uploadUrl(path);
    return '$u${u.contains('?') ? '&' : '?'}token=${Uri.encodeComponent(_client.token ?? '')}';
  }

  static Future<Map<String, dynamic>> getStudentAssignmentsOverview(String studentId) async {
    final data = await _client.get('${ApiConstants.studentAssignments}/$studentId/overview');
    return data is Map<String, dynamic> ? data : {};
  }

  // ===== STUDENT – VIDEOS, ASSESSMENT OVERVIEW; TEACHER – STUDENT PERFORMANCE =====
  static Future<List<Map<String, dynamic>>> getStudentVideos(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId/videos');
    final list = data is Map ? data['videos'] : data;
    return list is List ? list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : [];
  }

  static Future<Map<String, dynamic>> getStudentWatchProgress(String studentId, List<String> materialIds) async {
    if (materialIds.isEmpty) return {};
    final data = await _client.get(
        '${ApiConstants.students}/$studentId/watch-progress?materialIds=${materialIds.join(',')}');
    return data is Map ? data.cast<String, dynamic>() : {};
  }

  static Future<Map<String, dynamic>> getStudentAssessmentOverview(String studentId) async {
    final data = await _client.get('/api/student-progress/$studentId/assessment-overview');
    return data is Map ? data.cast<String, dynamic>() : {'subjects': []};
  }

  static Future<Map<String, dynamic>> getTeacherStudentPerformance() async {
    final data = await _client.get('/api/teacher-dashboard/student-performance');
    return data is Map ? data.cast<String, dynamic>() : {'students': []};
  }

  // ===== DIRECTOR API =====
  static Future<List<Director>> getDirectors() async {
    try {
      final data = await _client.get(ApiConstants.directors);
      return _parseList(data, Director.fromJson);
    } catch (e) {
      print('Error fetching directors: $e');
      return [];
    }
  }

  static Future<Director> getDirectorById(String directorId) async {
    final data = await _client.get('${ApiConstants.directors}/$directorId');
    return Director.fromJson(data);
  }

  static Future<Map<String, dynamic>?> getDirectorByUserId(String userId) async {
    try {
      final data = await _client.get('${ApiConstants.directors}/by-user/$userId');
      return data is Map<String, dynamic> ? data : null;
    } catch (e) {
      print('Error resolving director record from userId: $e');
      return null;
    }
  }

  static Future<Director> createDirector(Map<String, dynamic> directorData) async {
    final data = await _client.post(ApiConstants.directors, body: directorData);
    return Director.fromJson(data);
  }

  // ===== COURSE API =====
  static Future<List<dynamic>> getCourses() async {
    final data = await _client.get(ApiConstants.courses);
    if (data is List) return data;
    if (data is Map && data['data'] is List) return data['data'] as List;
    return [];
  }

  // ===== SEMESTER API =====
  static Future<List<dynamic>> getSemesters() async {
    final data = await _client.get(ApiConstants.semesters);
    if (data is List) return data;
    if (data is Map && data['data'] is List) return data['data'] as List;
    return [];
  }

  // ===== TEACHER ATTENDANCE API =====
  static Future<Map<String, dynamic>> getTeacherAttendance(String teacherId) async {
    final data = await _client.get('${ApiConstants.teacherAttendance}/$teacherId');
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> getTeacherDayAttendance(String teacherId, String date) async {
    final data = await _client.get(
      '${ApiConstants.teacherAttendance}/$teacherId/day',
      queryParams: {'date': date},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> updateTeacherPeriodStatus({
    required String teacherId,
    required String periodId,
    required String date,
    required String status,
    required String userId,
    String? note,
    String? punchTime,
  }) async {
    final body = {
      'date': date,
      'status': status,
      'userId': userId,
      if (note != null) 'note': note,
      if (punchTime != null) 'punchTime': punchTime,
    };
    final data = await _client.patch(
      '${ApiConstants.teacherAttendance}/$teacherId/period/$periodId',
      body: body,
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> selfMarkTeacherAttendance({
    required String teacherId,
    required String periodId,
    required String date,
    required String userId,
    required XFile photo,
    String punchType = 'in',
  }) async {
    final bytes = await photo.readAsBytes();
    final data = await _client.postMultipart(
      '${ApiConstants.teacherAttendance}/$teacherId/period/$periodId/self-punch',
      bytes: bytes,
      filename: photo.name.isNotEmpty ? photo.name : 'selfie.jpg',
      fileField: 'photo',
      contentType: photo.mimeType,
      fields: {
        'date': date,
        'userId': userId,
        'punchType': punchType,
      },
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> markTeacherDayStatus({
    required String teacherId,
    required String date,
    required String status,
    required String userId,
    String? note,
  }) async {
    final body = {
      'date': date,
      'status': status,
      'userId': userId,
      if (note != null) 'note': note,
    };
    final data = await _client.patch(
      '${ApiConstants.teacherAttendance}/$teacherId/day',
      body: body,
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> addSpecialPeriod({
    required String teacherId,
    required String date,
    required String period,
    required String userId,
    String? subject,
    String? room,
    String? note,
    bool isSubstitute = false,
  }) async {
    final body = {
      'date': date,
      'period': period,
      'userId': userId,
      if (subject != null) 'subject': subject,
      if (room != null) 'room': room,
      if (note != null) 'note': note,
      'isSubstitute': isSubstitute,
    };
    final data = await _client.post(
      '${ApiConstants.teacherAttendance}/$teacherId/period',
      body: body,
    );
    return data is Map<String, dynamic> ? data : {};
  }

  // ===== STUDENT ATTENDANCE API =====
  static Future<Map<String, dynamic>> getStudentAttendanceSummary(
    String studentId, {
    int? year,
  }) async {
    final data = await _client.get(
      '${ApiConstants.studentAttendance}/$studentId/summary',
      queryParams: year != null ? {'year': '$year'} : null,
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> bulkMarkStudentAttendance({
    required String classId,
    required String date,
    required int yearNumber,
    required String period,
    required String userId,
    required String markedById,
    required List<Map<String, dynamic>> entries,
    String? semesterLabel,
    String? subjectId,
    String? subjectName,
    String? collegeId,
    String? branchId,
    String? departmentId,
    String? batchId,
    String? sectionId,
    String? shiftId,
    String? room,
  }) async {
    final body = {
      'classId': classId,
      'date': date,
      'yearNumber': yearNumber,
      'period': period,
      'userId': userId,
      'markedById': markedById,
      'entries': entries,
      if (semesterLabel != null) 'semesterLabel': semesterLabel,
      if (subjectId != null) 'subjectId': subjectId,
      if (subjectName != null) 'subjectName': subjectName,
      if (collegeId != null) 'collegeId': collegeId,
      if (branchId != null) 'branchId': branchId,
      if (departmentId != null) 'departmentId': departmentId,
      if (batchId != null) 'batchId': batchId,
      if (sectionId != null) 'sectionId': sectionId,
      if (shiftId != null) 'shiftId': shiftId,
      if (room != null) 'room': room,
    };
    final data = await _client.post(
      '${ApiConstants.studentAttendance}/bulk-mark',
      body: body,
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<List<dynamic>> getStudentMonthAttendance(
    String studentId, {
    required int year,
    required int month,
  }) async {
    final data = await _client.get(
      '${ApiConstants.studentAttendance}/$studentId/month',
      queryParams: {'year': '$year', 'month': '$month'},
    );
    if (data is Map && data['days'] is List) return data['days'] as List;
    return [];
  }

  /// One day's attendance with its period-wise entries (null = nothing recorded).
  static Future<Map<String, dynamic>?> getStudentDayAttendance(
    String studentId,
    String date, // yyyy-MM-dd
  ) async {
    final data = await _client.get(
      '${ApiConstants.studentAttendance}/$studentId/day',
      queryParams: {'date': date},
    );
    return data is Map<String, dynamic> ? data : null;
  }

  /// All leave requests of a student (status: Pending/Approved/Rejected/Cancelled).
  static Future<List<Map<String, dynamic>>> getStudentLeaves(String studentId) async {
    final data = await _client.get('/api/student-leaves/student/$studentId');
    if (data is! List) return [];
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  // ===== STUDENT SUBJECTS API =====
  static Future<Map<String, dynamic>> getStudentCurrentSubjects(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId/current-subjects');
    return data is Map<String, dynamic>
        ? data
        : {'courseName': null, 'semesterLabel': null, 'subjects': []};
  }

  static Future<Map<String, dynamic>> getStudentSubjectProgress(String studentId, String subjectId) async {
    final data = await _client.get('/api/student-progress/$studentId/subjects/$subjectId');
    return data is Map ? data.cast<String, dynamic>() : {};
  }

  static Future<Map<String, dynamic>> getStudentSubjectDetail(
    String studentId,
    String subjectId,
  ) async {
    final data = await _client.get(
      '${ApiConstants.students}/$studentId/subjects/$subjectId',
    );
    return data is Map<String, dynamic> ? data : {'units': []};
  }

  static Future<Map<String, dynamic>> getStudentUnitMaterials(
    String studentId,
    String subjectId,
    String unitId,
  ) async {
    final data = await _client.get(
      '${ApiConstants.students}/$studentId/subjects/$subjectId/units/$unitId',
    );
    return data is Map<String, dynamic>
        ? data
        : {'materials': [], 'questionBank': []};
  }

  // ===== MATERIAL VIEWING / WATCH PROGRESS / MANUALS =====
  // Stream endpoints authenticate with `?token=` (same as the web viewer).
  static String _tokenQs() => '?token=${Uri.encodeComponent(_client.token ?? '')}';

  static String materialStreamUrl({
    required String courseId,
    required String unitId,
    required String materialId,
    bool questionBank = false,
  }) =>
      '${ApiConstants.fileBaseUrl}${ApiConstants.courses}/$courseId/units/$unitId/'
      '${questionBank ? 'question-bank' : 'materials'}/$materialId/stream${_tokenQs()}';

  static String manualStreamUrl(String manualId) =>
      '${ApiConstants.fileBaseUrl}/api/manuals/$manualId/stream${_tokenQs()}';

  static Future<void> saveWatchProgress({
    required String courseId,
    required String unitId,
    required String materialId,
    required String studentId,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    await _client.post(
      '${ApiConstants.courses}/$courseId/units/$unitId/materials/$materialId/watch-progress',
      body: {
        'studentId': studentId,
        'positionSeconds': positionSeconds,
        'durationSeconds': durationSeconds,
      },
    );
  }

  static Future<List<Map<String, dynamic>>> getManuals() async {
    final data = await _client.get('/api/manuals');
    final list = data is List ? data : (data is Map ? (data['data'] as List? ?? []) : []);
    return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  // ===== MASTER: ROLE ACCESS + DOCUMENT BANK =====
  // GET /api/users/access?search=&role=   (master only)
  static Future<List<Map<String, dynamic>>> getUserAccess({String search = '', String role = ''}) async {
    final data = await _client.get('/api/users/access', queryParams: {'search': search, 'role': role});
    final list = data is List ? data : [];
    return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  // GET /api/master-dashboard/document-bank/:kind   kind = student|teacher|director|master
  static Future<Map<String, dynamic>> getDocumentBank(String kind) async {
    final data = await _client.get('/api/master-dashboard/document-bank/$kind');
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  // GET /api/master-dashboard/document-bank/:kind/:id
  static Future<Map<String, dynamic>> getDocumentBankPerson(String kind, String id) async {
    final data = await _client.get('/api/master-dashboard/document-bank/$kind/$id');
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  // ===== CAMPUS POSTS (newsletter / interviews / placement drives) =====
  // GET /api/campus-posts  -> list shaped for the logged-in user's college(s)
  static Future<List<Map<String, dynamic>>> getCampusPosts({String? type}) async {
    final data = await _client.get(
      '/api/campus-posts',
      queryParams: (type == null || type.isEmpty) ? null : {'type': type},
    );
    final list = data is List ? data : (data is Map ? (data['data'] as List? ?? []) : []);
    return list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  // POST /api/campus-posts/:id/vote  { choice: 'Interested' | 'Not Interested' } (students)
  static Future<Map<String, dynamic>> voteCampusPost(String id, String choice) async {
    final data = await _client.post('/api/campus-posts/$id/vote', body: {'choice': choice});
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  // ----- manage (master / director) -----
  // POST /api/campus-posts  or  PATCH /api/campus-posts/:id.  Multipart only when a file is attached.
  static Future<void> saveCampusPost({
    String? id,
    required Map<String, String> fields,
    List<int>? bytes,
    String? filename,
    String? contentType,
  }) async {
    final path = id == null ? '/api/campus-posts' : '/api/campus-posts/$id';
    if (bytes != null) {
      await _client.postMultipart(
        '${ApiConstants.fileBaseUrl}$path',
        bytes: bytes,
        filename: filename ?? 'attachment.pdf',
        fileField: 'attachment',
        contentType: contentType,
        fields: fields,
        method: id == null ? 'POST' : 'PATCH',
      );
    } else if (id == null) {
      await _client.post(path, body: fields);
    } else {
      await _client.patch(path, body: fields);
    }
  }

  static Future<void> deleteCampusPost(String id) async {
    await _client.delete('/api/campus-posts/$id');
  }

  // GET /api/campus-posts/:id/responses  (who answered Interested / Not Interested)
  static Future<List<Map<String, dynamic>>> getCampusPostResponses(String id) async {
    final data = await _client.get('/api/campus-posts/$id/responses');
    return (data is List ? data : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  // ===== STUDENT ASSIGNMENT UPLOAD (page images) =====
  static Future<Map<String, dynamic>> uploadStudentAssignment({
    required String studentId,
    required String subjectId,
    required List<XFile> pages,
  }) async {
    final files = <MapEntry<String, List<int>>>[];
    for (var i = 0; i < pages.length; i++) {
      files.add(MapEntry('page-${i + 1}.jpg', await pages[i].readAsBytes()));
    }
    final data = await _client.postMultipartFiles(
      '${ApiConstants.fileBaseUrl}${ApiConstants.studentAssignments}/$studentId/subjects/$subjectId/upload',
      files: files,
      fileField: 'pages',
      fields: {'pageStats': '[]'},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  // ===== TEACHER CODE OF ETHICS =====
  static Future<Map<String, dynamic>> getEthicsStatus(String userId) async {
    final data = await _client.get('/api/teacher-ethics/status?userId=$userId');
    return data is Map<String, dynamic> ? data : {};
  }

  static String ethicsDocumentUrl(String userId) =>
      '${ApiConstants.fileBaseUrl}/api/teacher-ethics/document/stream'
      '?userId=$userId&token=${Uri.encodeComponent(_client.token ?? '')}';

  static Future<void> sendEthicsOtp(String userId) async {
    await _client.post('/api/teacher-ethics/send-otp', body: {'userId': userId});
  }

  static Future<void> verifyEthicsOtp(String userId, String code) async {
    await _client.post('/api/teacher-ethics/verify-otp',
        body: {'userId': userId, 'code': code});
  }

  static Future<void> acceptEthics(String userId) async {
    await _client.post('/api/teacher-ethics/accept', body: {'userId': userId});
  }

  // ===== STUDENT PROFILE EDIT + FEES =====
  /// Raw student JSON (includes fees, studentProfile photo path, documents,
  /// dateOfBirth, gender, bloodGroup — fields the Student model drops).
  static Future<Map<String, dynamic>> getStudentRaw(String studentId) async {
    final data = await _client.get('${ApiConstants.students}/$studentId');
    return data is Map<String, dynamic> ? data : {};
  }

  // ===== STUDENT INTERNSHIPS =====
  // NOTE: endpoint paths assume /api/students/:id/internships[/:internshipId];
  // adjust if your backend route differs.
  static Future<Map<String, dynamic>> addStudentInternship(
      String studentId, String userId, Map<String, dynamic> fields) async {
    final data = await _client.post(
      '${ApiConstants.students}/$studentId/internships',
      body: {...fields, 'userId': userId},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> editStudentInternship(String studentId,
      String internshipId, String userId, Map<String, dynamic> fields) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/internships/$internshipId',
      body: {...fields, 'userId': userId},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<void> deleteStudentInternship(
      String studentId, String internshipId, String userId) async {
    await _client.delete(
        '${ApiConstants.students}/$studentId/internships/$internshipId?userId=${Uri.encodeComponent(userId)}');
  }

  static Future<Map<String, dynamic>> updateStudentDetails({
    required String studentId,
    required String userId,
    required Map<String, dynamic> fields,
  }) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/details',
      body: {...fields, 'userId': userId},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> uploadStudentProfilePhoto({
    required String studentId,
    required String userId,
    required XFile file,
  }) async {
    final bytes = await file.readAsBytes();
    final lower = file.name.toLowerCase();
    final data = await _client.postMultipart(
      '${ApiConstants.fileBaseUrl}${ApiConstants.students}/$studentId/profile-photo',
      bytes: bytes,
      filename: file.name.isNotEmpty ? file.name : 'photo.jpg',
      fileField: 'photo',
      contentType: file.mimeType ?? (lower.endsWith('.png') ? 'image/png' : 'image/jpeg'),
      fields: {'userId': userId},
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> submitStudentFeePayment({
    required String studentId,
    required int semesterNumber,
    required String itemId,
    required double amount,
    required String date,
    required String mode,
    required String receiptFileUrl,
    required String receiptFileName,
    required String userId,
  }) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/fees/$semesterNumber/items/$itemId/submit-payment',
      body: {
        'amount': amount,
        'date': date,
        'mode': mode,
        'receiptFileUrl': receiptFileUrl,
        'receiptFileName': receiptFileName,
        'userId': userId,
      },
    );
    return data is Map<String, dynamic> ? data : {};
  }

  static Future<Map<String, dynamic>> resubmitStudentFeeReceipt({
    required String studentId,
    required String receiptId,
    required double amount,
    required String date,
    required String mode,
    String? receiptFileUrl,
    String? receiptFileName,
    required String userId,
  }) async {
    final data = await _client.patch(
      '${ApiConstants.students}/$studentId/fees/receipts/$receiptId/resubmit',
      body: {
        'amount': amount,
        'date': date,
        'mode': mode,
        if (receiptFileUrl != null) 'receiptFileUrl': receiptFileUrl,
        if (receiptFileName != null) 'receiptFileName': receiptFileName,
        'userId': userId,
      },
    );
    return data is Map<String, dynamic> ? data : {};
  }

  /// Full URL for a server-relative upload path (receipts, photos).
  static String uploadUrl(String path) =>
      path.startsWith('http')
          ? path
          : '${ApiConstants.fileBaseUrl}${path.startsWith('/') ? '' : '/'}$path';

  static Future<void> logMaterialIdleTimeout({
    required String courseId,
    required String unitId,
    required String materialId,
  }) async {
    await _client.post(
      '${ApiConstants.courses}/$courseId/units/$unitId/materials/$materialId/idle-timeout',
      body: {},
    );
  }

  // ===== STUDENT PROGRESS API =====
  static Future<List<dynamic>> getStudentProgress(String studentId) async {
    final data = await _client.get('${ApiConstants.studentProgress}/$studentId');
    return data is List ? data : [];
  }

  // ===== ASSESSMENTS (platform-wide) =====
  static Future<List<Map<String, dynamic>>> getAssessments() async {
    try {
      final data = await _client.get(ApiConstants.assessments);
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching assessments: $e');
      return [];
    }
  }

  static Future<Map<String, dynamic>> getTeacherAttendanceSummary(List<String> teacherIds) async {
    if (teacherIds.isEmpty) return {};
    try {
      final data = await _client.get(
        '${ApiConstants.teacherAttendance}/summary',
        queryParams: {'teacherIds': teacherIds.join(',')},
      );
      return data is Map<String, dynamic> ? data : {};
    } catch (e) {
      print('Error fetching teacher attendance summary: $e');
      return {};
    }
  }

  static Future<List<Map<String, dynamic>>> getTeacherPayrollHistory(String teacherId) async {
    try {
      final data = await _client.get('${ApiConstants.teacherPayroll}/$teacherId/history');
      if (data is List) return data.cast<Map<String, dynamic>>();
      if (data is Map && data['data'] is List) return (data['data'] as List).cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching teacher payroll history: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getSecurityAlerts({int limit = 20}) async {
    try {
      final data = await _client.get(
        '${ApiConstants.auth}/security-alerts',
        queryParams: {'limit': '$limit'},
      );
      if (data is List) return data.cast<Map<String, dynamic>>();
      return [];
    } catch (e) {
      print('Error fetching security alerts: $e');
      return [];
    }
  }
}