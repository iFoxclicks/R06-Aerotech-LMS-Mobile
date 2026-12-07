import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../models/student_attendance_row.dart';
import '../../data/dummy_data.dart' show TimetableSlot;
import '../../services/attendance_service.dart';
import '../../state/auth_state.dart';

class TeacherClassAttendanceScreen extends StatefulWidget {
  final TimetableSlot slot;
  final String teacherId;
  final String date; // 'yyyy-MM-dd'

  const TeacherClassAttendanceScreen({
    super.key,
    required this.slot,
    required this.teacherId,
    required this.date,
  });

  @override
  State<TeacherClassAttendanceScreen> createState() =>
      _TeacherClassAttendanceScreenState();
}

class _TeacherClassAttendanceScreenState
    extends State<TeacherClassAttendanceScreen> {
  List<StudentAttendanceRow> roster = [];
  bool isLoading = true;
  String? error;
  String? errorTitle; // set for friendly not-ready states
  bool isSubmitting = false;

  late final AttendanceService _attendanceService;

  @override
  void initState() {
    super.initState();
    _attendanceService = AttendanceService(teacherId: widget.teacherId);
    _loadAttendance();
  }

  // Tries common keys, same pattern used by the hourly-attendance screen.
  String _getUserId(AuthState auth) {
    final user = auth.user;
    if (user == null) return '';
    return user['_id']?.toString() ??
        user['id']?.toString() ??
        user['userId']?.toString() ??
        '';
  }

  Future<void> _loadAttendance() async {
    setState(() {
      isLoading = true;
      error = null;
      errorTitle = null;
    });
    try {
      final data = await _attendanceService.fetchPeriodAttendance(
        date: widget.date,
        slot: widget.slot,
      );
      setState(() {
        roster = data;
        isLoading = false;
      });
    } catch (e) {
      setState(() {
        if (e is AttendanceNotReady) {
          errorTitle = e.title;
          error = e.message;
        } else {
          errorTitle = 'Something went wrong';
          error = e.toString().replaceFirst('Exception: ', '');
        }
        isLoading = false;
      });
    }
  }

  int get presentCount => roster.where((r) => r.status == 'Present').length;

  void _toggle(StudentAttendanceRow r) {
    setState(() {
      r.status = r.status == 'Present' ? 'Absent' : 'Present';
    });
  }

  void _markAll(String status) {
    setState(() {
      for (final r in roster) {
        r.status = status;
      }
    });
  }

  Future<void> _submitAttendance() async {
    if (isSubmitting) return;
    setState(() => isSubmitting = true);
    try {
      final auth = context.read<AuthState>();
      await _attendanceService.submitPeriodAttendance(
        roster: roster,
        slot: widget.slot,
        date: widget.date,
        userId: _getUserId(auth),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Attendance submitted for ${widget.slot.className}'),
          backgroundColor: AppColors.signalGreen,
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to submit: $e'),
          backgroundColor: AppColors.signalRed,
        ),
      );
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Class Attendance')),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? _buildNotReady()
              : _buildContent(),
    );
  }

  Widget _buildNotReady() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.gold400.withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.event_busy_rounded,
                  size: 30, color: AppColors.gold600),
            ),
            const SizedBox(height: 16),
            Text(errorTitle ?? 'Nothing to mark',
                textAlign: TextAlign.center,
                style: AppTheme.display(size: 17)),
            const SizedBox(height: 8),
            Text(error ?? '',
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 13, color: AppColors.ink500)),
            const SizedBox(height: 22),
            ElevatedButton.icon(
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Back to Attendance'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    return Column(
      children: [
        // Header card
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: AppCard(
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.gold100,
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                  child: const Icon(
                    Icons.groups_rounded,
                    color: AppColors.gold600,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.slot.subject,
                        style: AppTheme.body(
                          size: 13,
                          weight: FontWeight.w600,
                          color: AppColors.ink900,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${widget.slot.hour} · ${widget.slot.className}',
                        style: AppTheme.body(size: 11, color: AppColors.ink500),
                      ),
                    ],
                  ),
                ),
                AppBadge(
                  '$presentCount/${roster.length}',
                  tone: AppColors.signalGreen,
                ),
              ],
            ),
          ),
        ),
        // Mark All buttons
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Mark All Present',
                  small: true,
                  variant: AppBtnVariant.secondary,
                  icon: Icons.done_all_rounded,
                  onPressed: () => _markAll('Present'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  label: 'Mark All Absent',
                  small: true,
                  variant: AppBtnVariant.secondary,
                  icon: Icons.remove_done_rounded,
                  onPressed: () => _markAll('Absent'),
                ),
              ),
            ],
          ),
        ),
        // Roster list
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: roster.length,
            itemBuilder: (ctx, i) {
              final r = roster[i];
              final present = r.status == 'Present';
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  onTap: () => _toggle(r),
                  child: Row(
                    children: [
                      AppAvatar(r.name, size: 38),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.name,
                              style: AppTheme.body(
                                size: 13,
                                weight: FontWeight.w600,
                                color: AppColors.ink900,
                              ),
                            ),
                            Text(
                              r.roll,
                              style: AppTheme.body(
                                size: 11,
                                color: AppColors.ink500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _toggle(r),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: present
                                ? AppColors.signalGreen.withOpacity(0.10)
                                : AppColors.signalRed.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: present
                                  ? AppColors.signalGreen.withOpacity(0.35)
                                  : AppColors.signalRed.withOpacity(0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                present
                                    ? Icons.check_circle_rounded
                                    : Icons.cancel_rounded,
                                size: 15,
                                color: present
                                    ? AppColors.signalGreen
                                    : AppColors.signalRed,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                present ? 'Present' : 'Absent',
                                style: AppTheme.body(
                                  size: 11.5,
                                  weight: FontWeight.w700,
                                  color: present
                                      ? AppColors.signalGreen
                                      : AppColors.signalRed,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        // Submit button
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: AppButton(
              label: isSubmitting ? 'Submitting...' : 'Submit Attendance',
              fullWidth: true,
              icon: isSubmitting ? null : Icons.cloud_upload_outlined,
              onPressed: isSubmitting ? null : _submitAttendance,
            ),
          ),
        ),
      ],
    );
  }
}