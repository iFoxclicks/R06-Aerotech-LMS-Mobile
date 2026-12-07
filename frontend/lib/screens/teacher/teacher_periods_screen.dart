import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/time_utils.dart';
import '../../data/dummy_data.dart' show TimetableSlot;
import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../services/teacher_api.dart';
import '../../services/location_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'class_period_picker_sheet.dart';
import 'teacher_class_attendance.dart';
import 'teacher_hourly_attendance.dart';
import 'teacher_punch_screen.dart';

/// Mobile version of the web Attendance page: today's periods, an
/// "Add class" action, "Change class / subject" per period, and the
/// punch-in -> mark-students flow.
class TeacherPeriodsScreen extends StatefulWidget {
  const TeacherPeriodsScreen({super.key});

  @override
  State<TeacherPeriodsScreen> createState() => _TeacherPeriodsScreenState();
}

class _TeacherPeriodsScreenState extends State<TeacherPeriodsScreen> {
  List<Map<String, dynamic>> _periods = [];
  // College (day) attendance: arriving and leaving the campus.
  Map<String, dynamic>? _dayIn;
  Map<String, dynamic>? _dayOut;
  String? _collegeId;
  String? _branchId;
  bool _loading = true;
  String? _error;

  String get _teacherId {
    final auth = context.read<AuthState>();
    return auth.teacherId ?? auth.user?['teacherId']?.toString() ?? '';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    final id = _teacherId;
    if (id.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Teacher profile not found. Please re-login.';
      });
      return;
    }
    if (!silent) setState(() => _loading = true);
    try {
      final today = await TeacherApi.getToday(id);
      final list = (today['periods'] as List? ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (_collegeId == null) {
        try {
          final raw = await ApiService.getTeacherRaw(id);
          _collegeId = raw?['collegeId']?.toString();
          _branchId = raw?['branchId']?.toString();
        } catch (_) {}
      }
      if (!mounted) return;
      list.sort((a, b) => (minsOf(a['startTime']?.toString()) ?? 0)
          .compareTo(minsOf(b['startTime']?.toString()) ?? 0));
      setState(() {
        _periods = list;
        _dayIn = (today['dayPunchIn'] as Map?)?.cast<String, dynamic>();
        _dayOut = (today['dayPunchOut'] as Map?)?.cast<String, dynamic>();
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load today\'s periods.';
      });
    }
  }

  int get _nowMin {
    final n = DateTime.now();
    return n.hour * 60 + n.minute;
  }

  bool _isPunched(Map<String, dynamic> p) => (p['punchIn'] as Map?)?['time'] != null;

  /// done / active / open / upcoming / missed — same rules as the web page.
  String _state(Map<String, dynamic> p) {
    if (_isPunched(p)) return 'done';
    final s = minsOf(p['startTime']?.toString());
    final e = minsOf(p['endTime']?.toString());
    if (s == null || e == null) return 'upcoming';
    if (_nowMin >= e) return 'missed';
    if (_nowMin >= s) return 'active';
    if (_nowMin >= s - 10) return 'open';
    return 'upcoming';
  }

  /// A period I already punched in for that is still running (end time from the
  /// college timings). Until it ends, no other period can be punched in.
  Map<String, dynamic>? _runningOther(Map<String, dynamic> p) {
    for (final o in _periods) {
      if ('${o['_id']}' == '${p['_id']}' || !_isPunched(o)) continue;
      final end = minsOf(o['endTime']?.toString());
      if (end != null && _nowMin < end) return o;
    }
    return null;
  }

  (String, Color) _stateMeta(String s, Map<String, dynamic> p) {
    switch (s) {
      case 'done':
        return (p['status'] == 'Late' ? 'Late' : 'Punched In',
            p['status'] == 'Late' ? AppColors.signalAmber : AppColors.signalGreen);
      case 'active':
        return ('Live now', AppColors.gold600);
      case 'open':
        return ('Punch-in open', AppColors.gold600);
      case 'missed':
        return ('Missed', AppColors.signalRed);
      default:
        return ('Upcoming', AppColors.ink500);
    }
  }

  TimetableSlot _slotOf(Map<String, dynamic> p) {
    final start = to12h(p['startTime']?.toString());
    final end = to12h(p['endTime']?.toString());
    final classId = p['classId']?.toString();
    final hasClass = classId != null && classId.isNotEmpty && classId != 'null';
    return TimetableSlot(
      periodId: '${p['_id']}',
      hour: (start.isNotEmpty && end.isNotEmpty)
          ? '$start – $end'
          : (p['period']?.toString() ?? '—'),
      subject: (p['subject'] ?? p['period'] ?? 'Free Period').toString(),
      className: hasClass ? (p['classLabel'] ?? 'Class').toString() : 'Free',
      room: (p['room'] ?? '').toString(),
      status: p['attendanceMarked'] == true
          ? 'Marked'
          : (_isPunched(p) ? 'Present' : 'Not Marked'),
      classId: hasClass ? classId : null,
      collegeId: _collegeId,
      branchId: _branchId,
      departmentId: p['departmentId']?.toString(),
      batchId: p['batchId']?.toString(),
      sectionId: p['sectionId']?.toString(),
      subjectId: p['subjectId']?.toString(),
      yearNumber: (p['yearNumber'] as num?)?.toInt(),
      semesterLabel: p['semesterLabel']?.toString(),
    );
  }

  String get _today => DateTime.now().toIso8601String().split('T').first;

  // -------------------- COLLEGE (DAY) ATTENDANCE --------------------
  bool get _hasDayIn => _dayIn?['time'] != null;
  bool get _hasDayOut => _dayOut?['time'] != null;

  String _clock(dynamic iso) {
    final d = DateTime.tryParse('$iso')?.toLocal();
    if (d == null) return '—';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  /// Selfie + GPS punch for arriving at / leaving the college. Independent
  /// of the class (period) attendance below.
  Future<void> _punchCollege({required bool out}) async {
    final id = _teacherId;
    if (id.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TeacherPunchScreen(
          action: out ? 'Punch Out' : 'Punch In',
          title: out ? 'College Punch Out' : 'College Punch In',
          subtitle: out
              ? 'Record when you leave the college'
              : 'Record when you arrive at the college',
          onPhotoConfirmed: (photo) async {
            final location = await LocationService.getCurrentLocation();
            try {
              if (out) {
                await TeacherApi.punchOutDay(
                    teacherId: id, location: location, photo: photo);
              } else {
                await TeacherApi.punchDay(
                    teacherId: id, location: location, photo: photo);
              }
            } on ApiException catch (e) {
              // 409 = already recorded -> not an error.
              if (e.status != 409) rethrow;
            }
          },
        ),
      ),
    );
    if (mounted) _load(silent: true);
  }

  Widget _collegeCard() {
    final String status;
    final Color tone;
    if (_hasDayOut) {
      status = 'Punched out';
      tone = AppColors.signalGreen;
    } else if (_hasDayIn) {
      status = _dayIn?['status'] == 'Late' ? 'In college · Late' : 'In college';
      tone = _dayIn?['status'] == 'Late' ? AppColors.signalAmber : AppColors.signalGreen;
    } else {
      status = 'Not punched in';
      tone = AppColors.ink500;
    }

    Widget timeCol(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTheme.body(size: 11, color: AppColors.ink500)),
              const SizedBox(height: 2),
              Text(value,
                  style: AppTheme.body(
                      size: 14, weight: FontWeight.w700, color: AppColors.ink800)),
            ],
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.apartment_rounded, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('College Attendance', style: AppTheme.display(size: 15))),
                Text(status,
                    style: AppTheme.body(size: 12, weight: FontWeight.w700, color: tone)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                timeCol('Punch in', _hasDayIn ? _clock(_dayIn!['time']) : '—'),
                timeCol('Punch out', _hasDayOut ? _clock(_dayOut!['time']) : '—'),
              ],
            ),
            if (!_hasDayOut) ...[
              const SizedBox(height: 12),
              AppButton(
                label: _hasDayIn ? 'Punch out of college' : 'Punch in to college',
                icon: _hasDayIn ? Icons.logout_rounded : Icons.login_rounded,
                fullWidth: true,
                variant: _hasDayIn ? AppBtnVariant.secondary : AppBtnVariant.primary,
                onPressed: () => _punchCollege(out: _hasDayIn),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openPeriod(Map<String, dynamic> p) async {
    final slot = _slotOf(p);
    final hasClass = slot.classId != null;
    if (!hasClass) {
      toast(context, 'Choose a class for this period first (Change class / subject).',
          success: false);
      return;
    }
    if (!_isPunched(p)) {
      final r = _runningOther(p);
      if (r != null) {
        toast(context,
            'You are punched in for ${r['period']} until ${to12h(r['endTime']?.toString())}. Punch in for this period after that.',
            success: false);
        return;
      }
    }
    final Widget page = _isPunched(p)
        ? TeacherClassAttendanceScreen(
            slot: slot,
            teacherId: _teacherId,
            date: attendanceDateToday(),
          )
        : TeacherHourlyAttendanceScreen(
            slot: slot,
            teacherId: _teacherId,
            date: _today,
          );
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _load(silent: true);
  }

  Future<void> _openPicker({required bool add, Map<String, dynamic>? period}) async {
    final taken = <String>[
      for (final p in _periods)
        if ('${p['shiftKey'] ?? ''}'.isNotEmpty && '${p['shiftKey']}' != '|')
          '${p['shiftKey']}'
    ];
    final res = await showClassPeriodPicker(
      context,
      teacherId: _teacherId,
      addMode: add,
      period: period,
      nowMin: _nowMin,
      takenSlotKeys: taken,
    );
    if (res == null || !mounted) return;
    toast(context, res.message);
    await _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Teaching',
            title: 'Attendance',
            description:
                'Punch in when you reach college and punch out when you leave. Class attendance is separate: punch in for each period, then mark your students.',
          ),
          if (_loading)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Icon(Icons.warning_amber_rounded,
                    color: AppColors.signalRed, size: 26),
                const SizedBox(height: 8),
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: AppTheme.body(size: 13, color: AppColors.signalRed)),
                const SizedBox(height: 12),
                AppButton(label: 'Try again', small: true, onPressed: _load),
              ]),
            )
          else ...[
            _collegeCard(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text("Class Attendance · Today's Periods", style: AppTheme.display(size: 15)),
                  ),
                  AppButton(
                    label: 'Add class',
                    icon: Icons.add_rounded,
                    small: true,
                    variant: AppBtnVariant.secondary,
                    onPressed: () => _openPicker(add: true),
                  ),
                ],
              ),
            ),
            if (_periods.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: AppCard(
                  child: Column(
                    children: [
                      Icon(Icons.event_busy_rounded,
                          size: 28, color: AppTheme.adaptText(AppColors.ink400)),
                      const SizedBox(height: 8),
                      Text('No classes scheduled today',
                          style: AppTheme.body(
                              size: 14, weight: FontWeight.w700, color: AppColors.ink800)),
                      const SizedBox(height: 4),
                      Text(
                          "Taking a class that isn't on your timetable? Add it and punch in.",
                          textAlign: TextAlign.center,
                          style: AppTheme.body(size: 12, color: AppColors.ink500)),
                      const SizedBox(height: 12),
                      AppButton(
                        label: 'Choose class & period',
                        icon: Icons.add_rounded,
                        onPressed: () => _openPicker(add: true),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final p in _periods) _card(p),
          ],
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> p) {
    final st = _state(p);
    final (label, tone) = _stateMeta(st, p);
    final start = to12h(p['startTime']?.toString());
    final end = to12h(p['endTime']?.toString());
    final classId = p['classId']?.toString() ?? '';
    final hasClass = classId.isNotEmpty && classId != 'null';
    final where = [p['departmentName'], p['batchLabel'], p['classLabel']]
        .where((e) => e != null && '$e'.isNotEmpty)
        .join(' · ');
    final punched = _isPunched(p);
    final marked = p['attendanceMarked'] == true;
    final blocker = punched ? null : _runningOther(p);
    final canOpen =
        hasClass && blocker == null && (punched || st == 'active' || st == 'open');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${p['period'] ?? 'Period'}${start.isNotEmpty ? ' · $start – $end' : ''}',
                          style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                      const SizedBox(height: 3),
                      Text(
                        hasClass
                            ? '${p['subject'] ?? 'Subject'}'
                            : 'No class chosen',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(
                            size: 14.5, weight: FontWeight.w700, color: AppColors.ink900),
                      ),
                      if (where.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(where,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(size: 12, color: AppColors.ink500)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppBadge(label, tone: tone),
              ],
            ),
            if (p['isSubstitute'] == true || '${p['specialClassNote'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  [
                    if (p['isSubstitute'] == true) 'Substitute',
                    if ('${p['specialClassNote'] ?? ''}'.isNotEmpty) '${p['specialClassNote']}',
                  ].join(' · '),
                  style: AppTheme.body(size: 11.5, color: AppColors.gold600),
                ),
              ),
            const Divider(height: 22),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (marked)
                  AppButton(
                    label: 'View attendance',
                    icon: Icons.fact_check_rounded,
                    small: true,
                    variant: AppBtnVariant.secondary,
                    onPressed: () => _openPeriod(p),
                  )
                else if (punched)
                  AppButton(
                    label: 'Mark students',
                    icon: Icons.how_to_reg_rounded,
                    small: true,
                    onPressed: () => _openPeriod(p),
                  )
                else if (canOpen)
                  AppButton(
                    label: 'Punch in',
                    icon: Icons.camera_alt_rounded,
                    small: true,
                    onPressed: () => _openPeriod(p),
                  )
                else
                  Text(
                    !hasClass
                        ? 'Choose a class to continue'
                        : (blocker != null && st != 'missed')
                            ? 'Available after ${to12h(blocker['endTime']?.toString())} (${blocker['period']} is running)'
                            : st == 'missed'
                            ? 'This period has ended'
                            : 'Opens 10 min before $start',
                    style: AppTheme.body(size: 11.5, color: AppColors.ink400),
                  ),
                if (!marked && st != 'missed')
                  TextButton.icon(
                    onPressed: () => _openPicker(add: false, period: p),
                    icon: const Icon(Icons.edit_rounded, size: 14),
                    label: const Text('Change class / subject'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}