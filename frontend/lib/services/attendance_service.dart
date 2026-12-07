import '../core/time_utils.dart';
import '../models/student_attendance_row.dart';
import '../data/dummy_data.dart' show TimetableSlot;
import 'api_service.dart';
import 'teacher_api.dart';

/// Roster + save for the Class Attendance page.
///
/// Classes are now chosen per day (Attendance page: Add class / Change), so a
/// timetable slot no longer carries the class. The class, subject and period
/// come from today's attendance period instead, and students can only be
/// marked after the teacher has punched in for that period (selfie + GPS) —
/// the same rules the web page enforces, and the server refuses the roster
/// otherwise.
/// A friendly "can't mark students yet" state (not a failure): the screen
/// shows [title] and [message] with a back button instead of a red error.
class AttendanceNotReady implements Exception {
  final String title;
  final String message;
  const AttendanceNotReady(this.title, this.message);
  @override
  String toString() => message;
}

class AttendanceService {
  final String teacherId;
  AttendanceService({required this.teacherId});

  Map<String, dynamic>? _period; // today's attendance period for the slot
  Map<String, dynamic>? _teacherRaw;

  /// Finds today's attendance period for the tapped timetable slot.
  Future<Map<String, dynamic>> _resolve(TimetableSlot slot) async {
    if (slot.periodId.isEmpty) {
      throw const AttendanceNotReady(
          'No class this hour',
          "You don't have a class scheduled right now, so there are no students to mark.\n\nTaking a class that isn't on your timetable? Go to Attendance and tap Add class. Your own college attendance is separate and can be marked from the Attendance page.");
    }
    final today = await TeacherApi.getToday(teacherId);
    final periods = (today['periods'] as List? ?? []).whereType<Map>();
    final hit = periods.where((p) =>
        '${p['timetableSlotId']}' == slot.periodId || '${p['_id']}' == slot.periodId);
    if (hit.isEmpty) {
      throw const AttendanceNotReady(
          'Period not added yet',
          "This period isn't in today's attendance yet. Go to Attendance and tap Add class to include it.");
    }
    final p = Map<String, dynamic>.from(hit.first);

    if ((p['punchIn'] as Map?)?['time'] == null) {
      throw const AttendanceNotReady(
          'Punch in first',
          'Punch in for this period on the Attendance page, then come back to mark your students.');
    }
    if ('${p['classId'] ?? ''}'.isEmpty || p['classId'] == null) {
      throw const AttendanceNotReady(
          'No class selected',
          'This period has no class yet. Go to Attendance and tap Change class / subject to pick one.');
    }
    return p;
  }

  Future<List<StudentAttendanceRow>> fetchPeriodAttendance({
    required String date,
    required TimetableSlot slot,
  }) async {
    final p = await _resolve(slot);
    _period = p;
    final students = await TeacherApi.getPeriodStudents(teacherId, '${p['_id']}');
    // Use the saved status when attendance was already marked for this
    // period; otherwise default to Present — teachers mark the absentees.
    return students
        .map((s) => StudentAttendanceRow(
              id: '${s['_id']}',
              name: '${s['name'] ?? 'Unnamed'}',
              roll: '${s['roll'] ?? ''}',
              status: '${s['attendanceStatus'] ?? ''}' == 'Absent'
                  ? 'Absent'
                  : 'Present',
            ))
        .toList();
  }

  /// Saves attendance for the whole roster in one call.
  Future<void> submitPeriodAttendance({
    required List<StudentAttendanceRow> roster,
    required TimetableSlot slot,
    required String date,
    required String userId,
  }) async {
    if (userId.isEmpty) {
      throw Exception('Missing logged-in user id. Please re-login.');
    }
    final p = _period ?? await _resolve(slot);
    _teacherRaw ??= await ApiService.getTeacherRaw(teacherId).catchError((_) => <String, dynamic>{});
    final tr = _teacherRaw ?? {};

    final result = await ApiService.bulkMarkStudentAttendance(
      classId: '${p['classId']}',
      // the server's "today" is the UTC date — see attendanceDateToday()
      date: attendanceDateToday(),
      yearNumber: (p['yearNumber'] as num?)?.toInt() ?? 1,
      period: '${p['period'] ?? p['periodLabel'] ?? ''}',
      userId: userId,
      markedById: teacherId,
      semesterLabel: p['semesterLabel']?.toString(),
      subjectId: p['subjectId']?.toString(),
      subjectName: p['subject']?.toString(),
      collegeId: tr['collegeId']?.toString(),
      branchId: tr['branchId']?.toString(),
      departmentId: p['departmentId']?.toString(),
      batchId: p['batchId']?.toString(),
      sectionId: p['sectionId']?.toString(),
      shiftId: p['shiftId']?.toString(),
      room: p['room']?.toString(),
      entries: roster
          .map((r) => {'studentId': r.id, 'status': r.status})
          .toList(),
    );

    final failed = result['failed'];
    if (failed is List && failed.isNotEmpty) {
      throw Exception(
          '${result['updated'] ?? 0} saved, ${failed.length} failed. Tap Submit again to retry.');
    }
  }
}