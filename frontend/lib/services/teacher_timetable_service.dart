import '../core/time_utils.dart';
import '../data/dummy_data.dart' show TimetableSlot;
import 'api_service.dart';
import 'teacher_api.dart';

/// Small holder for a resolved class's display label + curriculum year,
/// looked up once per college doc instead of once per slot.
class _ClassInfo {
  final String label;
  final int yearNumber;
  _ClassInfo(this.label, this.yearNumber);
}

/// Resolves a teacher's REAL timetable for today from the backend, in place
/// of the hardcoded `myTimetableToday` demo list. Each returned
/// [TimetableSlot] carries the class/college hierarchy IDs the student
/// attendance endpoints need.
class TeacherTimetableService {
  static const _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// Today's periods for the dashboard.
  ///
  /// The weekly timetable alone is not enough any more: teachers add classes
  /// that aren't on it ("Add class") and change a period's subject/class.
  /// Those live only in today's attendance record, so that record is merged
  /// in — otherwise an added class never shows on the dashboard.
  static Future<List<TimetableSlot>> getTodaySlots(String teacherId) async {
    if (teacherId.isEmpty) return [];

    List<TimetableSlot> base = [];
    try {
      base = await _timetableSlots(teacherId);
    } catch (e) {
      print('Error loading timetable slots: $e');
    }

    try {
      final today = await TeacherApi.getToday(teacherId);
      final periods = (today['periods'] as List? ?? []).whereType<Map>().toList();
      if (periods.isEmpty) return base;

      final raw = await ApiService.getTeacherRaw(teacherId);
      final collegeId = raw?['collegeId']?.toString();
      final branchId = raw?['branchId']?.toString();

      final baseBySlotId = {for (final s in base) s.periodId: s};
      final merged = <TimetableSlot>[];
      final usedBaseIds = <String>{};

      for (final p in periods) {
        final slotId = p['timetableSlotId']?.toString();
        final fromTimetable = slotId != null ? baseBySlotId[slotId] : null;
        if (fromTimetable != null) usedBaseIds.add(fromTimetable.periodId);

        final start = to12h(p['startTime']?.toString());
        final end = to12h(p['endTime']?.toString());
        final punched = (p['punchIn'] as Map?)?['time'] != null;
        final marked = p['attendanceMarked'] == true;
        final classId = p['classId']?.toString();

        merged.add(TimetableSlot(
          // The attendance period's own id — the attendance screens find the
          // period by this (or by its timetableSlotId).
          periodId: '${p['_id']}',
          hour: (start.isNotEmpty && end.isNotEmpty)
              ? '$start – $end'
              : (p['period']?.toString() ?? '—'),
          subject: (p['subject'] ?? fromTimetable?.subject ?? p['period'] ?? 'Free Period').toString(),
          className: (classId != null && classId.isNotEmpty && classId != 'null')
              ? (p['classLabel'] ?? fromTimetable?.className ?? 'Class').toString()
              : 'Free',
          room: (p['room'] ?? fromTimetable?.room ?? '').toString(),
          status: marked ? 'Marked' : (punched ? 'Present' : 'Not Marked'),
          classId: classId == 'null' ? null : classId,
          collegeId: collegeId,
          branchId: branchId,
          departmentId: p['departmentId']?.toString(),
          batchId: p['batchId']?.toString(),
          sectionId: p['sectionId']?.toString(),
          subjectId: p['subjectId']?.toString(),
          yearNumber: (p['yearNumber'] as num?)?.toInt() ?? fromTimetable?.yearNumber,
          semesterLabel: p['semesterLabel']?.toString(),
        ));
      }

      // timetable slots the attendance record doesn't know about
      for (final s in base) {
        if (!usedBaseIds.contains(s.periodId)) merged.add(s);
      }
      return merged;
    } catch (e) {
      print('Error merging today\'s attendance periods: $e');
      return base;
    }
  }

  static Future<List<TimetableSlot>> _timetableSlots(String teacherId) async {
    if (teacherId.isEmpty) return [];

    final raw = await ApiService.getTeacherRaw(teacherId);
    if (raw == null) return [];

    final collegeId = raw['collegeId']?.toString();
    final branchId = raw['branchId']?.toString();

    final history = (raw['timetableHistory'] as List?) ?? [];
    if (history.isEmpty) return [];

    final activeEntry = history.firstWhere(
      (e) => e is Map && e['isActive'] == true,
      orElse: () => history.last,
    ) as Map;

    final slots = (activeEntry['slots'] as List?) ?? [];
    if (slots.isEmpty) return [];

    final todayName = _dayNames[DateTime.now().weekday - 1];
    final todaySlots = slots
        .whereType<Map>()
        .where((s) => s['day'] == todayName)
        .toList()
      ..sort((a, b) =>
          (a['startTime']?.toString() ?? '').compareTo(b['startTime']?.toString() ?? ''));

    if (todaySlots.isEmpty) return [];

    // Merge in today's real attendance/punch statuses, keyed by
    // timetableSlotId, the same way teacher_hourly_attendance.dart does for
    // a single period — otherwise every slot falls back to 'Not Marked'
    // regardless of whether the teacher actually punched in.
    Map<String, String> punchedStatusBySlotId = {};
    try {
      final todayDate = DateTime.now().toIso8601String().split('T').first;
      final dayData = await ApiService.getTeacherDayAttendance(teacherId, todayDate);
      final periods = (dayData['periods'] as List?) ?? [];
      for (final p in periods) {
        if (p is! Map) continue;
        final slotId = p['timetableSlotId']?.toString();
        final rawStatus = p['status']?.toString();
        if (slotId == null || rawStatus == null) continue;
        if (rawStatus == 'Punched In' || rawStatus == 'Present' || rawStatus == 'Late') {
          punchedStatusBySlotId[slotId] = 'Present';
        } else if (rawStatus == 'On Leave' || rawStatus == 'Leave' || rawStatus == 'Paid Leave') {
          punchedStatusBySlotId[slotId] = rawStatus;
        }
        // 'Missed Punch' / 'Upcoming' / 'Absent' are left unmapped so the
        // dashboard's time-based fallback (Upcoming/Ongoing/Missed) applies.
      }
    } catch (e) {
      print('Error fetching day attendance for timetable merge: $e');
    }

    // Resolve class labels + yearNumber by walking the college's nested
    // branches → departments → batches → sections → classes tree once,
    // rather than one request per slot.
    Map<String, _ClassInfo> classInfoById = {};
    if (collegeId != null && collegeId.isNotEmpty) {
      try {
        final college = await ApiService.getCollegeById(collegeId);
        classInfoById = _buildClassInfoMap(college.branches);
      } catch (e) {
        print('Error resolving class labels for timetable: $e');
      }
    }

    return todaySlots.map((s) {
      final classId = s['classId']?.toString();
      final info = classId != null ? classInfoById[classId] : null;
      final startTime = s['startTime']?.toString();
      final endTime = s['endTime']?.toString();
      final periodId = s['_id']?.toString() ?? '';

      return TimetableSlot(
        periodId: periodId,
        hour: (startTime != null && endTime != null && startTime.isNotEmpty)
            ? '$startTime – $endTime'
            : (s['periodLabel']?.toString() ?? '—'),
        subject: s['subject']?.toString() ?? 'Free Period',
        className: info?.label ?? (classId != null ? 'Class' : 'Free'),
        room: (s['room'] ?? s['labRoom'])?.toString() ?? '',
        status: punchedStatusBySlotId[periodId] ?? 'Not Marked',
        classId: classId,
        collegeId: collegeId,
        branchId: branchId,
        departmentId: s['departmentId']?.toString(),
        batchId: s['batchId']?.toString(),
        sectionId: s['sectionId']?.toString(),
        subjectId: null,
        yearNumber: info?.yearNumber,
      );
    }).toList();
  }

  static Map<String, _ClassInfo> _buildClassInfoMap(List<dynamic> branches) {
    final map = <String, _ClassInfo>{};
    for (final b in branches) {
      if (b is! Map) continue;
      final departments = (b['departments'] as List?) ?? [];
      for (final d in departments) {
        if (d is! Map) continue;
        final batches = (d['batches'] as List?) ?? [];
        for (final bt in batches) {
          if (bt is! Map) continue;
          final sections = (bt['sections'] as List?) ?? [];
          for (final sec in sections) {
            if (sec is! Map) continue;
            final classes = (sec['classes'] as List?) ?? [];
            for (final c in classes) {
              if (c is! Map) continue;
              final id = c['_id']?.toString();
              if (id == null) continue;
              map[id] = _ClassInfo(
                c['label']?.toString() ?? 'Class',
                (c['yearNumber'] as num?)?.toInt() ?? 1,
              );
            }
          }
        }
      }
    }
    return map;
  }
} 