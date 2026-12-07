import 'package:flutter/material.dart';
import '../../services/api_client.dart';
import '../../services/notification_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/row_card.dart';
import 'leave_screens.dart';
import '../teacher/teacher_leave_screen.dart';

/// Real notifications for teachers and students (leave requested, approved,
/// rejected, ...). Tap a leave notification to open the related leave screen.
class UserNotificationsScreen extends StatefulWidget {
  /// 'teacher' or 'student' — decides which leave screen a tap opens.
  final String role;
  const UserNotificationsScreen({super.key, required this.role});

  @override
  State<UserNotificationsScreen> createState() => _UserNotificationsScreenState();
}

class _UserNotificationsScreenState extends State<UserNotificationsScreen> {
  List<Map<String, dynamic>> _items = [];
  String _filter = 'All'; // master only: category chips
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final list = await NotificationApi.getMine();
      NotificationCounter.instance.refresh();
      if (!mounted) return;
      setState(() {
        _items = list;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load notifications';
        _loading = false;
      });
    }
  }

  String _when(dynamic raw) {
    try {
      final d = DateTime.parse(raw.toString()).toLocal();
      final diff = DateTime.now().difference(d);
      if (diff.inMinutes < 1) return 'Just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
      if (diff.inHours < 24) return '${diff.inHours} h ago';
      if (diff.inDays < 7) return '${diff.inDays} d ago';
      return '${d.day}/${d.month}/${d.year}';
    } catch (_) {
      return '';
    }
  }

  // Master view: group the raw notification types into a few readable categories.
  static const _categories = <String, List<String>>{
    'Absences': ['student_absent', 'teacher_absent'],
    'Classes': ['class_not_taken', 'period_change'],
    'Assessments': ['assessment_update'],
    'Assignments': ['assignment_update'],
    'Updates': ['student_update', 'teacher_update'],
    'Documents': ['student_document', 'teacher_document'],
    'Leave': ['leave_requested', 'leave_approved', 'leave_rejected', 'teacher_leave_requested'],
  };

  List<Map<String, dynamic>> get _visible {
    if (_filter == 'All') return _items;
    final types = _categories[_filter] ?? const [];
    return _items.where((n) => types.contains('${n['type']}')).toList();
  }

  IconData _icon(String type) {
    switch (type) {
      case 'leave_approved':
        return Icons.check_circle_rounded;
      case 'leave_rejected':
        return Icons.cancel_rounded;
      case 'leave_requested':
      case 'teacher_leave_requested':
        return Icons.event_note_rounded;
      case 'teacher_absent':
        return Icons.person_off_rounded;
      case 'student_absent':
        return Icons.event_busy_rounded;
      case 'period_change':
        return Icons.swap_horiz_rounded;
      case 'assessment_update':
        return Icons.quiz_rounded;
      case 'assignment_update':
        return Icons.assignment_turned_in_rounded;
      case 'class_not_taken':
        return Icons.timer_off_rounded;
      case 'student_update':
      case 'teacher_update':
        return Icons.edit_note_rounded;
      case 'student_document':
      case 'teacher_document':
        return Icons.upload_file_rounded;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  // "College · Branch · Department · Batch · Section · Year · Class" of the person behind the alert.
  String _ctx(Map<String, dynamic> n) => '${n['context'] ?? ''}'.trim();

  Future<void> _open(Map<String, dynamic> n) async {
    if (n['read'] != true) {
      setState(() => n['read'] = true);
      NotificationApi.markRead('${n['_id']}')
          .then((_) => NotificationCounter.instance.refresh())
          .catchError((_) {});
    }
    final refType = n['refType'];
    if (refType != 'leave' && refType != 'teacher-leave') {
      // Attendance / period-change alerts: show the full message (it can name
      // several students), there is no separate screen to open.
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${n['title'] ?? 'Notification'}'),
          content: Text(
            '${n['message'] ?? ''}'
            '${_ctx(n).isEmpty ? '' : '\n\nFrom: ${_ctx(n)}'}'
            '\n\n${_when(n['createdAt'])}',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );
      return;
    }
    late final Widget body;
    late final String title;
    if (refType == 'teacher-leave') {
      // Teacher's own leave request: master/director decide it, the teacher follows it.
      final approver = widget.role == 'master' || widget.role == 'director';
      body = approver ? const LeaveApprovalsScreen() : const TeacherLeaveScreen();
      title = approver ? 'Leave Approvals' : 'My Leave';
    } else {
      body = widget.role == 'teacher' ? const LeaveApprovalsScreen() : const MyLeaveScreen();
      title = widget.role == 'teacher' ? 'Student Leave Approvals' : 'My Leave';
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(child: Material(color: AppTheme.adapt(AppColors.surface50), child: body)),
      ),
    ));
    if (mounted) _load(silent: true);
  }

  Future<void> _markAll() async {
    try {
      await NotificationApi.markAllRead();
      NotificationCounter.instance.refresh();
      if (!mounted) return;
      setState(() {
        for (final n in _items) {
          n['read'] = true;
        }
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final unread = _items.where((n) => n['read'] != true).length;

    return Material(
      color: Colors.transparent,
      child: RefreshIndicator(
        onRefresh: () => _load(silent: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (widget.role == 'master')
              const SizedBox(height: 4)
            else
              const PageHeader(eyebrow: 'Self', title: 'Notifications'),
            if (widget.role == 'master' && _items.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  children: [
                    for (final c in ['All', ..._categories.keys])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(c),
                          selected: _filter == c,
                          onSelected: (_) => setState(() => _filter = c),
                        ),
                      ),
                  ],
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.signalRed)),
                  const SizedBox(height: 12),
                  AppButton(label: 'Try again', small: true, onPressed: _load),
                ]),
              )
            else if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('No notifications yet.', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
              )
            else ...[
              if (unread > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: TextButton(onPressed: _markAll, child: Text('Mark all read ($unread)')),
                  ),
                ),
              if (_visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text('Nothing in this category.', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                ),
              for (final n in _visible)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(kRadiusLg),
                    onTap: () => _open(n),
                    child: RowCard(
                      title: '${n['title'] ?? 'Notification'}',
                      subtitle: '${n['message'] ?? ''}'
                          '${_ctx(n).isEmpty ? '' : '\n${_ctx(n)}'}'
                          '\n${_when(n['createdAt'])}',
                      useAvatar: false,
                      leadingIcon: _icon('${n['type']}'),
                      trailing: n['read'] == true ? null : const AppBadge('New', tone: AppColors.gold600),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}