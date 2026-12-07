import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Student "My Attendance" — same layout as the web page:
/// Overall / This Month / Leaves Taken, then a Daily (period-wise) or
/// Monthly (day-wise) record for the picked date.
class StudentAttendance extends StatefulWidget {
  const StudentAttendance({super.key});

  @override
  State<StudentAttendance> createState() => _StudentAttendanceState();
}

class _StudentAttendanceState extends State<StudentAttendance> {
  bool _loading = true; // stats + timetable
  bool _viewLoading = false; // daily / monthly list
  String? _error;

  int _overallPct = 0;
  int _monthPct = 0;
  double _leavesTaken = 0;

  DateTime _date = DateTime.now();
  bool _daily = true;

  // "Period 2" -> "09:45 AM–10:45 AM" (from the student's timetable periods)
  final Map<String, String> _periodTimes = {};
  List<Map<String, dynamic>> _periods = []; // daily rows
  List<Map<String, dynamic>> _days = []; // monthly rows

  String? get _studentId => context.read<AuthState>().studentId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  String _to12h(dynamic t) {
    final parts = (t?.toString() ?? '').split(':');
    if (parts.length < 2) return t?.toString() ?? '';
    final h = int.tryParse(parts[0]) ?? 0;
    final m = parts[1].padLeft(2, '0').substring(0, 2);
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '${h12.toString().padLeft(2, '0')}:$m ${h >= 12 ? 'PM' : 'AM'}';
  }

  Future<void> _loadAll() async {
    final id = _studentId;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = "We couldn't link your login to a student record. "
            'Please contact your college admin.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ApiService.getStudentAttendanceSummary(id, year: DateTime.now().year),
        ApiService.getStudentLeaves(id).catchError((_) => <Map<String, dynamic>>[]),
        ApiService.getStudentTimetableFull(id).catchError((_) => <String, dynamic>{}),
      ]);
      final summary = results[0] as Map<String, dynamic>;
      final leaves = results[1] as List<Map<String, dynamic>>;
      final tt = results[2] as Map<String, dynamic>;

      _periodTimes.clear();
      for (final p in ((tt['periods'] as List?) ?? []).whereType<Map>()) {
        final label = '${p['label'] ?? ''}';
        if (label.isEmpty) continue;
        _periodTimes[label] = '${_to12h(p['startTime'])}–${_to12h(p['endTime'])}';
      }

      var taken = 0.0;
      for (final l in leaves) {
        if (l['status'] == 'Approved') {
          taken += (l['totalDays'] as num?)?.toDouble() ?? 0;
        }
      }

      if (!mounted) return;
      setState(() {
        _overallPct = (summary['overallPct'] as num?)?.round() ?? 0;
        _monthPct = (summary['monthPct'] as num?)?.round() ?? 0;
        _leavesTaken = taken;
        _loading = false;
      });
      await _loadView();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load attendance right now. Pull down to retry.';
      });
    }
  }

  Future<void> _loadView() async {
    final id = _studentId;
    if (id == null) return;
    setState(() => _viewLoading = true);
    try {
      if (_daily) {
        final day = await ApiService.getStudentDayAttendance(id, _ymd(_date));
        final rows = ((day?['periods'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        int n(dynamic v) =>
            int.tryParse(RegExp(r'\d+').firstMatch('$v')?.group(0) ?? '') ?? 999;
        rows.sort((a, b) => n(a['period']).compareTo(n(b['period'])));
        _periods = rows;
      } else {
        final days = await ApiService.getStudentMonthAttendance(id,
            year: _date.year, month: _date.month);
        final rows = days.cast<Map<String, dynamic>>().toList()
          ..sort((a, b) => '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}'));
        _days = rows;
      }
    } catch (_) {
      _periods = [];
      _days = [];
    }
    if (mounted) setState(() => _viewLoading = false);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() => _date = picked);
    _loadView();
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'Present':
      case 'Paid Leave':
      case 'Leave':
      case 'Permission':
        return AppColors.signalGreen;
      case 'Late':
      case 'Half Day':
        return AppColors.signalAmber;
      case 'Absent':
        return AppColors.signalRed;
      default:
        return AppColors.ink500;
    }
  }

  String _statusLabel(String s) =>
      s == 'Paid Leave' ? 'Approved Leave' : (s == 'Upcoming' ? 'Not marked' : s);

  String _fmtLeaves(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  // ───────────────────────── UI ─────────────────────────
  Widget _stat(String label, String value) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: AppTheme.body(size: 11, color: AppColors.ink500)),
              const SizedBox(height: 4),
              Text(value, style: AppTheme.display(size: 20)),
            ],
          ),
        ),
      );

  Widget _toggle() {
    Widget seg(String label, bool selected, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(label,
                style: AppTheme.body(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: selected ? AppColors.ink900 : AppColors.ink500)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.gold100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg('Daily', _daily, () {
          if (_daily) return;
          setState(() => _daily = true);
          _loadView();
        }),
        seg('Monthly', !_daily, () {
          if (!_daily) return;
          setState(() => _daily = false);
          _loadView();
        }),
      ]),
    );
  }

  Widget _periodRow(Map<String, dynamic> p) {
    final label = '${p['period'] ?? 'Period'}';
    final time = _periodTimes[label];
    final status = '${p['status'] ?? 'Not marked'}';
    final subject = '${p['subjectName'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.gold100.withOpacity(.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  time == null ? label : '$label  ($time)',
                  style: AppTheme.body(size: 11, color: AppColors.ink500),
                ),
                const SizedBox(height: 2),
                Text(subject.isEmpty ? '—' : subject,
                    style: AppTheme.body(
                        size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppBadge(_statusLabel(status), tone: _statusColor(status)),
        ],
      ),
    );
  }

  Widget _dayRow(Map<String, dynamic> d) {
    final status = '${d['dayStatus'] ?? 'Not marked'}';
    DateTime? dt;
    try {
      dt = DateTime.parse('${d['date']}'); // stored as UTC midnight — keep the calendar date
    } catch (_) {}
    final total = (d['totalPeriods'] as num?)?.toInt() ?? 0;
    final present = (d['presentPeriods'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.gold100.withOpacity(.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(dt == null ? '' : DateFormat('EEE, d MMM').format(dt),
                    style: AppTheme.body(
                        size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                if (total > 0)
                  Text('Present in $present of $total periods',
                      style: AppTheme.body(size: 11, color: AppColors.ink500)),
              ],
            ),
          ),
          AppBadge(_statusLabel(status), tone: _statusColor(status)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return RefreshIndicator(
        onRefresh: _loadAll,
        child: ListView(children: [
          const SizedBox(height: 80),
          Icon(Icons.wifi_off_rounded,
              size: 40, color: AppTheme.adaptText(AppColors.ink400)),
          const SizedBox(height: 12),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(_error!,
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 13, color: AppColors.ink500)),
            ),
          ),
        ]),
      );
    }

    final empty = _daily ? _periods.isEmpty : _days.isEmpty;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text('My Attendance', style: AppTheme.display(size: 22)),
          const SizedBox(height: 2),
          Text('Daily and period-wise attendance record.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
          const SizedBox(height: 14),
          Row(children: [
            _stat('Overall', '$_overallPct%'),
            const SizedBox(width: 10),
            _stat('This Month', '$_monthPct%'),
            const SizedBox(width: 10),
            _stat('Leaves Taken', _fmtLeaves(_leavesTaken)),
          ]),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.calendar_today_rounded,
                      size: 16, color: AppColors.gold600),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_daily ? 'Daily Attendance' : 'Monthly Attendance',
                        style: AppTheme.display(size: 15)),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  GestureDetector(
                    onTap: _pickDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.gold100),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.event_rounded,
                            size: 15, color: AppColors.ink500),
                        const SizedBox(width: 6),
                        Text(
                          _daily
                              ? DateFormat('dd/MM/yyyy').format(_date)
                              : DateFormat('MMMM yyyy').format(_date),
                          style: AppTheme.body(size: 12, color: AppColors.ink900),
                        ),
                      ]),
                    ),
                  ),
                  const Spacer(),
                  _toggle(),
                ]),
                const SizedBox(height: 12),
                if (_viewLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (empty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      _daily
                          ? 'No attendance recorded for this day.'
                          : 'No attendance recorded this month.',
                      style: AppTheme.body(size: 12.5, color: AppColors.ink500),
                    ),
                  )
                else if (_daily)
                  ..._periods.map(_periodRow)
                else
                  ..._days.map(_dayRow),
              ],
            ),
          ),
        ],
      ),
    );
  }
}