import 'api_client.dart';
import 'api_constants.dart';

/// Master-console actions that mirror the web master pages.
/// All calls use the shared ApiClient, so the login token is applied and the
/// acting user is resolved by the backend from the token (requireUser).
class MasterApi {
  static final ApiClient _c = ApiClient();

  static Map<String, dynamic> _map(dynamic v) => v is Map<String, dynamic> ? v : <String, dynamic>{};
  static List<Map<String, dynamic>> _list(dynamic v) =>
      (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  // ── Roles & Access  (GET /api/users/access, POST/DELETE /api/users/:id/roles) ──
  static Future<List<Map<String, dynamic>>> getUserAccess({String search = '', String role = ''}) async =>
      _list(await _c.get('/api/users/access', queryParams: {'search': search, 'role': role}));

  static Future<void> addUserRole(String userId, String role) async {
    await _c.post('/api/users/$userId/roles', body: {'role': role});
  }

  static Future<void> removeUserRole(String userId, String role) async {
    await _c.delete('/api/users/$userId/roles/$role');
  }

  // ── Pending fees  (GET /api/master-dashboard/pending-fees) ──
  static Future<Map<String, dynamic>> getPendingFees({String search = '', String collegeId = ''}) async =>
      _map(await _c.get('/api/master-dashboard/pending-fees', queryParams: {
        if (search.isNotEmpty) 'search': search,
        if (collegeId.isNotEmpty) 'collegeId': collegeId,
      }));

  // ── Masters  (GET /api/users/masters, POST /api/users/create-master) ──
  static Future<List<Map<String, dynamic>>> getMasters({String search = ''}) async =>
      _list(await _c.get('/api/users/masters', queryParams: {'search': search}));

  static Future<Map<String, dynamic>> createMaster({
    required String name,
    required String email,
    required String phone,
    required String createdByUserId,
    bool linkExistingUser = false,
  }) async =>
      _map(await _c.post('/api/users/create-master', body: {
        'name': name,
        'email': email,
        'phone': phone,
        'createdByUserId': createdByUserId,
        if (linkExistingUser) 'linkExistingUser': true,
      }));

  // ── Directors ──
  static Future<List<Map<String, dynamic>>> getDirectors() async => _list(await _c.get('/api/directors'));

  static Future<void> updateDirector(
    String directorId, {
    required String name,
    required String email,
    required String phone,
    required List<String> collegeIds,
  }) async {
    await _c.patch('/api/directors/$directorId', body: {
      'name': name,
      'email': email,
      'phone': phone,
      'collegeIds': collegeIds,
    });
  }

  static Future<void> deleteDirector(String directorId) async {
    await _c.delete('/api/directors/$directorId');
  }

  // ── Teachers ──
  static Future<Map<String, dynamic>> getTeacher(String teacherId) async =>
      _map(await _c.get('/api/teachers/$teacherId'));

  static Future<void> setTeacherStatus(String teacherId, String status) async {
    await _c.patch('/api/teachers/$teacherId/status', body: {'status': status});
  }

  static Future<void> setTeacherHod(String teacherId, bool isHod) async {
    await _c.patch('/api/teachers/$teacherId/hod', body: {'isHOD': isHod});
  }

  static Future<Map<String, dynamic>> createTeacher(Map<String, dynamic> body) async =>
      _map(await _c.post('/api/teachers', body: body));

  // ── Students ──
  static Future<void> setStudentStatus(String studentId, String status) async {
    await _c.patch('/api/students/$studentId/status', body: {'status': status});
  }

  // ── College structure (branches / departments) ──
  static Future<Map<String, dynamic>> getCollege(String collegeId) async =>
      _map(await _c.get('/api/colleges/$collegeId'));

  static Future<void> setBranchStatus(String collegeId, String branchId, String status) async {
    await _c.patch('/api/colleges/$collegeId/branches/$branchId/status', body: {'status': status});
  }

  static Future<void> deleteBranch(String collegeId, String branchId) async {
    await _c.delete('/api/colleges/$collegeId/branches/$branchId');
  }

  static Future<void> addDepartment(String collegeId, String branchId,
      {required String name, required String courseId}) async {
    await _c.post('/api/colleges/$collegeId/branches/$branchId/departments',
        body: {'name': name, 'courseId': courseId});
  }

  static Future<void> updateDepartment(String collegeId, String branchId, String departmentId,
      {required String name, required String courseId}) async {
    await _c.patch('/api/colleges/$collegeId/branches/$branchId/departments/$departmentId',
        body: {'name': name, 'courseId': courseId});
  }

  static Future<void> setDepartmentStatus(
      String collegeId, String branchId, String departmentId, String status) async {
    await _c.patch('/api/colleges/$collegeId/branches/$branchId/departments/$departmentId/status',
        body: {'status': status});
  }

  static Future<void> deleteDepartment(String collegeId, String branchId, String departmentId) async {
    await _c.delete('/api/colleges/$collegeId/branches/$branchId/departments/$departmentId');
  }

  /// POST .../departments/:departmentId/batches — body { startYear, durationYears, autoCreated? }.
  /// The backend treats a duplicate admission year as a no-op success.
  static Future<void> addBatch(
    String collegeId,
    String branchId,
    String departmentId, {
    required int startYear,
    required int durationYears,
    bool autoCreated = false,
  }) async {
    await _c.post(
      '/api/colleges/$collegeId/branches/$branchId/departments/$departmentId/batches',
      body: {
        'startYear': startYear,
        'durationYears': durationYears,
        if (autoCreated) 'autoCreated': true,
      },
    );
  }

  // ── Manuals (master can upload and delete) ──
  static Future<void> uploadManual({
    required List<int> bytes,
    required String filename,
    required String contentType,
    required String name,
    required String type, // PDF | PPT | Document
    String description = '',
  }) async {
    await _c.postMultipart(
      '${ApiConstants.fileBaseUrl}/api/manuals',
      bytes: bytes,
      filename: filename,
      fileField: 'files',
      contentType: contentType,
      fields: {'types': type, 'names': name, 'descriptions': description},
    );
  }

  static Future<void> deleteManual(String manualId) async {
    await _c.delete('/api/manuals/$manualId');
  }
}