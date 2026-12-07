import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/nav_item.dart';
import '../../core/role.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../screens/auth/landing_screen.dart';
import '../screens/shared/profile_screen.dart';
import '../screens/shared/menu_screen.dart';
import '../widgets/notification_bell.dart';
import '../services/notification_api.dart';
import '../services/push_service.dart'; // NEW: system tray push

import '../screens/master/master_dashboard.dart';
import '../screens/master/master_pages.dart';
import '../screens/master/master_reports_screens.dart';
import '../screens/master/master_student_stats_screen.dart';
import '../screens/master/master_approvals_screen.dart';
import '../screens/shared/campus_posts_manage_screen.dart';
import '../screens/master/master_people_screens.dart';
import '../screens/master/master_batches_screen.dart';
import '../screens/master/master_access_directors_screens.dart';
import '../screens/master/master_admins_screen.dart';
import '../screens/master/master_manuals_screen.dart';
import '../screens/master/master_curriculum_screens.dart';
import '../screens/director/director_dashboard.dart';
import '../screens/director/director_pages.dart';
import '../screens/teacher/teacher_dashboard.dart';
import '../screens/teacher/teacher_pages.dart';
import '../screens/teacher/teacher_leave.dart';
import '../screens/teacher/teacher_attendance_screen.dart';
import '../screens/teacher/teacher_subjects_screen.dart';
import '../screens/teacher/teacher_question_bank_screen.dart';
import '../screens/teacher/teacher_assessments_screen.dart';
import '../screens/teacher/teacher_hourly_attendance.dart';
import '../screens/teacher/teacher_periods_screen.dart';
import '../../data/dummy_data.dart' show TimetableSlot;
import '../screens/teacher/teacher_leave_screen.dart';
import '../screens/teacher/teacher_profile_screen.dart';
import '../screens/teacher/teacher_ethics_gate.dart';
import '../screens/teacher/teacher_materials_hub_screen.dart';
import '../screens/teacher/teacher_payroll_screen.dart';
import '../screens/teacher/teacher_hr_documents_screen.dart';
import '../screens/teacher/teacher_performance_screen.dart';
import '../screens/student/student_dashboard.dart';
import '../screens/student/student_pages.dart';
import '../screens/student/student_attendance.dart';
import '../screens/student/student_profile_fees_screens.dart';
import '../screens/shared/leave_screens.dart';
import '../screens/shared/notifications_screen.dart';
import '../screens/crm/crm_shell.dart';

class PortalShell extends StatefulWidget {
  final AppRole role;
  const PortalShell({super.key, required this.role});

  @override
  State<PortalShell> createState() => _PortalShellState();
}

class _PortalShellState extends State<PortalShell> {
  int bottomIndex = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // ----- New-notification banner -----
  bool _unreadReady = false;
  int _lastUnread = 0;

  @override
  void initState() {
    super.initState();
    NotificationCounter.instance.count.addListener(_onUnreadChanged);
    // Baseline = whatever is already unread at start-up, so old unread items
    // don't pop up as "new" the moment you log in.
    NotificationCounter.instance.refresh().whenComplete(() {
      _lastUnread = NotificationCounter.instance.count.value;
      _unreadReady = true;
    });

    // NEW: register this device for system push notifications. The shell only
    // exists after login, so the FCM token is saved under the right user.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final teacherId = context.read<AuthState>().teacherId ?? '';
      PushService.init(onTap: () {
        if (mounted) _openNotifications(context, teacherId);
      });
    });
  }

  @override
  void dispose() {
    NotificationCounter.instance.count.removeListener(_onUnreadChanged);
    super.dispose();
  }

  Future<void> _onUnreadChanged() async {
    final now = NotificationCounter.instance.count.value;
    final before = _lastUnread;
    _lastUnread = now;
    if (!_unreadReady || now <= before || !mounted) return;
    try {
      final list = await NotificationApi.getMine(limit: 1);
      if (list.isEmpty || !mounted) return;
      final n = list.first;
      final teacherId = context.read<AuthState>().teacherId ?? '';
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        behavior: SnackBarBehavior.floating,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${n['title'] ?? 'Notification'}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${n['message'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
        action: SnackBarAction(label: 'View', onPressed: () => _openNotifications(context, teacherId)),
      ));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();

    final teacherId = auth.teacherId ??
        auth.user?['teacherId']?.toString() ??
        '';

    // ----- Bottom items -----
    List<NavItem> bottomItems;
    switch (widget.role) {
      case AppRole.master:
        bottomItems = [
          NavItem('Dashboard', Icons.dashboard_rounded, (_) => const MasterDashboard()),
          // Replaces the removed "Reports" tab (was MasterPerformanceAnalytics).
          NavItem('Colleges', Icons.apartment_rounded, (_) => const MasterColleges()),
          NavItem('Approvals', Icons.fact_check_rounded, (_) => const MasterApprovalsScreen()),
          NavItem('Leaves', Icons.event_available_rounded, (_) => const LeaveApprovalsScreen()),
        ];
        break;
      case AppRole.director:
        bottomItems = [
          NavItem('Dashboard', Icons.dashboard_rounded, (_) => const DirectorDashboard()),
          NavItem('Teachers', Icons.school_rounded, (_) => const DirectorTeachers()),
          NavItem('Students', Icons.groups_rounded, (_) => const DirectorStudents()),
          NavItem('Leaves', Icons.event_note_rounded, (_) => const LeaveApprovalsScreen()),
        ];
        break;
      case AppRole.teacher:
        bottomItems = [
          NavItem('Dashboard', Icons.dashboard_rounded, (_) => const TeacherDashboard()),
          NavItem('Attendance', Icons.camera_alt_rounded, (_) => const TeacherPeriodsScreen()),
          NavItem('Subjects', Icons.menu_book_rounded, (_) => const TeacherSubjectsScreen()),
          NavItem('My Leave', Icons.event_available_rounded, (_) => const TeacherLeaveScreen()),
        ];
        break;
      case AppRole.student:
        bottomItems = [
          NavItem('Dashboard', Icons.dashboard_rounded, (_) => const StudentDashboard()),
          NavItem('Subjects', Icons.menu_book_rounded, (_) => const StudentSubjects()),
          NavItem('Assignments', Icons.assignment_rounded, (_) => const StudentAssignmentsScreen()),
          NavItem('Attendance', Icons.event_available_rounded, (_) => const StudentAttendance()),
        ];
        break;
    }

    // ----- Drawer groups -----
    List<NavGroup> drawerGroups;
    switch (widget.role) {
      case AppRole.master:
        drawerGroups = [
          NavGroup('Institutions', [
            NavItem('Colleges', Icons.apartment_rounded, (_) => const MasterColleges()),
            NavItem('Masters', Icons.shield_rounded, (_) => const MasterAdminsScreen()),
            NavItem('Directors', Icons.admin_panel_settings_rounded, (_) => const MasterDirectorsManageScreen()),
            NavItem('Teachers', Icons.badge_rounded, (_) => const MasterTeachersScreen()),
            NavItem('Students & Batches', Icons.groups_rounded, (_) => const MasterBatchesScreen()),
          ]),
          NavGroup('Curriculum', [
            NavItem('Course Builder', Icons.account_tree_rounded, (_) => const MasterCourseBuilderScreen()),
            NavItem('Question Bank & Assessment', Icons.quiz_rounded, (_) => const MasterQuestionBankScreen()),
            NavItem('Manuals', Icons.menu_book_outlined, (_) => const MasterManualsScreen()),
          ]),
          NavGroup('Insights', [
            NavItem('Student Statistics', Icons.groups_rounded, (_) => const MasterStudentStatsScreen()),
            NavItem('Staff Statistics', Icons.badge_rounded, (_) => const MasterStaffStatsScreen()),
            NavItem('Attendance Reports', Icons.event_available_rounded, (_) => const MasterAttendanceReportsScreen()),
            NavItem('Assessment Reports', Icons.quiz_rounded, (_) => const MasterAssessmentReportsScreen()),
            // ❌ Performance Analytics removed from navigation
          ]),
          NavGroup('Finance', [
            NavItem('Payroll Overview', Icons.payments_rounded, (_) => const MasterPayrollOverview()),
            NavItem('Revenue Reports', Icons.trending_up_rounded, (_) => const MasterRevenueReports()),
          ]),
          NavGroup('Records', [
            NavItem('Placement Reports', Icons.workspace_premium_rounded, (_) => const MasterPlacementReports()),
            NavItem('Newsletter & Placements', Icons.campaign_rounded, (_) => const CampusPostsManageScreen(isMaster: true)),
            NavItem('Document Management', Icons.folder_shared_rounded, (_) => const MasterDocuments()),
          ]),
          NavGroup('CRM', [
            NavItem('CRM Portal', Icons.support_agent_rounded, (_) => CrmLauncher(displayName: auth.user?['name']?.toString() ?? 'Master Admin')),
          ]),
          NavGroup('System', [
            NavItem('Approvals', Icons.fact_check_rounded, (_) => const MasterApprovalsScreen()),
            NavItem('Leave Approvals', Icons.event_available_rounded, (_) => const LeaveApprovalsScreen()),
            NavItem('Notifications', Icons.notifications_rounded, (_) => const MasterNotifications()),
            NavItem('Role Management', Icons.security_rounded, (_) => const MasterRoleManagement()),
          ]),
        ];
        break;
      case AppRole.director:
        drawerGroups = [
          NavGroup('Institution', [
            NavItem('Departments', Icons.account_tree_rounded, (_) => const DirectorDepartments()),
            NavItem('Subjects', Icons.menu_book_rounded, (_) => const DirectorSubjects()),
          ]),
          NavGroup('People', [
            NavItem('Teachers', Icons.school_rounded, (_) => const DirectorTeachers()),
            NavItem('Students', Icons.groups_rounded, (_) => const DirectorStudents()),
            NavItem('Leave Approvals', Icons.event_note_rounded, (_) => const LeaveApprovalsScreen()),
          ]),
          NavGroup('Academics', [
            NavItem('Study Materials', Icons.folder_open_rounded, (_) => const DirectorMaterials()),
            NavItem('Assessments', Icons.quiz_rounded, (_) => const DirectorAssessments()),
            NavItem('Assignment Review', Icons.assignment_turned_in_rounded, (_) => const DirectorAssignments()),
          ]),
          NavGroup('Monitoring', [
            NavItem('Staff Attendance', Icons.event_available_rounded, (_) => const DirectorAttendance()),
            NavItem('Payroll Approval', Icons.payments_rounded, (_) => const DirectorPayroll()),
            NavItem('Reports & Analytics', Icons.insights_rounded, (_) => const DirectorReports()),
          ]),
          NavGroup('Career', [
            NavItem('Placements', Icons.workspace_premium_rounded, (_) => const DirectorPlacements()),
            NavItem('Newsletter & Placements', Icons.campaign_rounded, (_) => const CampusPostsManageScreen(isMaster: false)),
          ]),
          NavGroup('Self', [
            NavItem('My Leave', Icons.event_available_rounded, (_) => const MyLeaveScreen()),
            NavItem('Fees', Icons.payments_rounded, (_) => const StudentFeesScreen()),
          ]),
          NavGroup('System', [
            NavItem('Notifications', Icons.notifications_rounded, (_) => const DirectorNotifications()),
          ]),
        ];
        break;
      case AppRole.teacher:
        drawerGroups = [
          NavGroup('Teaching', [
            NavItem('My Subjects', Icons.menu_book_rounded, (_) => const TeacherSubjectsScreen()),
            NavItem('Materials & Videos', Icons.video_library_rounded, (_) => const TeacherMaterialsHubScreen()),
            NavItem('Manuals', Icons.menu_book_outlined, (_) => const ManualsScreen()),
            NavItem('Question Bank', Icons.quiz_rounded, (_) => const TeacherQuestionBankScreen()),
            NavItem('Assessments', Icons.assignment_ind_rounded, (_) => const TeacherAssessmentsScreen()),
            NavItem('Assignment Evaluation', Icons.rate_review_rounded, (_) => const TeacherAssignmentsScreen()),
          ]),
          NavGroup('Students', [
            NavItem('Attendance', Icons.camera_alt_rounded, (_) => const TeacherPeriodsScreen()),
            NavItem('Student Performance', Icons.leaderboard_rounded, (_) => const TeacherPerformanceScreen()),
            NavItem('Remarks & Feedback', Icons.comment_rounded, (_) => TeacherRemarks(teacherId: teacherId)),
            NavItem('Student Leave Approvals', Icons.fact_check_rounded, (_) => const LeaveApprovalsScreen()),
          ]),
          NavGroup('Self', [
            NavItem('My Leave Requests', Icons.event_available_rounded, (_) => const TeacherLeaveScreen()),
            NavItem('My Payroll', Icons.account_balance_wallet_rounded, (_) => const TeacherPayrollScreen()),
            NavItem('HR Documents', Icons.folder_special_rounded, (_) => const TeacherHrDocumentsScreen()),
            NavItem('Profile & KYC', Icons.badge_rounded, (_) => const TeacherProfileScreen()),
            NavItem('Notifications', Icons.notifications_rounded, (_) => TeacherNotifications(teacherId: teacherId)),
          ]),
        ];
        break;
      case AppRole.student:
        drawerGroups = [
          NavGroup('Learning', [
            NavItem('My Subjects', Icons.menu_book_rounded, (_) => const StudentSubjects()),
            NavItem('Manuals', Icons.menu_book_outlined, (_) => const ManualsScreen()),
            NavItem('Video Tutorials', Icons.play_circle_rounded, (_) => const StudentVideos()),
            NavItem('Assessments', Icons.quiz_rounded, (_) => const StudentAssessmentsScreen()),
            NavItem('Assignments', Icons.assignment_rounded, (_) => const StudentAssignmentsScreen()),
          ]),
          NavGroup('Academics', [
            NavItem('Timetable', Icons.schedule_rounded, (_) => const StudentTimetableScreen()),
            NavItem('Marks & Progress', Icons.insights_rounded, (_) => const StudentProgress()),
            NavItem('Attendance', Icons.event_available_rounded, (_) => const StudentAttendance()),
            NavItem('Certificates', Icons.workspace_premium_rounded, (_) => const StudentCertificates()),
          ]),
          NavGroup('Career', [
            NavItem('Resume Builder', Icons.badge_rounded, (_) => const StudentResume()),
            NavItem('Internships', Icons.work_rounded, (_) => const StudentInternships()),
            NavItem('Placements', Icons.emoji_events_rounded, (_) => const StudentPlacements()),
            NavItem('Newsletter', Icons.article_rounded, (_) => const StudentNewsletter()),
          ]),
          NavGroup('Self', [
            NavItem('My Leave', Icons.event_available_rounded, (_) => const MyLeaveScreen()),
            NavItem('Notifications', Icons.notifications_rounded, (_) => const StudentNotifications()),
          ]),
        ];
        break;
    }

    final shell = Scaffold(
      key: _scaffoldKey, // <-- key for drawer control
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(bottomItems[bottomIndex].label),
        actions: [
          if (widget.role == AppRole.teacher || widget.role == AppRole.student || widget.role == AppRole.master)
            NotificationBell(onPressed: () => _openNotifications(context, teacherId))
          else
            IconButton(
              icon: const Icon(Icons.notifications_none_rounded),
              onPressed: () => _openNotifications(context, teacherId),
            ),
        ],
      ),
      body: SafeArea(
        child: Material(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: bottomItems[bottomIndex].builder(context),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(bottomItems),
      drawer: MenuScreen(role: widget.role, groups: drawerGroups),
    );

    // Teachers must accept the Code of Ethics first (same rule as the web portal).
    return widget.role == AppRole.teacher ? TeacherEthicsGate(child: shell) : shell;
  }

  Future<void> _openNotifications(BuildContext context, String teacherId) {
    Widget screen;
    switch (widget.role) {
      case AppRole.master:
        screen = const UserNotificationsScreen(role: 'master');
        break;
      case AppRole.director:
        screen = const DirectorNotifications();
        break;
      case AppRole.teacher:
        screen = TeacherNotifications(teacherId: teacherId);
        break;
      case AppRole.student:
        screen = const StudentNotifications();
        break;
    }
    final needsScaffold = widget.role == AppRole.teacher || widget.role == AppRole.student || widget.role == AppRole.master;
    return Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => needsScaffold
          ? Scaffold(appBar: AppBar(title: const Text('Notifications')), body: SafeArea(child: Material(color: Theme.of(context).scaffoldBackgroundColor, child: screen)))
          : screen,
    ));
  }

  Widget _buildBottomNav(List<NavItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        boxShadow: [BoxShadow(color: AppColors.ink950.withOpacity(0.06), blurRadius: 16, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (int i = 0; i < items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => bottomIndex = i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(items[i].icon,
                            size: 22,
                            color: i == bottomIndex ? AppTheme.adaptText(widget.role.color) : AppTheme.adaptText(AppColors.ink400)),
                        const SizedBox(height: 3),
                        Text(items[i].label,
                            style: AppTheme.body(
                              size: 10,
                              weight: i == bottomIndex ? FontWeight.w700 : FontWeight.w500,
                              color: i == bottomIndex ? AppTheme.adaptText(widget.role.color) : AppTheme.adaptText(AppColors.ink400),
                            )),
                      ],
                    ),
                  ),
                ),
              // "More" button opens the drawer using the scaffold key
              Expanded(
                child: InkWell(
                  onTap: () {
                    if (_scaffoldKey.currentState != null) {
                      _scaffoldKey.currentState!.openDrawer();
                    }
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.menu_rounded, size: 22, color: AppTheme.adaptText(AppColors.ink400)),
                      const SizedBox(height: 3),
                      Text('More', style: AppTheme.body(size: 10, color: AppColors.ink400)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}