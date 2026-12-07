import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../models/college_model.dart';
import '../../models/teacher_model.dart';
import '../../models/student_model.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/list_page.dart';
import '../../widgets/row_card.dart';
import 'create_teacher_screen.dart';

// ─── PAGES WITH NO BACKEND YET (keep dummy) ──────────────────
import '../../data/dummy_data.dart' as dummy;

// =========================================================================
// DIRECTOR – DEPARTMENTS (dummy, counts not available)
// =========================================================================
class DirectorDepartments extends StatelessWidget {
  const DirectorDepartments({super.key});

  @override
  Widget build(BuildContext context) {
    final depts = [
      ('Aerospace Engineering', '420 students', '24 staff'),
      ('Computer Science', '380 students', '21 staff'),
      ('Mechanical Engineering', '260 students', '18 staff'),
      ('Arts & Humanities', '180 students', '12 staff'),
    ];
    return AppListPage<(String, String, String)>(
      eyebrow: 'Institution',
      title: 'Departments',
      description: 'Manage departments, semesters and batches.',
      items: depts,
      searchKey: (d) => d.$1,
      addLabel: 'Add Department',
      onAdd: () => toast(context, 'Add Department – demo action'),
      itemBuilder: (ctx, d) => RowCard(
        title: d.$1,
        subtitle: '${d.$2} · ${d.$3}',
        useAvatar: false,
        leadingIcon: Icons.account_tree_outlined,
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – SUBJECTS (dummy)
// =========================================================================
class DirectorSubjects extends StatelessWidget {
  const DirectorSubjects({super.key});

  @override
  Widget build(BuildContext context) {
    return AppListPage<dummy.Subject>(
      eyebrow: 'Academics',
      title: 'Subjects',
      description: 'Subjects, teachers and unit allocation.',
      stats: [
        StatTile(label: 'Subjects', value: '${dummy.subjects.length}'),
        const StatTile(label: 'Avg. Units', value: '5.5'),
      ],
      items: dummy.subjects,
      searchKey: (s) => s.name,
      addLabel: 'Add Subject',
      onAdd: () => toast(context, 'Add Subject – demo action'),
      itemBuilder: (ctx, s) => RowCard(
        title: s.name,
        subtitle: '${s.code} · ${s.teacher}',
        useAvatar: false,
        leadingIcon: Icons.menu_book_outlined,
        trailing: AppBadge('${s.units} units', tone: AppColors.gold600),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – TEACHERS (real)
// =========================================================================
class DirectorTeachers extends StatefulWidget {
  const DirectorTeachers({super.key});

  @override
  State<DirectorTeachers> createState() => _DirectorTeachersState();
}

class _DirectorTeachersState extends State<DirectorTeachers> {
  List<Teacher> teachers = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchTeachers();
  }

  Future<void> _fetchTeachers() async {
    try {
      final data = await ApiService.getTeachers();
      setState(() {
        teachers = data;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching teachers: $e');
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final onLeave = teachers.where((t) => t.status == 'On Leave').length;

    return AppListPage<Teacher>(
      eyebrow: 'People',
      title: 'Teachers',
      description: 'All teaching staff at your institution.',
      stats: [
        StatTile(label: 'Total', value: '${teachers.length}'),
        StatTile(label: 'On Leave', value: '$onLeave'),
      ],
      items: teachers,
      searchKey: (t) => t.name,
      addLabel: 'Add Teacher',
      onAdd: () async {
        final created = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const CreateTeacherScreen()),
        );
        if (created == true) {
          _fetchTeachers();
        }
      },
      itemBuilder: (ctx, t) => RowCard(
        title: t.name,
        subtitle: '${t.dept} · ${t.subject}',
        trailing: AppBadge(t.status),
        onTap: () => toast(ctx, 'Opening ${t.name} — demo detail view'),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – STUDENTS (real)
// =========================================================================
class DirectorStudents extends StatefulWidget {
  const DirectorStudents({super.key});

  @override
  State<DirectorStudents> createState() => _DirectorStudentsState();
}

class _DirectorStudentsState extends State<DirectorStudents> {
  List<Student> students = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchStudents();
  }

  Future<void> _fetchStudents() async {
    try {
      final data = await ApiService.getStudents();
      setState(() {
        students = data;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching students: $e');
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final atRisk = students.where((s) => s.status == 'At Risk').length;

    return AppListPage<Student>(
      eyebrow: 'People',
      title: 'Students',
      description: 'All students at your institution.',
      stats: [
        StatTile(label: 'Total', value: '${students.length}'),
        StatTile(
          label: 'At Risk',
          value: '$atRisk',
          valueColor: AppColors.signalRed,
        ),
      ],
      items: students,
      searchKey: (s) => s.name,
      itemBuilder: (ctx, s) => RowCard(
        title: s.name,
        subtitle: '${s.roll} · ${s.dept}',
        trailing: AppBadge(s.status),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – MATERIALS (dummy)
// =========================================================================
class DirectorMaterials extends StatelessWidget {
  const DirectorMaterials({super.key});

  @override
  Widget build(BuildContext context) {
    return AppListPage<dummy.Unit>(
      eyebrow: 'Academics',
      title: 'Study Materials',
      description: 'Review unit-wise material uploads across subjects.',
      items: dummy.units,
      searchKey: (u) => u.title,
      itemBuilder: (ctx, u) => RowCard(
        title: u.title,
        subtitle: '${u.videoMins} min video · PDF notes',
        useAvatar: false,
        leadingIcon: Icons.play_circle_outline,
        trailing: AppBadge(u.status),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – ASSESSMENTS (real)
// =========================================================================
class DirectorAssessments extends StatefulWidget {
  const DirectorAssessments({super.key});

  @override
  State<DirectorAssessments> createState() => _DirectorAssessmentsState();
}

class _DirectorAssessmentsState extends State<DirectorAssessments> {
  List<Map<String, dynamic>> assessments = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchAssessments();
  }

  Future<void> _fetchAssessments() async {
    try {
      final data = await ApiService.getAssessments();
      setState(() {
        assessments = data;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching assessments: $e');
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return AppListPage<Map<String, dynamic>>(
      eyebrow: 'Academics',
      title: 'Assessments',
      description: 'Assessment performance across the institution.',
      items: assessments,
      searchKey: (a) => a['title']?.toString() ?? '',
      itemBuilder: (ctx, a) => RowCard(
        title: a['title'] ?? 'Untitled',
        subtitle: '${a['type'] ?? 'Unknown type'} · ${a['questionCount'] ?? 0} questions',
        useAvatar: false,
        leadingIcon: Icons.quiz_outlined,
        trailing: AppBadge(
          '${a['passPercent'] ?? 0}%',
          tone: (a['passPercent'] ?? 0) >= 70 ? AppColors.signalGreen : AppColors.signalAmber,
        ),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – ASSIGNMENTS (dummy)
// =========================================================================
class DirectorAssignments extends StatelessWidget {
  const DirectorAssignments({super.key});

  @override
  Widget build(BuildContext context) {
    return AppListPage<dummy.Assignment>(
      eyebrow: 'Academics',
      title: 'Assignment Review',
      description: 'Institution-wide assignment approval status.',
      items: dummy.assignments,
      searchKey: (a) => a.student,
      itemBuilder: (ctx, a) => RowCard(
        title: a.student,
        subtitle: a.title,
        trailing: AppBadge(a.status),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – ATTENDANCE (real, uses collegeId from AuthState)
// =========================================================================
class DirectorAttendance extends StatefulWidget {
  const DirectorAttendance({super.key});

  @override
  State<DirectorAttendance> createState() => _DirectorAttendanceState();
}

class _DirectorAttendanceState extends State<DirectorAttendance> {
  List<Map<String, dynamic>> attendanceRows = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchAttendance();
  }

  Future<void> _fetchAttendance() async {
    try {
      final auth = context.read<AuthState>();
      final collegeIds = auth.collegeIds;
      if (collegeIds.isEmpty) {
        setState(() {
          attendanceRows = [];
          isLoading = false;
        });
        return;
      }
      final collegeId = collegeIds.first;

      // 1. Fetch teachers for this college
      final teachers = await ApiService.getTeachers(collegeId: collegeId);
      final teacherIds = teachers.map((t) => t.id).toList();

      if (teacherIds.isEmpty) {
        setState(() {
          attendanceRows = [];
          isLoading = false;
        });
        return;
      }

      // 2. Get attendance summary for all teachers
      final summary = await ApiService.getTeacherAttendanceSummary(teacherIds.cast<String>());

      // 3. Build rows
      final rows = teachers.map((t) {
        final data = summary[t.id] as Map<String, dynamic>? ?? {};
        return {
          'name': t.name,
          'todayStatus': data['todayStatus'] ?? 'Not Marked',
          'monthPct': data['monthPct'] ?? 0,
          'dept': t.dept,
        };
      }).toList();

      setState(() {
        attendanceRows = rows;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching attendance: $e');
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final marked = attendanceRows.where((r) => r['todayStatus'] != 'Not Marked').length;

    return AppListPage<Map<String, dynamic>>(
      eyebrow: 'Monitoring',
      title: 'Staff Attendance',
      description: 'Today\'s attendance status and month % for all teachers.',
      stats: [
        StatTile(label: 'Marked', value: '$marked/${attendanceRows.length}'),
        StatTile(
          label: 'Not Marked',
          value: '${attendanceRows.length - marked}',
          valueColor: AppColors.signalRed,
        ),
      ],
      items: attendanceRows,
      searchKey: (r) => r['name'] ?? '',
      itemBuilder: (ctx, r) => RowCard(
        title: r['name'] ?? 'Unknown',
        subtitle: '${r['dept'] ?? ''} · Month: ${r['monthPct']}%',
        trailing: AppBadge(
          r['todayStatus'] ?? 'Not Marked',
          tone: r['todayStatus'] == 'Present'
              ? AppColors.signalGreen
              : r['todayStatus'] == 'Absent'
                  ? AppColors.signalRed
                  : AppColors.ink400,
        ),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – LEAVES (real)
// =========================================================================
class DirectorLeaves extends StatefulWidget {
  const DirectorLeaves({super.key});

  @override
  State<DirectorLeaves> createState() => _DirectorLeavesState();
}

class _DirectorLeavesState extends State<DirectorLeaves> {
  List<Map<String, dynamic>> pendingLeaves = [];
  bool isLoading = true;
  bool isSubmitting = false;
  String? collegeId;

  @override
  void initState() {
    super.initState();
    _fetchPendingLeaves();
  }

  Future<void> _fetchPendingLeaves() async {
    setState(() => isLoading = true);
    try {
      final auth = context.read<AuthState>();
      final ids = auth.collegeIds;
      if (ids.isEmpty) {
        setState(() {
          pendingLeaves = [];
          isLoading = false;
        });
        return;
      }
      collegeId = ids.first;

      // 1. Get teachers for this college
      final teachers = await ApiService.getTeachers(collegeId: collegeId);
      final List<Map<String, dynamic>> leaves = [];

      // 2. Fetch leave types once
      final types = await ApiService.getLeaveTypes(collegeId!);
      final typeMap = {for (var t in types) t['_id']: t['label']};

      // 3. For each teacher, fetch their leave record
      for (final teacher in teachers) {
        final record = await ApiService.getTeacherLeaveRecord(teacher.id);
        if (record != null && record['leaveRequests'] is List) {
          final requests = record['leaveRequests'] as List;
          for (final req in requests) {
            if (req['status'] == 'pending') {
              leaves.add({
                'teacherId': teacher.id,
                'teacherName': teacher.name,
                'requestId': req['_id'],
                'leaveType': typeMap[req['leaveTypeId']] ?? req['leaveTypeId'],
                'fromDate': req['fromDate'],
                'toDate': req['toDate'],
                'reason': req['reason'] ?? '',
                'days': req['days'] ?? 0,
              });
            }
          }
        }
      }

      setState(() {
        pendingLeaves = leaves;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching pending leaves: $e');
      setState(() => isLoading = false);
    }
  }

  Future<void> _decideLeave(String teacherId, String requestId, bool approve) async {
    setState(() => isSubmitting = true);
    final success = await ApiService.decideTeacherLeaveRequest(
      teacherId: teacherId,
      requestId: requestId,
      approve: approve,
    );
    setState(() => isSubmitting = false);

    if (success) {
      toast(context, approve ? 'Leave approved' : 'Leave rejected');
      _fetchPendingLeaves();
    } else {
      toast(context, 'Failed to update leave', success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (pendingLeaves.isEmpty) {
      return ListView(
        children: [
          const PageHeader(
            eyebrow: 'People',
            title: 'Leave Approvals',
            description: 'Approve or reject staff leave requests.',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: AppCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'No pending leave requests',
                    style: AppTheme.body(size: 14, color: AppColors.ink500),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageHeader(
          eyebrow: 'People',
          title: 'Leave Approvals',
          description: 'Approve or reject staff leave requests.',
        ),
        ...pendingLeaves.map((l) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppAvatar(l['teacherName'], size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l['teacherName'],
                                  style: AppTheme.body(
                                      size: 13,
                                      weight: FontWeight.w600,
                                      color: AppColors.ink900)),
                              const SizedBox(height: 2),
                              Text(
                                '${l['leaveType']} · ${l['days']} day(s)',
                                style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                              ),
                              Text(
                                '${l['fromDate']} → ${l['toDate']}',
                                style: AppTheme.body(size: 11, color: AppColors.ink400),
                              ),
                              if (l['reason'] != null && l['reason'].isNotEmpty)
                                Text(
                                  'Reason: ${l['reason']}',
                                  style: AppTheme.body(size: 11, color: AppColors.ink500),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AppButton(
                          label: 'Reject',
                          small: true,
                          variant: AppBtnVariant.secondary,
                          onPressed: isSubmitting
                              ? null
                              : () => _decideLeave(
                                    l['teacherId'],
                                    l['requestId'],
                                    false,
                                  ),
                        ),
                        const SizedBox(width: 8),
                        AppButton(
                          label: 'Approve',
                          small: true,
                          onPressed: isSubmitting
                              ? null
                              : () => _decideLeave(
                                    l['teacherId'],
                                    l['requestId'],
                                    true,
                                  ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}

// =========================================================================
// DIRECTOR – PAYROLL (real)
// =========================================================================
class DirectorPayroll extends StatefulWidget {
  const DirectorPayroll({super.key});

  @override
  State<DirectorPayroll> createState() => _DirectorPayrollState();
}

class _DirectorPayrollState extends State<DirectorPayroll> {
  List<Map<String, dynamic>> payrollRows = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchPayroll();
  }

  Future<void> _fetchPayroll() async {
    try {
      final auth = context.read<AuthState>();
      final ids = auth.collegeIds;
      if (ids.isEmpty) {
        setState(() {
          payrollRows = [];
          isLoading = false;
        });
        return;
      }
      final collegeId = ids.first;

      final teachers = await ApiService.getTeachers(collegeId: collegeId);
      final List<Map<String, dynamic>> rows = [];

      for (final teacher in teachers) {
        final history = await ApiService.getTeacherPayrollHistory(teacher.id);
        if (history.isNotEmpty) {
          final latest = history.first;
          rows.add({
            'name': teacher.name,
            'dept': teacher.dept,
            'month': latest['month'] ?? 'N/A',
            'netPay': latest['netPay'] ?? 0,
            'status': latest['paymentStatus'] ?? 'Unknown',
          });
        } else {
          rows.add({
            'name': teacher.name,
            'dept': teacher.dept,
            'month': 'No payroll',
            'netPay': 0,
            'status': 'Not Processed',
          });
        }
      }

      setState(() {
        payrollRows = rows;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching payroll: $e');
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return AppListPage<Map<String, dynamic>>(
      eyebrow: 'Finance',
      title: 'Payroll Overview',
      description: 'Most recent payroll status for each teacher.',
      items: payrollRows,
      searchKey: (p) => p['name'] ?? '',
      itemBuilder: (ctx, p) => RowCard(
        title: p['name'] ?? 'Unknown',
        subtitle: '${p['dept'] ?? ''} · ${p['month']}',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (p['netPay'] > 0)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '₹${p['netPay']}',
                  style: AppTheme.body(size: 12, weight: FontWeight.w600),
                ),
              ),
            AppBadge(
              p['status'] == 'Paid' ? 'Paid' : p['status'],
              tone: p['status'] == 'Paid'
                  ? AppColors.signalGreen
                  : p['status'] == 'Not Processed'
                      ? AppColors.ink400
                      : AppColors.signalAmber,
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – REPORTS (dummy)
// =========================================================================
class DirectorReports extends StatelessWidget {
  const DirectorReports({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageHeader(eyebrow: 'Insights', title: 'Reports & Analytics'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: const [
              StatTile(label: 'Avg. Attendance', value: '92%'),
              StatTile(label: 'Avg. CGPA', value: '7.9'),
              StatTile(label: 'Pass Rate', value: '86%', valueColor: AppColors.signalGreen),
              StatTile(label: 'Placements', value: '312'),
            ],
          ),
        ),
      ],
    );
  }
}

// =========================================================================
// DIRECTOR – PLACEMENTS (dummy)
// =========================================================================
class DirectorPlacements extends StatelessWidget {
  const DirectorPlacements({super.key});

  @override
  Widget build(BuildContext context) {
    return AppListPage<dummy.Placement>(
      eyebrow: 'Career',
      title: 'Placement Management',
      description: 'Track placements and manage certificate uploads.',
      items: dummy.placements,
      searchKey: (p) => p.student,
      addLabel: 'Add Placement',
      onAdd: () => toast(context, 'Add Placement – demo action'),
      itemBuilder: (ctx, p) => RowCard(
        title: p.student,
        subtitle: '${p.company} · ${p.package}',
        trailing: AppBadge(p.status),
      ),
    );
  }
}

// =========================================================================
// DIRECTOR – NOTIFICATIONS (real security alerts)
// =========================================================================
class DirectorNotifications extends StatefulWidget {
  const DirectorNotifications({super.key});

  @override
  State<DirectorNotifications> createState() => _DirectorNotificationsState();
}

class _DirectorNotificationsState extends State<DirectorNotifications> {
  List<Map<String, dynamic>> alerts = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchAlerts();
  }

  Future<void> _fetchAlerts() async {
    try {
      final data = await ApiService.getSecurityAlerts(limit: 20);
      setState(() {
        alerts = data;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching alerts: $e');
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (alerts.isEmpty) {
      return ListView(
        children: [
          const PageHeader(
            eyebrow: 'System',
            title: 'Notifications',
            description: 'Security alerts and system events.',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: AppCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'No security alerts',
                    style: AppTheme.body(size: 14, color: AppColors.ink500),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageHeader(
          eyebrow: 'System',
          title: 'Notifications',
          description: 'Security alerts and system events.',
        ),
        ...alerts.map((alert) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: RowCard(
                title: alert['message'] ?? 'Security alert',
                subtitle: alert['timestamp'] != null
                    ? _formatTimestamp(alert['timestamp'])
                    : '',
                useAvatar: false,
                leadingIcon: Icons.security_rounded,
                trailing: AppBadge(
                  alert['type'] ?? 'Info',
                  tone: alert['type'] == 'Critical'
                      ? AppColors.signalRed
                      : AppColors.signalBlue,
                ),
              ),
            )),
      ],
    );
  }

  String _formatTimestamp(dynamic ts) {
    if (ts == null) return '';
    try {
      final date = DateTime.parse(ts.toString());
      return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return ts.toString();
    }
  }
}

// =========================================================================


// =========================================================================
// HELPER: Toast
// =========================================================================
void toast(BuildContext context, String msg, {bool success = true}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: success ? Colors.green : Colors.red,
      duration: const Duration(seconds: 2),
    ),
  );
}