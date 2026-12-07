import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'flight_hero_banner.dart';
import 'student_pages.dart';

class StudentDashboard extends StatefulWidget {
  const StudentDashboard({super.key});

  @override
  State<StudentDashboard> createState() => _StudentDashboardState();
}

class _StudentDashboardState extends State<StudentDashboard> {
  static const int _passMark = 80; // same as web PASS_MARK
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];

  bool isLoading = true;
  String? error;
  List<Map<String, dynamic>> todayTimetable = [];
  List<Map<String, dynamic>> unitProgress = [];
  int assignmentsDue = 0;
  int unitsCompleted = 0;
  int totalUnits = 0;
  String attendanceText = '—';
  String cgpaText = '—';
  String progressLabel = 'Current Subjects';
  String eyebrow = '';
  Map<String, dynamic>? focusSubject;
  List<Map<String, dynamic>> alerts = [];

  // ---------- Gamification (mirrors web extras.gamification) ----------
  int _xp = 0;
  int _streakDays = 0;
  int? _rank;
  int? _rankOf;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchDashboardData());
  }

  // Runs one request; a failure in one widget's data must not blank the whole dashboard.
  Future<T?> _safe<T>(Future<T> Function() f, String label) async {
    try {
      return await f();
    } catch (e) {
      debugPrint('Dashboard: $label failed: $e');
      return null;
    }
  }

  String _to12Hour(dynamic t) {
    final parts = (t?.toString() ?? '').split(':');
    if (parts.length < 2) return t?.toString() ?? '';
    final h = int.tryParse(parts[0]) ?? 0;
    final m = parts[1].padLeft(2, '0').substring(0, 2);
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:$m ${h >= 12 ? 'PM' : 'AM'}';
  }

  int? _mins(dynamic t) {
    final parts = (t?.toString() ?? '').split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1].substring(0, 2));
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12
        ? 'Good morning'
        : (h < 17 ? 'Good afternoon' : 'Good evening');
  }

  // Mirrors the web's levelFromXp — returns level + progress into that level.
  ({int level, int into, int next}) _levelFromXp(int xp) {
    const perLevel = 500; // Changed from 250 to match web
    final level = (xp ~/ perLevel) + 1;
    return (level: level, into: xp % perLevel, next: perLevel);
  }

  void _open(String title, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: page),
    ));
  }

  void _resumeLearning() {
    final f = focusSubject;
    if (f == null) {
      _open('My Subjects', const StudentSubjects());
      return;
    }
    _open(
      (f['name'] as String?) ?? 'Subject',
      StudentSubjectUnits(
        subjectId: f['_id'].toString(),
        subjectName: (f['name'] as String?) ?? '',
        subjectCode: (f['code'] as String?) ?? '',
      ),
    );
  }

  Future<void> _fetchDashboardData() async {
    final auth = context.read<AuthState>();

    String? studentId = auth.studentId ?? auth.user?['studentId']?.toString();
    if (studentId == null) {
      final userId =
          auth.user?['id']?.toString() ?? auth.user?['_id']?.toString();
      if (userId != null) studentId = await ApiService.getStudentByUserId(userId);
    }
    if (studentId == null) {
      setState(() {
        isLoading = false;
        error = 'Student ID not found. Please re-login.';
      });
      return;
    }
    final sid = studentId;

    // Fire everything in parallel, each isolated.
    final results = await Future.wait<dynamic>([
      _safe(() => ApiService.getStudentCurrentSubjects(sid), 'current-subjects'),
      _safe(() => ApiService.getStudentAttendanceSummary(sid),
          'attendance summary'),
      _safe(() => ApiService.getStudentMarksProgress(sid), 'marks-progress'),
      _safe(() => ApiService.getStudentTimetableFull(sid), 'timetable'),
      _safe(() => ApiService.getStudentAssignmentsOverview(sid),
          'assignments overview'),
      _safe(() async {
        final uid =
            auth.user?['id']?.toString() ?? auth.user?['_id']?.toString();
        return uid == null
            ? <String, dynamic>{}
            : await ApiService.getStudentProfileByUserId(uid);
      }, 'student profile'),
      // Fetch dashboard extras for gamification
      _safe(() => ApiService.getStudentDashboardExtras(sid), 'dashboard extras'),
    ]);
    
    final subjectsRes = results[0] as Map<String, dynamic>?;
    final attRes = results[1] as Map<String, dynamic>?;
    final marksRes = results[2] as Map<String, dynamic>?;
    final ttRes = results[3] as Map<String, dynamic>?;
    final asgRes = results[4] as Map<String, dynamic>?;
    final profile = results[5] as Map<String, dynamic>?;
    
    // Safely parse extras, handling potential 'data' wrapper
    final extrasRes = results[6] as Map<String, dynamic>?;
    final extrasData = extrasRes?['data'] as Map<String, dynamic>? ?? extrasRes;

    // If literally nothing loaded, show the error screen instead of a blank dashboard.
    if (results.every((r) => r == null)) {
      setState(() {
        isLoading = false;
        error =
            'Could not reach the server. Check your connection and try again.';
      });
      return;
    }

    // ---- Units: first unlocked subject, same as the web "Learning path" ----
    final subjects = ((subjectsRes?['subjects'] as List?) ?? [])
        .cast<Map<String, dynamic>>();
    Map<String, dynamic>? focus;
    for (final s in subjects) {
      if (s['locked'] != true) {
        focus = s;
        break;
      }
    }
    var units = <Map<String, dynamic>>[];
    if (focus != null) {
      final detail = await _safe(
          () => ApiService.getStudentSubjectDetail(sid, focus!['_id'].toString()),
          'subject detail');
      units = ((detail?['units'] as List?) ?? []).cast<Map<String, dynamic>>();
    }
    // The web builds this list from the raw progress record (it carries attempts).
    // Names come from the subject detail, matched by unit order.
    Map<String, dynamic>? prog;
    if (focus != null) {
      prog = await _safe(
          () => ApiService.getStudentSubjectProgress(
              sid, focus!['_id'].toString()),
          'subject progress');
    }
    final progUnits = ((prog?['units'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList()
      ..sort((x, y) =>
          ((x['unitOrder'] as num?) ?? 0).compareTo((y['unitOrder'] as num?) ?? 0));
    String nameFor(int order) {
      for (final d in units) {
        if ((d['order'] as num?)?.toInt() == order) return '${d['name'] ?? ''}';
      }
      return '';
    }

    final source = progUnits.isNotEmpty ? progUnits : units;
    var nextAssigned = false;
    final uiUnits = <Map<String, dynamic>>[];
    for (var i = 0; i < source.length; i++) {
      final u = source[i];
      final order =
          ((u['unitOrder'] ?? u['order']) as num?)?.toInt() ?? (i + 1);
      final best = ((u['bestScorePercentage'] as num?) ?? 0).round();
      final attempts = u['attempts'] is List ? (u['attempts'] as List).length : 0;
      final unlocked = u['unlocked'] == true;
      final passed = best >= _passMark;
      final done = u['completed'] == true || passed;
      // "Up next": first unlocked unit that hasn't reached the pass mark.
      final isNext = !nextAssigned && unlocked && !passed;
      if (isNext) nextAssigned = true;
      final name = nameFor(order);
      uiUnits.add({
        'title': name.isNotEmpty ? name : 'Unit $order',
        'order': order,
        'status': done ? 'Completed' : (unlocked ? 'Unlocked' : 'Locked'),
        'locked': !unlocked,
        'passed': passed,
        'score': best,
        'attempts': attempts,
        'next': isNext,
      });
    }

    // ---- Today's timetable (periods + slots → today's rows) ----
    final rows = <Map<String, dynamic>>[];
    if (ttRes != null && ttRes['available'] == true) {
      final todayName = _days[DateTime.now().weekday - 1];
      final periods = ((ttRes['periods'] as List?) ?? [])
          .cast<Map<String, dynamic>>()
          .where((p) => p['type'] != 'Break' && p['type'] != 'Lunch');
      final slots =
          ((ttRes['slots'] as List?) ?? []).cast<Map<String, dynamic>>();
      for (final p in periods) {
        final slot = slots.cast<Map<String, dynamic>?>().firstWhere(
              (s) =>
                  s!['day'] == todayName &&
                  s['periodId']?.toString() == p['periodId']?.toString(),
              orElse: () => null,
            );
        if (slot == null) continue;
        final room = (slot['isLab'] == true &&
                (slot['labRoom'] ?? '').toString().isNotEmpty)
            ? 'Lab: ${slot['labRoom']}'
            : (slot['teacherName'] ?? '').toString();
        rows.add({
          'hour': '${_to12Hour(p['startTime'])}–${_to12Hour(p['endTime'])}',
          'subject': slot['subject'] ?? '—',
          'room': room,
          '_start': _mins(p['startTime']),
        });
      }
    }

    // Classes a teacher added / changed today (not in the fixed timetable).
    // If one starts at the same time as a timetable row, it replaces it.
    for (final e in ((ttRes?['todayExtras'] as List?) ?? [])
        .cast<Map<String, dynamic>>()) {
      final start = _mins(e['startTime']);
      if (start == null) continue;
      rows.removeWhere((r) => r['_start'] == start);
      rows.add({
        'hour': '${_to12Hour(e['startTime'])}–${_to12Hour(e['endTime'])}',
        'subject': e['subject'] ?? '—',
        'room': (e['teacherName'] ?? '').toString(),
        '_start': start,
      });
    }
    rows.sort((a, b) =>
        ((a['_start'] as int?) ?? 0).compareTo((b['_start'] as int?) ?? 0));

    // ---- Assignments pending ----
    var due = 0;
    for (final r in ((asgRes?['subjects'] as List?) ?? [])
        .cast<Map<String, dynamic>>()) {
      if (r['unlocked'] != true) continue;
      final status = (r['assignment'] as Map?)?['status'];
      if (status == null ||
          ['Not Submitted', 'Correction Requested', 'Rejected']
              .contains(status)) {
        due++;
      }
    }

    // ---- Attendance + estimated CGPA (same formulas as web) ----
    final overall = attRes?['overallPct'];
    final scored = ((marksRes?['subjects'] as List?) ?? [])
        .cast<Map<String, dynamic>>()
        .where((s) => s['locked'] != true && s['avgScore'] != null)
        .map((s) => (s['avgScore'] as num).toDouble())
        .toList();
    final avg =
        scored.isEmpty ? null : scored.reduce((a, b) => a + b) / scored.length;

    // ---- Hero eyebrow: "BBA - Aviation Management — Semester 1" ----
    final yr = (profile?['currentYearNumber'] as num?)?.toInt();
    final sem = (profile?['currentSemesterNumber'] as num?)?.toInt();
    final overallSem = (yr != null && sem != null) ? (yr - 1) * 2 + sem : null;
    final course = (profile?['courseName'] as String?) ??
        (subjectsRes?['courseName'] as String?) ??
        '';
    final eyebrowText = [
      if (course.isNotEmpty) course,
      if (overallSem != null) 'Semester $overallSem',
    ].join(' — ');

    // ---- "Needs your attention" alerts (only from data we actually have) ----
    final hasAttRecords = ((attRes?['monthBreakdown'] as List?) ?? []).isNotEmpty;
    final alertList = <Map<String, dynamic>>[];
    if (hasAttRecords && overall != null && (overall as num) < 75) {
      alertList.add({
        'tone': 'red',
        'icon': Icons.schedule_rounded,
        'title': 'Attendance is ${overall.round()}% — below 75%',
        'text': 'Attend regularly to get back on track.',
      });
    }
    if (due > 0) {
      alertList.add({
        'tone': 'amber',
        'icon': Icons.edit_note_rounded,
        'title': '$due assignment${due > 1 ? 's' : ''} pending',
        'text': 'Open Assignments to submit.',
      });
    }
    final retry = units
        .where((u) =>
            u['unlocked'] == true &&
            u['completed'] != true &&
            ((u['bestScorePercentage'] as num?) ?? 0) > 0 &&
            ((u['bestScorePercentage'] as num?) ?? 0) < _passMark)
        .toList();
    if (retry.isNotEmpty) {
      alertList.add({
        'tone': 'amber',
        'icon': Icons.replay_rounded,
        'title': '${retry.first['name'] ?? 'A unit'} needs a re-attempt',
        'text':
            'Best score ${retry.first['bestScorePercentage']}% — you need $_passMark% to unlock the next unit.',
      });
    }

    // ---- Gamification from extras (fallback keeps placeholders) ----
    final gamification = extrasData?['gamification'] as Map<String, dynamic>?;
    
    // No backend endpoint exists for these yet, so never invent values:
    // show real data when the API returns it, otherwise zero / hidden rank.
    _xp = (gamification?['xp'] as num?)?.toInt() ?? 0;
    _streakDays = (gamification?['streakDays'] as num?)?.toInt() ?? 0;
    _rank = (gamification?['classRank'] as num?)?.toInt();
    _rankOf = (gamification?['classSize'] as num?)?.toInt();

    setState(() {
      eyebrow = eyebrowText;
      focusSubject = focus;
      alerts = alertList;
      unitProgress = uiUnits;
      unitsCompleted = uiUnits.where((u) => u['status'] == 'Completed').length;
      totalUnits = uiUnits.isNotEmpty
          ? uiUnits.length
          : ((focus?['totalUnits'] as num?)?.toInt() ?? 0);
      todayTimetable = rows;
      assignmentsDue = due;
      attendanceText = overall == null ? '—' : '${(overall as num).round()}%';
      cgpaText = avg == null ? '—' : (avg / 10).clamp(0, 10).toStringAsFixed(1);
      progressLabel = (focus?['name'] as String?) ?? 'No subject unlocked';
      isLoading = false;
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, color: AppColors.signalRed, size: 48),
            const SizedBox(height: 12),
            Text('Error loading dashboard', style: AppTheme.display(size: 16)),
            Text(error!,
                style: AppTheme.body(size: 12, color: AppColors.ink500)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  isLoading = true;
                  error = null;
                });
                _fetchDashboardData();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final auth = context.watch<AuthState>();
    final displayName = (auth.user?['name'] as String?) ??
        (auth.user?['fullName'] as String?) ??
        'Student';
    final firstName = displayName.trim().split(' ').first;
    final lvl = _levelFromXp(_xp);

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // ----- Hero (flight-flying animated banner) -----
        FlightHeroBanner(
          greeting: _greeting(),
          name: firstName,
          eyebrow: eyebrow,
          hint:
              "Complete each unit's assessment at $_passMark%+ to unlock the next unit. Small steps daily — take off higher every week.",
          level: lvl.level,
          xpIntoLevel: lvl.into,
          xpForNextLevel: lvl.next,
          streakDays: _streakDays,
          rank: _rank,
          rankOf: _rankOf,
          onResume: _resumeLearning,
          onAssess: () =>
              _open('Assessments', const StudentAssessmentsScreen()),
        ),

        // ----- Needs your attention -----
        if (alerts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Needs your attention (${alerts.length})',
                    style: AppTheme.display(size: 14)),
                const SizedBox(height: 8),
                ...alerts.map((a) {
                  final c = a['tone'] == 'red'
                      ? AppColors.signalRed
                      : AppColors.signalAmber;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.adapt(Colors.white),
                        borderRadius: BorderRadius.circular(12),
                        border: Border(left: BorderSide(color: c, width: 3)),
                        boxShadow: [
                          BoxShadow(
                              color: AppTheme.adapt(Colors.black).withOpacity(0.05),
                              blurRadius: 6)
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(a['icon'] as IconData, color: c, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a['title'] as String,
                                    style: AppTheme.body(
                                        size: 12.5,
                                        weight: FontWeight.w600,
                                        color: AppColors.ink900)),
                                const SizedBox(height: 2),
                                Text(a['text'] as String,
                                    style: AppTheme.body(
                                        size: 11, color: AppColors.ink500)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),

        // ----- Stats Grid -----
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                      child: StatTile(
                          label: 'CGPA',
                          value: cgpaText,
                          icon: Icons.star_rounded)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      label: 'Attendance',
                      value: attendanceText,
                      icon: Icons.event_available_rounded,
                      valueColor: AppColors.signalAmber,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Assignments Due',
                      value: assignmentsDue.toString(),
                      icon: Icons.assignment_late_outlined,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      label: 'Units Completed',
                      value: totalUnits > 0 ? '$unitsCompleted/$totalUnits' : '—',
                      icon: Icons.task_alt_rounded,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ----- Today's Timetable -----
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Today's Timetable", style: AppTheme.display(size: 15)),
                const SizedBox(height: 12),
                if (todayTimetable.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('No classes today.',
                        style: AppTheme.body(
                            size: 13, color: AppColors.ink500)),
                  )
                else
                  ...todayTimetable.map((t) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 76,
                              child: Text(t['hour'] ?? '--:--',
                                  style: AppTheme.mono(
                                      size: 10.5, color: AppColors.ink500)),
                            ),
                            Container(
                              width: 3,
                              height: 26,
                              color: AppColors.gold400,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t['subject'] ?? 'No subject',
                                      style: AppTheme.body(
                                          size: 12.5,
                                          weight: FontWeight.w600,
                                          color: AppColors.ink900)),
                                  Text(t['room'] ?? '',
                                      style: AppTheme.body(
                                          size: 10.5,
                                          color: AppColors.ink500)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // ----- Unit Progress -----
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Unit Progress', style: AppTheme.display(size: 15)),
                const SizedBox(height: 4),
                Text(progressLabel,
                    style: AppTheme.body(
                        size: 11.5, color: AppColors.ink500)),
                const SizedBox(height: 12),
                if (unitProgress.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('No units unlocked yet.',
                        style: AppTheme.body(
                            size: 13, color: AppColors.ink500)),
                  )
                else ...[
                  Row(children: [
                    Expanded(
                      child: AppProgressBar(
                        value: totalUnits > 0
                            ? (unitsCompleted / totalUnits) * 100
                            : 0,
                        tone: AppColors.signalGreen,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${totalUnits > 0 ? ((unitsCompleted / totalUnits) * 100).round() : 0}%  ·  $unitsCompleted/$totalUnits done',
                      style: AppTheme.body(
                          size: 11.5,
                          weight: FontWeight.w600,
                          color: AppColors.ink700),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  ...unitProgress.map((u) {
                    final locked = u['locked'] == true;
                    final passed = u['passed'] == true;
                    final score = (u['score'] as int?) ?? 0;
                    final attempts = (u['attempts'] as int?) ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: locked
                                  ? AppTheme.adapt(AppColors.surface200)
                                  : passed
                                      ? AppColors.signalGreen.withOpacity(0.12)
                                      : AppColors.gold400.withOpacity(0.25),
                            ),
                            child: locked
                                ? Icon(Icons.lock_outline_rounded,
                                    size: 14, color: AppTheme.adaptText(AppColors.ink400))
                                : passed
                                    ? const Icon(Icons.check_circle_rounded,
                                        size: 16, color: AppColors.signalGreen)
                                    : Text('${u['order']}',
                                        style: AppTheme.mono(
                                            size: 11, color: AppColors.gold600)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(u['title'] ?? 'Unit',
                                    style: AppTheme.body(
                                        size: 12.5,
                                        weight: FontWeight.w600,
                                        color: locked
                                            ? AppColors.ink400
                                            : AppColors.ink900),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                if (!locked) ...[
                                  const SizedBox(height: 5),
                                  Row(children: [
                                    SizedBox(
                                      width: 90,
                                      child: AppProgressBar(
                                        value: score.toDouble(),
                                        tone: passed
                                            ? AppColors.signalGreen
                                            : AppColors.gold500,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                        '$score% · $attempts attempt${attempts == 1 ? '' : 's'}',
                                        style: AppTheme.body(
                                            size: 10.5,
                                            color: AppColors.ink500)),
                                  ]),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (u['next'] == true)
                            const AppBadge('Up next', tone: AppColors.gold600)
                          else if (!locked && !passed && attempts > 0)
                            const AppBadge('Re-attempt',
                                tone: AppColors.signalAmber),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}