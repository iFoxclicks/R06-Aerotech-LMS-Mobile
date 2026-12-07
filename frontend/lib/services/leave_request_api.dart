import '../services/api_client.dart';
import '../services/api_constants.dart';

/// Talks to /api/leave-requests — the unified student -> teacher ->
/// director -> master leave approval chain. The server resolves who the
/// approver is from the applicant's role and place in the college
/// hierarchy; the client never picks an approver itself.
class LeaveRequestApi {
  static final ApiClient _client = ApiClient();

  /// Students only — the teachers who actually teach them, for the
  /// "who should approve this?" picker on the apply screen.
  static Future<List<Map<String, dynamic>>> getMyTeachers() async {
    final data = await _client.get('${ApiConstants.leaveRequests}/my-teachers');
    final list = (data as Map)['teachers'] as List? ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  /// Teachers only — the directors who oversee their college, for the
  /// "who should approve this?" picker on the apply screen.
  static Future<List<Map<String, dynamic>>> getMyDirectors() async {
    final data = await _client.get('${ApiConstants.leaveRequests}/my-directors');
    final list = (data as Map)['directors'] as List? ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  /// Submit a new leave request as the logged-in user (student, teacher,
  /// or director). [teacherUserId] is required for students — the ID of
  /// the teacher they picked from [getMyTeachers]; the server validates
  /// it's genuinely one of their teachers. [directorUserId] is required
  /// for teachers — the ID of the director they picked from
  /// [getMyDirectors]; the server validates it's genuinely one of the
  /// directors who oversee their college. Throws [ApiException] with a
  /// readable message on failure — surface `e.message` directly.
  static Future<Map<String, dynamic>> apply({
    required String leaveType,
    required DateTime fromDate,
    required DateTime toDate,
    required String reason,
    bool isHalfDay = false,
    String? teacherUserId,
    String? directorUserId,
  }) async {
    final data = await _client.post(ApiConstants.leaveRequests, body: {
      'leaveType': leaveType,
      'fromDate': fromDate.toIso8601String(),
      'toDate': toDate.toIso8601String(),
      'isHalfDay': isHalfDay,
      'reason': reason,
      if (teacherUserId != null) 'teacherUserId': teacherUserId,
      if (directorUserId != null) 'directorUserId': directorUserId,
    });
    return (data as Map).cast<String, dynamic>();
  }

  /// The logged-in user's own leave request history, newest first.
  static Future<List<Map<String, dynamic>>> getMine() async {
    final data = await _client.get('${ApiConstants.leaveRequests}/mine');
    final list = (data as Map)['requests'] as List? ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  /// Requests waiting on the logged-in user to decide — their approval
  /// inbox (teacher approving students, director approving teachers, or
  /// master approving directors). Pass [status] to filter, e.g. 'pending'.
  static Future<List<Map<String, dynamic>>> getForApproval({String? status}) async {
    final data = await _client.get(
      '${ApiConstants.leaveRequests}/for-approval',
      queryParams: status != null ? {'status': status} : null,
    );
    final list = (data as Map)['requests'] as List? ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  /// Teacher leave requests the logged-in master (all colleges) or director
  /// (their colleges) can decide. Backed by /api/teacher-leave/requests/all.
  static Future<List<Map<String, dynamic>>> getTeacherLeaveInbox({String? status}) async {
    final data = await _client.get(
      '${ApiConstants.teacherLeave}/requests/all',
      queryParams: status != null ? {'status': status} : null,
    );
    final list = (data as Map)['requests'] as List? ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  /// Approve or reject a teacher's leave request (master / director).
  static Future<void> decideTeacherLeave({
    required String teacherId,
    required String requestId,
    required bool approve,
  }) async {
    await _client.patch(
      '${ApiConstants.teacherLeave}/$teacherId/leave-requests/$requestId/decide',
      body: {'status': approve ? 'approved' : 'rejected'},
    );
  }

  /// Approve or reject a request the logged-in user is the approver for.
  static Future<Map<String, dynamic>> decide({
    required String requestId,
    required bool approve,
    String? note,
  }) async {
    final data = await _client.patch(
      '${ApiConstants.leaveRequests}/$requestId/decide',
      body: {
        'decision': approve ? 'approved' : 'rejected',
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
    return (data as Map).cast<String, dynamic>();
  }
}
