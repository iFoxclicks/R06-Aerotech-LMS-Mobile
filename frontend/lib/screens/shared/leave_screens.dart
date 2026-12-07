import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/student/flutter__async_screen.dart';
import '../../services/leave_request_api.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';

const _leaveTypes = ['Casual Leave', 'Sick Leave', 'On Duty', 'Compensatory Off', 'Other'];

String _fmtDate(dynamic raw) {
  if (raw == null) return '';
  try {
    final d = DateTime.parse(raw.toString()).toLocal();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  } catch (_) {
    return raw.toString();
  }
}

Color _statusTone(String status) {
  switch (status) {
    case 'approved':
      return AppColors.signalGreen;
    case 'rejected':
      return AppColors.signalRed;
    default:
      return AppColors.signalAmber;
  }
}

// ──────────────────────────────────────────────────────────────
// MY LEAVE — apply + see own history. Used by student, teacher,
// and director roles alike; who approves it is resolved server-side.
// ──────────────────────────────────────────────────────────────
class MyLeaveScreen extends StatefulWidget {
  const MyLeaveScreen({super.key});

  @override
  State<MyLeaveScreen> createState() => _MyLeaveScreenState();
}

class _MyLeaveScreenState extends State<MyLeaveScreen> {
  final _reloadKey = GlobalKey<_AsyncReloaderState>();

  @override
  Widget build(BuildContext context) {
    return _AsyncReloader(
      key: _reloadKey,
      loader: () => LeaveRequestApi.getMine(),
      builder: (ctx, requests, reload) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PageHeader(
              eyebrow: 'Self',
              title: 'My Leave Requests',
              description: 'Apply for leave. It goes automatically to the right person to approve.',
              action: AppButton(
                label: 'Apply',
                small: true,
                icon: Icons.add_rounded,
                onPressed: () async {
                  final applied = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(builder: (_) => const _ApplyLeaveScreen()),
                  );
                  if (applied == true) reload();
                },
              ),
            ),
            if (requests.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: EmptyState(
                  icon: Icons.event_available_outlined,
                  title: 'No leave requests yet',
                  subtitle: 'Tap Apply to submit your first request.',
                ),
              )
            else
              ...requests.map((r) => Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  r['leaveType'] as String? ?? 'Leave',
                                  style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900),
                                ),
                              ),
                              AppBadge(
                                (r['status'] as String? ?? 'pending').toUpperCase(),
                                tone: _statusTone(r['status'] as String? ?? 'pending'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_fmtDate(r['fromDate'])} – ${_fmtDate(r['toDate'])}',
                            style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            r['reason'] as String? ?? '',
                            style: AppTheme.body(size: 12, color: AppColors.ink700),
                          ),
                          if (r['decisionNote'] != null && (r['decisionNote'] as String).isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Note: ${r['decisionNote']}',
                              style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }
}

class _ApplyLeaveScreen extends StatefulWidget {
  const _ApplyLeaveScreen();

  @override
  State<_ApplyLeaveScreen> createState() => _ApplyLeaveScreenState();
}

class _ApplyLeaveScreenState extends State<_ApplyLeaveScreen> {
  String type = _leaveTypes.first;
  DateTime? fromDate;
  DateTime? toDate;
  final reasonCtrl = TextEditingController();
  bool submitting = false;

  bool get isStudent => context.read<AuthState>().role == 'student';
  bool get isTeacher => context.read<AuthState>().role == 'teacher';

  List<Map<String, dynamic>>? myTeachers; // null while loading, [] if none found
  String? selectedTeacherUserId;
  bool teachersLoadFailed = false;

  List<Map<String, dynamic>>? myDirectors; // null while loading, [] if none found
  String? selectedDirectorUserId;
  bool directorsLoadFailed = false;

  @override
  void initState() {
    super.initState();
    if (isStudent) _loadTeachers();
    if (isTeacher) _loadDirectors();
  }

  Future<void> _loadTeachers() async {
    try {
      final teachers = await LeaveRequestApi.getMyTeachers();
      if (!mounted) return;
      setState(() {
        myTeachers = teachers;
        if (teachers.length == 1) selectedTeacherUserId = teachers.first['userId'] as String?;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => teachersLoadFailed = true);
    }
  }

  Future<void> _loadDirectors() async {
    try {
      final directors = await LeaveRequestApi.getMyDirectors();
      if (!mounted) return;
      setState(() {
        myDirectors = directors;
        if (directors.length == 1) selectedDirectorUserId = directors.first['userId'] as String?;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => directorsLoadFailed = true);
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? (fromDate ?? now) : (toDate ?? fromDate ?? now),
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        fromDate = picked;
        if (toDate != null && toDate!.isBefore(picked)) toDate = picked;
      } else {
        toDate = picked;
      }
    });
  }

  Future<void> _submit() async {
    if (fromDate == null || toDate == null) {
      toast(context, 'Please pick both dates', success: false);
      return;
    }
    if (reasonCtrl.text.trim().isEmpty) {
      toast(context, 'Please add a reason', success: false);
      return;
    }
    if (isStudent && selectedTeacherUserId == null) {
      toast(context, 'Please select which teacher should approve this', success: false);
      return;
    }
    if (isTeacher && selectedDirectorUserId == null) {
      toast(context, 'Please select which director should approve this', success: false);
      return;
    }

    setState(() => submitting = true);
    try {
      await LeaveRequestApi.apply(
        leaveType: type,
        fromDate: fromDate!,
        toDate: toDate!,
        reason: reasonCtrl.text.trim(),
        teacherUserId: isStudent ? selectedTeacherUserId : null,
        directorUserId: isTeacher ? selectedDirectorUserId : null,
      );
      if (!mounted) return;
      toast(context, 'Leave request submitted');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      // 422 here means the approval hierarchy isn't set up yet (e.g. no
      // class teacher assigned) — e.message is already a readable reason.
      if (!mounted) return;
      toast(context, e.message, success: false);
    } catch (e) {
      if (!mounted) return;
      toast(context, 'Could not submit request. Please try again.', success: false);
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Apply for Leave')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _label('Leave Type'),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppTheme.adapt(AppColors.surface0),
              borderRadius: BorderRadius.circular(kRadiusMd),
              border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: type,
                isExpanded: true,
                icon: const Icon(Icons.expand_more_rounded, color: AppColors.ink500),
                style: AppTheme.body(size: 13, color: AppColors.ink900),
                items: _leaveTypes.map((o) => DropdownMenuItem(value: o, child: Text(o))).toList(),
                onChanged: (v) => setState(() => type = v!),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (isStudent) ...[
            _label('Approving Teacher'),
            const SizedBox(height: 6),
            _buildTeacherPicker(),
            const SizedBox(height: 16),
          ],
          if (isTeacher) ...[
            _label('Approving Director'),
            const SizedBox(height: 6),
            _buildDirectorPicker(),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('From'),
                    const SizedBox(height: 6),
                    _dateField(fromDate, () => _pickDate(isFrom: true)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('To'),
                    const SizedBox(height: 6),
                    _dateField(toDate, () => _pickDate(isFrom: false)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _label('Reason'),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: AppTheme.adapt(AppColors.surface0),
              borderRadius: BorderRadius.circular(kRadiusMd),
              border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
            ),
            child: TextField(
              controller: reasonCtrl,
              maxLines: 3,
              style: AppTheme.body(size: 13.5, color: AppColors.ink900),
              decoration: InputDecoration(
                hintText: 'Briefly describe the reason',
                hintStyle: AppTheme.body(size: 13, color: AppColors.ink400),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
          ),
          const SizedBox(height: 22),
          AppButton(
            label: submitting ? 'Submitting...' : 'Submit Request',
            fullWidth: true,
            icon: Icons.send_rounded,
            onPressed: submitting ? null : _submit,
          ),
        ],
      ),
    );
  }

  Widget _label(String t) => Text(t, style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink700));

  Widget _buildTeacherPicker() {
    if (teachersLoadFailed) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.signalRed),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Could not load your teachers.', style: AppTheme.body(size: 12.5, color: AppColors.ink700)),
            ),
            TextButton(
              onPressed: () {
                setState(() => teachersLoadFailed = false);
                _loadTeachers();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (myTeachers == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: const Center(child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    if (myTeachers!.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Text(
          'No teachers are linked to your class yet. Please contact your college office.',
          style: AppTheme.body(size: 12.5, color: AppColors.ink500),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        borderRadius: BorderRadius.circular(kRadiusMd),
        border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selectedTeacherUserId,
          isExpanded: true,
          hint: Text('Select a teacher', style: AppTheme.body(size: 13, color: AppColors.ink400)),
          icon: const Icon(Icons.expand_more_rounded, color: AppColors.ink500),
          style: AppTheme.body(size: 13, color: AppColors.ink900),
          items: myTeachers!.map((t) {
            final subjects = (t['subjects'] as List?)?.join(', ') ?? '';
            final label = t['name'] ?? t['employeeId'] ?? 'Teacher';
            return DropdownMenuItem<String>(
              value: t['userId'] as String,
              child: Text(subjects.isNotEmpty ? '$label — $subjects' : '$label'),
            );
          }).toList(),
          onChanged: (v) => setState(() => selectedTeacherUserId = v),
        ),
      ),
    );
  }

  Widget _buildDirectorPicker() {
    if (directorsLoadFailed) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.signalRed),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Could not load your directors.', style: AppTheme.body(size: 12.5, color: AppColors.ink700)),
            ),
            TextButton(
              onPressed: () {
                setState(() => directorsLoadFailed = false);
                _loadDirectors();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (myDirectors == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: const Center(child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    if (myDirectors!.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Text(
          'No directors are assigned to your college yet. Please contact your college office.',
          style: AppTheme.body(size: 12.5, color: AppColors.ink500),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        borderRadius: BorderRadius.circular(kRadiusMd),
        border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selectedDirectorUserId,
          isExpanded: true,
          hint: Text('Select a director', style: AppTheme.body(size: 13, color: AppColors.ink400)),
          icon: const Icon(Icons.expand_more_rounded, color: AppColors.ink500),
          style: AppTheme.body(size: 13, color: AppColors.ink900),
          items: myDirectors!.map((d) {
            final label = d['name'] ?? d['email'] ?? 'Director';
            return DropdownMenuItem<String>(
              value: d['userId'] as String,
              child: Text('$label'),
            );
          }).toList(),
          onChanged: (v) => setState(() => selectedDirectorUserId = v),
        ),
      ),
    );
  }

  Widget _dateField(DateTime? value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(kRadiusMd),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.adapt(AppColors.surface0),
          borderRadius: BorderRadius.circular(kRadiusMd),
          border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                value != null ? _fmtDate(value.toIso8601String()) : 'Select date',
                style: AppTheme.body(size: 13, color: value != null ? AppColors.ink900 : AppColors.ink400),
              ),
            ),
            Icon(Icons.calendar_today_rounded, size: 15, color: AppTheme.adaptText(AppColors.ink400)),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// LEAVE APPROVALS — inbox for whoever approves: teacher (approving
// students), director (approving teachers), master (approving directors).
// ──────────────────────────────────────────────────────────────
class LeaveApprovalsScreen extends StatefulWidget {
  const LeaveApprovalsScreen({super.key});

  @override
  State<LeaveApprovalsScreen> createState() => _LeaveApprovalsScreenState();
}

class _LeaveApprovalsScreenState extends State<LeaveApprovalsScreen> {
  @override
  Widget build(BuildContext context) {
    return _AsyncReloader(
      loader: () {
        final role = context.read<AuthState>().role;
        // Master / director approve teacher leave via /api/teacher-leave;
        // teachers approve student leave via /api/leave-requests.
        return (role == 'master' || role == 'director')
            ? LeaveRequestApi.getTeacherLeaveInbox()
            : LeaveRequestApi.getForApproval();
      },
      builder: (ctx, requests, reload) {
        final pending = requests.where((r) => r['status'] == 'pending').toList();
        final decided = requests.where((r) => r['status'] != 'pending').toList();

        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const PageHeader(
              eyebrow: 'Approvals',
              title: 'Leave Requests',
              description: 'Review and decide on requests routed to you.',
            ),
            if (requests.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'Nothing to review',
                  subtitle: 'Leave requests routed to you will show up here.',
                ),
              ),
            if (pending.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Text('Pending', style: AppTheme.body(size: 11.5, weight: FontWeight.w700, color: AppColors.ink500)),
              ),
              ...pending.map((r) => _RequestCard(request: r, onDecided: reload)),
            ],
            if (decided.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text('Past decisions', style: AppTheme.body(size: 11.5, weight: FontWeight.w700, color: AppColors.ink500)),
              ),
              ...decided.map((r) => _RequestCard(request: r, onDecided: reload)),
            ],
          ],
        );
      },
    );
  }
}

class _RequestCard extends StatefulWidget {
  final Map<String, dynamic> request;
  final VoidCallback onDecided;
  const _RequestCard({required this.request, required this.onDecided});

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  bool deciding = false;

  Future<void> _decide(bool approve) async {
    setState(() => deciding = true);
    try {
      final r = widget.request;
      if (r['source'] == 'teacher-leave') {
        await LeaveRequestApi.decideTeacherLeave(
          teacherId: '${r['teacherId']}',
          requestId: '${r['_id']}',
          approve: approve,
        );
      } else {
        await LeaveRequestApi.decide(requestId: r['_id'] as String, approve: approve);
      }
      if (!mounted) return;
      toast(context, approve ? 'Request approved' : 'Request rejected');
      widget.onDecided();
    } on ApiException catch (e) {
      if (!mounted) return;
      toast(context, e.message, success: false);
    } catch (_) {
      if (!mounted) return;
      toast(context, 'Could not record decision. Please try again.', success: false);
    } finally {
      if (mounted) setState(() => deciding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final applicant = r['applicantId'];
    final applicantName = applicant is Map ? (applicant['name'] as String? ?? 'Unknown') : 'Unknown';
    final applicantRole = r['applicantRole'] as String? ?? '';
    final status = r['status'] as String? ?? 'pending';
    final isPending = status == 'pending';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppAvatar(applicantName, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(applicantName, style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
                      Text(
                        '${applicantRole[0].toUpperCase()}${applicantRole.substring(1)} · ${r['leaveType'] ?? 'Leave'}',
                        style: AppTheme.body(size: 11, color: AppColors.ink500),
                      ),
                    ],
                  ),
                ),
                AppBadge(status.toUpperCase(), tone: _statusTone(status)),
              ],
            ),
            const SizedBox(height: 8),
            Text('${_fmtDate(r['fromDate'])} – ${_fmtDate(r['toDate'])}', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            const SizedBox(height: 6),
            Text(r['reason'] as String? ?? '', style: AppTheme.body(size: 12, color: AppColors.ink700)),
            if (isPending) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'Reject',
                      variant: AppBtnVariant.secondary,
                      small: true,
                      onPressed: deciding ? null : () => _decide(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton(
                      label: 'Approve',
                      small: true,
                      onPressed: deciding ? null : () => _decide(true),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Local reload-capable async wrapper (AsyncScreen's `reload` callback
// works fine, but we also want an external GlobalKey-triggerable reload
// for "Apply" -> pop(true) -> refresh the list behind it).
// ──────────────────────────────────────────────────────────────
class _AsyncReloader<T> extends StatefulWidget {
  final Future<T> Function() loader;
  final Widget Function(BuildContext, T, VoidCallback reload) builder;
  const _AsyncReloader({super.key, required this.loader, required this.builder});

  @override
  State<_AsyncReloader<T>> createState() => _AsyncReloaderState<T>();
}

class _AsyncReloaderState<T> extends State<_AsyncReloader<T>> {
  @override
  Widget build(BuildContext context) {
    return AsyncScreen<T>(loader: widget.loader, builder: widget.builder);
  }
}
