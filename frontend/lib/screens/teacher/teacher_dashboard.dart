import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/teacher_timetable_service.dart';
import '../../models/teacher_model.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'teacher_hourly_attendance.dart';
import 'teacher_class_attendance.dart';
import 'teacher_dashboard_sections.dart';
import 'teacher_college_punch_card.dart';
import '../../data/dummy_data.dart' show TimetableSlot;

class TeacherDashboard extends StatefulWidget {
  const TeacherDashboard({super.key});

  @override
  State<TeacherDashboard> createState() => _TeacherDashboardState();
}

class _TeacherDashboardState extends State<TeacherDashboard> {
  Timer? _pollTimer;
  Future<DashboardData>? _dashboardFuture;
  String? _lastTeacherId;

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(const Duration(seconds: 90), (_) => _refresh());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  /// Every attendance entry point goes through the same GPS + selfie flow as
  /// the Attendance page (day punch -> period punch -> mark students). The old
  /// selfie-only screen never sent a location.
  Future<void> _openAttendance(TimetableSlot slot) async {
    final auth = context.read<AuthState>();
    final teacherId = auth.teacherId ?? auth.user?['teacherId']?.toString() ?? '';
    
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TeacherHourlyAttendanceScreen(
          slot: slot,
          teacherId: teacherId,
          date: DateTime.now().toIso8601String().split('T').first,
        ),
      ),
    );
    if (mounted) _refresh(); // statuses on the dashboard changed
  }

  Future<void> _refresh() async {
    final auth = context.read<AuthState>();
    setState(() {
      _dashboardFuture = _fetchDashboardData(auth);
    });
    await _dashboardFuture;
  }

  // -------------------- TIME PARSING HELPERS --------------------
  DateTime _parseTimeToToday(String timeStr) {
    final trimmed = timeStr.trim();
    final parts = trimmed.split(' ');
    if (parts.length != 2) return DateTime.now();
    final time = parts[0].split(':');
    if (time.length != 2) return DateTime.now();
    
    int hour = int.parse(time[0]);
    int minute = int.parse(time[1]);
    final ampm = parts[1].toUpperCase();
    if (ampm == 'PM' && hour != 12) hour += 12;
    if (ampm == 'AM' && hour == 12) hour = 0;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, hour, minute);
  }

  ({DateTime start, DateTime end}) _parseSlotTimes(TimetableSlot slot) {
    final raw = slot.hour.trim();
    final parts = raw.split(RegExp(r'\s*[–—\-]\s*'));
    if (parts.length != 2) {
      final now = DateTime.now();
      return (start: now, end: now);
    }
    return (start: _parseTimeToToday(parts[0]), end: _parseTimeToToday(parts[1]));
  }

  // Matches web logic (60-minute window for "current", else next upcoming)
  TimetableSlot? _findCurrentSlot(List<TimetableSlot> slots) {
    if (slots.isEmpty) return null;
    final now = DateTime.now();
    TimetableSlot? nextUpcoming;
    TimetableSlot? lastSlot;

    for (var slot in slots) {
      final times = _parseSlotTimes(slot);
      lastSlot = slot;

      if (now.isAfter(times.start) && now.isBefore(times.start.add(const Duration(minutes: 60)))) {
        return slot;
      }
      if (now.isBefore(times.start) && nextUpcoming == null) {
        nextUpcoming = slot;
      }
    }
    return nextUpcoming ?? lastSlot;
  }

  // FIXED: Matches web logic exactly.
  // - Before start: "Upcoming"
  // - During class (e.g. 12:00 PM - 1:00 PM): "Live now"
  // - After class ends (if not marked): "Missed"
  String _slotDisplayStatus(TimetableSlot slot) {
    // If already marked, return that status
    if (slot.status == 'Present' || slot.status == 'Marked') return slot.status;
    
    final times = _parseSlotTimes(slot);
    final now = DateTime.now();
    
    // Before class starts
    if (now.isBefore(times.start)) return 'Upcoming';
    
    // During class time (e.g., 12:00 PM to 1:00 PM)
    if (now.isBefore(times.end)) return 'Live now';
    
    // After class ends and still not marked
    return 'Missed';
  }

  // -------------------- DATA FETCHING --------------------
  Future<DashboardData> _fetchDashboardData(AuthState auth) async {
    final teacherId = auth.teacherId ?? auth.user?['teacherId']?.toString() ?? '';

    if (teacherId.isEmpty) {
      return DashboardData.empty(auth.user?['name']?.toString() ?? 'Teacher');
    }

    // Fetch all data concurrently for speed
    final results = await Future.wait([
      ApiService.getTeacherRaw(teacherId).catchError((e) {
        print('❌ Error fetching raw teacher record: $e');
        return null;
      }),
      TeacherTimetableService.getTodaySlots(teacherId).catchError((e) {
        print('❌ Error fetching timetable: $e');
        return <TimetableSlot>[];
      }),
      ApiService.getTeacherDashboardSummary().catchError((e) {
        print('❌ Error fetching dashboard summary: $e');
        return <String, dynamic>{};
      }),
    ]);

    final rawTeacher = results[0] as Map<String, dynamic>?;
    final slots = results[1] as List<TimetableSlot>;
    final summaryJson = results[2] as Map<String, dynamic>;

    // Parse the backend summary
    final summary = TeacherDashboardSummary.fromJson(summaryJson);

    // Sort slots by start time
    slots.sort((a, b) {
      final aStart = _parseSlotTimes(a).start;
      final bStart = _parseSlotTimes(b).start;
      return aStart.compareTo(bStart);
    });

    final currentSlot = _findCurrentSlot(slots);

    // First unmarked slot (for attendance marking fallback)
    final nextUnmarked = slots.firstWhere(
      (s) => s.status != 'Present' && s.status != 'Marked',
      orElse: () => slots.isNotEmpty ? slots.first : TimetableSlot(
        subject: 'No classes', hour: '--:--', className: '', room: '', periodId: '', status: 'Not Marked',
      ),
    );

    final displayName = (auth.user?['name'] as String?) ??
        (auth.user?['fullName'] as String?) ??
        rawTeacher?['name'] as String? ??
        'Teacher';

    // ==============================================================
    // Match Web Dashboard Logic for KPI Counts
    // ==============================================================
    
    // 1. "My Subjects" = teacher.subjectsTaught.length
    int subjectCount = 0;
    if (rawTeacher != null && rawTeacher['subjectsTaught'] is List) {
      subjectCount = (rawTeacher['subjectsTaught'] as List).length;
    }
    // Fallback to today's slots if subjectsTaught is missing
    if (subjectCount == 0) {
      subjectCount = slots.map((s) => s.subject).toSet().length;
    }

    // 2. "Classrooms" = unique classIds in active timetable history
    int classroomCount = 0;
    if (rawTeacher != null && rawTeacher['timetableHistory'] is List) {
      final history = rawTeacher['timetableHistory'] as List;
      final activeEntry = history.firstWhere(
        (e) => e is Map && e['isActive'] == true,
        orElse: () => null,
      );
      if (activeEntry != null && activeEntry['slots'] is List) {
        final slotsList = activeEntry['slots'] as List;
        final uniqueClassIds = slotsList
            .where((s) => s is Map && s['classId'] != null && s['classId'].toString().isNotEmpty)
            .map((s) => s['classId'].toString())
            .toSet();
        classroomCount = uniqueClassIds.length;
      }
    }
    // Fallback to today's slots if timetableHistory is missing
    if (classroomCount == 0) {
      classroomCount = slots
          .map((s) => s.classId)
          .where((id) => id != null && id.isNotEmpty)
          .toSet()
          .length;
    }

    return DashboardData(
      teacher: null,
      todaySlots: slots,
      currentSlot: currentSlot,
      nextUnmarkedSlot: nextUnmarked,
      teacherId: teacherId,
      displayName: displayName,
      subjectCount: subjectCount,
      classroomCount: classroomCount,
      pendingReviews: summary.pendingReviews,
      teachingScore: summary.teachingScore,
      teachingScoreLabel: summary.teachingScoreLabel,
      avgAttendance: summary.avgAttendance,
      pendingLeaves: summary.pendingLeaves,
      summaryRaw: summaryJson,
    );
  }

  // -------------------- BUILD --------------------
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final teacherId = auth.teacherId ?? auth.user?['teacherId']?.toString() ?? '';

    if (_dashboardFuture == null || _lastTeacherId != teacherId) {
      _lastTeacherId = teacherId;
      _dashboardFuture = _fetchDashboardData(auth);
    }

    return FutureBuilder<DashboardData>(
      future: _dashboardFuture,
      key: ValueKey(teacherId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, color: AppColors.signalRed, size: 48),
                const SizedBox(height: 12),
                Text('Error loading dashboard', style: AppTheme.display(size: 16)),
                Text(snapshot.error.toString(), style: AppTheme.body(size: 12, color: AppColors.ink500)),
                const SizedBox(height: 16),
                ElevatedButton(onPressed: _refresh, child: const Text('Retry')),
              ],
            ),
          );
        }

        final data = snapshot.data;
        if (data == null) return const Center(child: Text('No data'));

        return RefreshIndicator(
          onRefresh: _refresh,
          child: _buildDashboardContent(data),
        );
      },
    );
  }

  Widget _buildDashboardContent(DashboardData data) {
    final todaySlots = data.todaySlots;
    final currentSlot = data.currentSlot ?? data.nextUnmarkedSlot ?? TimetableSlot(
      subject: 'No classes', hour: '--:--', className: '', room: '', periodId: '', status: 'Not Marked',
    );
    final todayDate = DateTime.now().toIso8601String().split('T').first;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Row(
            children: [
              AppAvatar(data.displayName, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(DateTime.now().hour < 12 ? 'Good morning,' : DateTime.now().hour < 17 ? 'Good afternoon,' : 'Good evening,', style: AppTheme.body(size: 12, color: AppColors.ink500)),
                    Text(data.displayName, style: AppTheme.display(size: 17)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // College (day) punch - the first thing a teacher does each day
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TeacherCollegePunchCard(teacherId: data.teacherId),
        ),

        // Hero card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.navy900, AppColors.navy700],
                begin: Alignment.topLeft, end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(kRadiusXl),
              boxShadow: kPanelShadow,
            ),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(switch (_slotDisplayStatus(currentSlot)) { 'Upcoming' => 'NEXT CLASS', 'Missed' => 'LAST CLASS', _ => 'CURRENT HOUR' }, style: AppTheme.mono(size: 10, color: AppColors.gold300)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(currentSlot.subject, style: AppTheme.display(size: 18, weight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 3),
                Text('${currentSlot.hour} · ${currentSlot.className} · ${currentSlot.room}', style: AppTheme.body(size: 12, color: AppColors.mist300)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.gold400,
                            foregroundColor: AppColors.navy950,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                          ),
                          onPressed: () => _openAttendance(currentSlot),
                          icon: const Icon(Icons.camera_alt_rounded, size: 18),
                          label: Text('Mark My Attendance', style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppTheme.onGold)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withOpacity(0.3)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TeacherClassAttendanceScreen(slot: currentSlot, teacherId: data.teacherId, date: todayDate),
                      ),
                    ),
                    icon: const Icon(Icons.how_to_reg_rounded, size: 17),
                    label: Text('Mark Class Attendance', style: AppTheme.body(size: 12, weight: FontWeight.w600, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Stats grid
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: StatTile(label: 'My Subjects', value: data.subjectCount.toString(), icon: Icons.menu_book_rounded)),
                  const SizedBox(width: 10),
                  Expanded(child: StatTile(label: 'Classrooms', value: data.classroomCount.toString(), icon: Icons.groups_rounded)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: StatTile(
                    label: 'Pending Reviews', 
                    value: data.pendingReviews.toString(), 
                    icon: Icons.fact_check_outlined, 
                    valueColor: data.pendingReviews > 0 ? AppColors.signalAmber : AppColors.ink900,
                    sub: 'Assignments',
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: StatTile(
                    label: 'Avg. Attendance', 
                    value: data.avgAttendance != null ? '${data.avgAttendance}%' : '-', 
                    icon: Icons.check_circle_outline_rounded,
                    sub: 'Class average',
                  )),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Timetable list
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(child: Text("Today's Timetable", style: AppTheme.display(size: 15))),
            ],
          ),
        ),
        const SizedBox(height: 10),
        ...todaySlots.map((s) {
          final displayStatus = _slotDisplayStatus(s);
          final isPresent = displayStatus == 'Present' || displayStatus == 'Marked';
          final isMissed = displayStatus == 'Missed';
          // If it's "Live now", it will fall into the else block and use gold600
          final tileColor = isPresent ? AppColors.signalGreen : isMissed ? AppColors.signalRed : AppColors.gold600;
          final tileIcon = isPresent ? Icons.check_circle_rounded : isMissed ? Icons.error_outline_rounded : Icons.schedule_rounded;
          
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppCard(
              onTap: () => _openAttendance(s),
              child: Row(
                children: [
                  Container(
                    width: 44, height: 44,
                    decoration: BoxDecoration(
                      color: tileColor.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(kRadiusMd),
                    ),
                    child: Icon(tileIcon, color: tileColor, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.subject, style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900), maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text('${s.hour} · ${s.className}', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                      ],
                    ),
                  ),
                  AppBadge(displayStatus),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 18),
        TeacherDashboardSections(summary: data.summaryRaw, onChanged: _refresh),
      ],
    );
  }
}

// -------------------- DATA MODELS --------------------

/// Parses the JSON response from `/api/teacher-dashboard/summary`
class TeacherDashboardSummary {
  final int pendingReviews;
  final int pendingLeaves;
  final double? teachingScore;
  final String teachingScoreLabel;
  final double? avgAttendance;

  TeacherDashboardSummary({
    required this.pendingReviews,
    required this.pendingLeaves,
    this.teachingScore,
    required this.teachingScoreLabel,
    this.avgAttendance,
  });

  factory TeacherDashboardSummary.fromJson(Map<String, dynamic> json) {
    final assignments = json['assignments'] as Map<String, dynamic>? ?? {};
    final performance = json['performance'] as Map<String, dynamic>? ?? {};
    final classTeacher = json['classTeacher'] as Map<String, dynamic>? ?? {};
    final overall = performance['overall'] as Map<String, dynamic>? ?? {};

    // Extract average attendance from the first class if the teacher is a class teacher
    double? avgAtt;
    final classes = classTeacher['classes'] as List<dynamic>?;
    if (classes != null && classes.isNotEmpty) {
      final firstClass = classes[0] as Map<String, dynamic>;
      if (firstClass['presentRate'] != null) {
        avgAtt = (firstClass['presentRate'] as num).toDouble();
      }
    }

    return TeacherDashboardSummary(
      pendingReviews: assignments['pending'] as int? ?? 0,
      pendingLeaves: classTeacher['leaves']?['pendingCount'] as int? ?? 0,
      teachingScore: overall['score'] != null ? (overall['score'] as num).toDouble() : null,
      teachingScoreLabel: overall['label'] as String? ?? 'No data',
      avgAttendance: avgAtt,
    );
  }
}

class DashboardData {
  final Teacher? teacher;
  final List<TimetableSlot> todaySlots;
  final TimetableSlot? currentSlot;
  final TimetableSlot? nextUnmarkedSlot;
  final String teacherId;
  final String displayName;
  final int subjectCount;
  final int classroomCount;
  
  // New fields from backend summary
  final int pendingReviews;
  final double? teachingScore;
  final String teachingScoreLabel;
  final double? avgAttendance;
  final int pendingLeaves;
  /// Full /api/teacher-dashboard/summary payload (class pulse, leaves, performance, assignments...)
  final Map<String, dynamic> summaryRaw;

  DashboardData({
    this.teacher,
    required this.todaySlots,
    this.currentSlot,
    this.nextUnmarkedSlot,
    required this.teacherId,
    required this.displayName,
    required this.subjectCount,
    required this.classroomCount,
    required this.pendingReviews,
    this.teachingScore,
    required this.teachingScoreLabel,
    this.avgAttendance,
    required this.pendingLeaves,
    this.summaryRaw = const {},
  });

  factory DashboardData.empty(String displayName) {
    return DashboardData(
      todaySlots: [],
      teacherId: '',
      displayName: displayName,
      subjectCount: 0,
      classroomCount: 0,
      pendingReviews: 0,
      teachingScoreLabel: 'No data',
      pendingLeaves: 0,
    );
  }
}