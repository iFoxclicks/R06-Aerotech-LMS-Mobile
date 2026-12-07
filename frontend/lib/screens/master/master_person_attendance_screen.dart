import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/attendance_exporter.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// ════════════════════════════════════════════════════════════════
//  Local helpers (private to this screen)
// ════════════════════════════════════════════════════════════════
double? _d(dynamic v) => v is num ? v.toDouble() : null;
int _i(dynamic v) => v is num ? v.toInt() : 0;
String _s(dynamic v) => v == null ? '' : v.toString();

List<Map<String, dynamic>> _maps(dynamic v) => (v is List ? v : const [])
    .whereType<Map>()
    .map((e) => e.cast<String, dynamic>())
    .toList();

String _pct(num? v, {int digits = 0}) =>
    v == null ? '—' : '${v.toDouble().toStringAsFixed(digits)}%';

Color _pctColor(num? v) {
  if (v == null) return AppColors.ink400;
  if (v >= 95) return AppColors.signalGreen;
  if (v >= 85) return const Color(0xFF21B5B8);
  if (v >= 75) return AppColors.gold600;
  return AppColors.signalRed;
}

Color _statusTone(String s) {
  switch (s.toLowerCase()) {
    case 'present':
      return AppColors.signalGreen;
    case 'late':
      return AppColors.signalAmber;
    case 'half day':
    case 'half':
      return const Color(0xFF21B5B8);
    case 'paid leave':
      return AppColors.gold600;
    case 'unpaid leave':
      return const Color(0xFFD4A06A);
    case 'absent':
      return AppColors.signalRed;
    case 'week off':
      return const Color(0xFF8A8D99);
    case 'holiday':
      return const Color(0xFFB8BCC6);
    default:
      return AppColors.ink400;
  }
}

bool _isYmd(String? s) =>
    s != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s);

String _istToday() {
  final n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-'
      '${n.month.toString().padLeft(2, '0')}-'
      '${n.day.toString().padLeft(2, '0')}';
}

String _fmtLong(String d) {
  if (!_isYmd(d)) return d;
  final dt = DateTime.parse(d);
  const mn = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  const wd = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
  ];
  return '${wd[dt.weekday - 1]}, ${dt.day} ${mn[dt.month - 1]} ${dt.year}';
}

String _fmtShort(String d) {
  if (!_isYmd(d)) return d;
  final dt = DateTime.parse(d);
  const mn = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  return '${dt.day} ${mn[dt.month - 1]}';
}

String _fmtWeekday(String d) {
  if (!_isYmd(d)) return '';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return wd[DateTime.parse(d).weekday - 1];
}

String _monthName(int m) {
  const mn = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  return (m >= 1 && m <= 12) ? mn[m - 1] : '—';
}

String _fmtTime(dynamic t) {
  final s = _s(t);
  if (s.isEmpty) return '';
  try {
    final dt = DateTime.parse(s.length > 5 && s.contains('T') ? s : '1970-01-01T$s');
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ap';
  } catch (_) {
    return s;
  }
}

/// Mirrors `rangeFor()` from the web.
Map<String, String> _rangeFor(String win, String anchor, String cFrom, String cTo) {
  final today = _istToday();
  final a = _isYmd(anchor) ? anchor : today;
  final dt = DateTime.parse(a);
  switch (win) {
    case 'weekly':
      // Mon–Sun week containing anchor
      final mon = dt.subtract(Duration(days: dt.weekday - 1));
      final sun = mon.add(const Duration(days: 6));
      return {
        'from': _ymd(mon),
        'to': _ymd(sun),
        'label':
            '${_fmtShort(_ymd(mon))} – ${_fmtShort(_ymd(sun))} ${sun.year}',
      };
    case 'monthly':
      final start = DateTime(dt.year, dt.month, 1);
      final end = DateTime(dt.year, dt.month + 1, 0);
      return {
        'from': _ymd(start),
        'to': _ymd(end),
        'label': '${_monthName(dt.month)} ${dt.year}',
      };
    case 'quarterly':
      final q = ((dt.month - 1) ~/ 3) + 1;
      final sm = ((q - 1) * 3) + 1;
      final start = DateTime(dt.year, sm, 1);
      final end = DateTime(dt.year, sm + 3, 0);
      return {
        'from': _ymd(start),
        'to': _ymd(end),
        'label': 'Q$q ${dt.year}',
      };
    case 'annual':
      return {
        'from': '${dt.year}-01-01',
        'to': '${dt.year}-12-31',
        'label': '${dt.year}',
      };
    case 'custom':
      final f = _isYmd(cFrom) ? cFrom : today;
      final t = _isYmd(cTo) ? cTo : today;
      return {'from': f, 'to': t, 'label': '${_fmtShort(f)} – ${_fmtShort(t)}'};
    default:
      return {'from': today, 'to': today, 'label': 'Today'};
  }
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _shiftAnchor(String win, String anchor, int dir) {
  final today = _istToday();
  final base = _isYmd(anchor) ? DateTime.parse(anchor) : DateTime.parse(today);
  DateTime next;
  switch (win) {
    case 'weekly':
      next = base.add(Duration(days: 7 * dir));
      break;
    case 'monthly':
      next = DateTime(base.year, base.month + dir, 1);
      break;
    case 'quarterly':
      next = DateTime(base.year, base.month + 3 * dir, 1);
      break;
    case 'annual':
      next = DateTime(base.year + dir, 1, 1);
      break;
    default:
      next = base.add(Duration(days: dir));
  }
  return _ymd(next);
}

/// Count attended periods (Present or Late) in a day record.
int _attendedCount(Map<String, dynamic> rec) =>
    _maps(rec['periods'])
        .where((p) {
          final st = _s(p['st']);
          return st == 'Present' || st == 'Late';
        })
        .length;

int _lateCount(Map<String, dynamic> rec) =>
    _maps(rec['periods']).where((p) => _i(p['late']) > 0 || _s(p['st']) == 'Late').length;

// ════════════════════════════════════════════════════════════════
//  Analytics  (mirror of personAnalytics.js)
// ════════════════════════════════════════════════════════════════
Map<String, dynamic> _analyse(
  List<Map<String, dynamic>> days,
  String from,
  String to,
  String today,
) {
  final inRange = days.where((d) {
    final ds = _s(d['d']);
    return ds.compareTo(from) >= 0 && ds.compareTo(to) <= 0 && ds.compareTo(today) <= 0;
  }).toList();

  int present = 0, half = 0, absent = 0, leave = 0, weekOff = 0, holiday = 0;
  int periodsTotal = 0, periodsAttended = 0, lateCount = 0, minsLate = 0;
  final absentDates = <String>[];
  final lateDays = <Map<String, dynamic>>[];
  final subjectMap = <String, Map<String, int>>{};
  final slotMap = <String, Map<String, int>>{};
  final weekdayCounts = List.generate(7, (_) => <String, int>{'att': 0, 'tot': 0});

  for (final d in inRange) {
    final s = _s(d['s']);
    switch (s) {
      case 'Present':
        present++;
        break;
      case 'Half Day':
        half++;
        break;
      case 'Absent':
        absent++;
        absentDates.add(_s(d['d']));
        break;
      case 'Paid Leave':
      case 'Unpaid Leave':
        leave++;
        break;
      case 'Week Off':
        weekOff++;
        break;
      case 'Holiday':
        holiday++;
        break;
    }
    final ps = _maps(d['periods']);
    periodsTotal += ps.length;
    final recLate = <int>[];
    for (final p in ps) {
      final st = _s(p['st']);
      if (st == 'Present' || st == 'Late') periodsAttended++;
      final late = _i(p['late']);
      if (late > 0 || st == 'Late') {
        lateCount++;
        minsLate += late;
        recLate.add(late);
      }
      final sub = _s(p['sub']);
      if (sub.isNotEmpty) {
        final m = subjectMap.putIfAbsent(sub, () => {'att': 0, 'tot': 0});
        m['tot'] = (m['tot'] ?? 0) + 1;
        if (st == 'Present' || st == 'Late') m['att'] = (m['att'] ?? 0) + 1;
      }
      final pn = _s(p['p']);
      if (pn.isNotEmpty) {
        final m = slotMap.putIfAbsent(pn, () => {'att': 0, 'tot': 0, 'late': 0});
        m['tot'] = (m['tot'] ?? 0) + 1;
        if (st == 'Present' || st == 'Late') m['att'] = (m['att'] ?? 0) + 1;
        if (late > 0) m['late'] = (m['late'] ?? 0) + 1;
      }
    }
    if (recLate.isNotEmpty) {
      lateDays.add({
        'd': _s(d['d']),
        'n': recLate.length,
        'mins': recLate.fold<int>(0, (a, b) => a + b),
      });
    }
    try {
      final dt = DateTime.parse(_s(d['d']));
      final wd = dt.weekday % 7; // Sun=0
      weekdayCounts[wd]['tot'] = (weekdayCounts[wd]['tot'] ?? 0) + 1;
      if (s == 'Present') {
        weekdayCounts[wd]['att'] = (weekdayCounts[wd]['att'] ?? 0) + 1;
      }
    } catch (_) {}
  }

  final workingDays = present + half + absent + leave;
  final pct = workingDays > 0 ? (present + 0.5 * half) / workingDays * 100 : null;
  final periodPct =
      periodsTotal > 0 ? periodsAttended / periodsTotal * 100 : null;

  // Working-day sort for streaks + longest absent run
  final sorted = inRange
      .where((d) {
        final s = _s(d['s']);
        return s != 'Week Off' && s != 'Holiday';
      })
      .toList()
    ..sort((a, b) => _s(a['d']).compareTo(_s(b['d'])));

  int best = 0, cur = 0;
  for (final d in sorted) {
    if (_s(d['s']) == 'Present') {
      cur++;
      if (cur > best) best = cur;
    } else {
      cur = 0;
    }
  }
  int current = 0;
  for (int i = sorted.length - 1; i >= 0; i--) {
    if (_s(sorted[i]['s']) == 'Present') {
      current++;
    } else {
      break;
    }
  }

  int longestAbsent = 0, aRun = 0;
  for (final d in sorted) {
    if (_s(d['s']) == 'Absent') {
      aRun++;
      if (aRun > longestAbsent) longestAbsent = aRun;
    } else {
      aRun = 0;
    }
  }

  final subjects = subjectMap.entries.map((e) {
    final tot = e.value['tot'] ?? 0;
    final att = e.value['att'] ?? 0;
    return {
      'name': e.key,
      'attended': att,
      'total': tot,
      'pct': tot > 0 ? (att / tot * 100).round() : null,
    };
  }).toList()
    ..sort((a, b) =>
        (_d(b['pct']) ?? 0).compareTo(_d(a['pct']) ?? 0));

  final slots = slotMap.entries.map((e) {
    final tot = e.value['tot'] ?? 0;
    final att = e.value['att'] ?? 0;
    return {
      'name': e.key,
      'pct': tot > 0 ? (att / tot * 100).round() : null,
      'late': e.value['late'] ?? 0,
    };
  }).toList()
    ..sort((a, b) => _s(a['name']).compareTo(_s(b['name'])));

  const wkLabels = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  final weekday = List.generate(7, (i) {
    final tot = weekdayCounts[i]['tot'] ?? 0;
    final att = weekdayCounts[i]['att'] ?? 0;
    return {
      'label': wkLabels[i],
      'pct': tot > 0 ? (att / tot * 100).round() : null,
    };
  }).where((w) => w['pct'] != null).toList();

  final statusMix = <(String, int, Color)>[
    ('Present', present, _statusTone('Present')),
    ('Half Day', half, _statusTone('Half Day')),
    ('Paid Leave',
        inRange.where((d) => _s(d['s']) == 'Paid Leave').length,
        _statusTone('Paid Leave')),
    ('Unpaid Leave',
        inRange.where((d) => _s(d['s']) == 'Unpaid Leave').length,
        _statusTone('Unpaid Leave')),
    ('Absent', absent, _statusTone('Absent')),
    ('Week Off', weekOff, _statusTone('Week Off')),
    ('Holiday', holiday, _statusTone('Holiday')),
  ].where((x) => x.$2 > 0).toList();

  return {
    'pct': pct,
    'workingDays': workingDays,
    'present': present,
    'half': half,
    'absent': absent,
    'leave': leave,
    'weekOff': weekOff,
    'holiday': holiday,
    'longestAbsent': longestAbsent,
    'periodsTotal': periodsTotal,
    'periodsAttended': periodsAttended,
    'periodPct': periodPct,
    'late': lateCount,
    'minsLate': minsLate,
    'streak': {'current': current, 'best': best},
    'statusMix': statusMix,
    'subjects': subjects,
    'slots': slots,
    'weekday': weekday,
    'absentDays': absentDates,
    'lateDays': lateDays,
    'days': inRange,
  };
}

List<Map<String, dynamic>> _mergeDays(
        List<Map<String, dynamic>> a, List<Map<String, dynamic>> b) =>
    [...a, ...b];

List<(String, String)> _buildInsightList(
    Map<String, dynamic> st, String rangeLabel) {
  final out = <(String, String)>[];
  final pct = _d(st['pct']);
  if (pct != null) {
    final word = pct >= 95
        ? 'Excellent consistency'
        : pct >= 85
            ? 'Strong attendance'
            : pct >= 75
                ? 'Fair attendance'
                : 'Below target';
    out.add(('info', '$word in $rangeLabel.'));
  }
  final la = _i(st['longestAbsent']);
  if (la >= 2) {
    out.add(('warn', 'Longest absence run was $la working days.'));
  }
  final late = _i(st['late']);
  if (late > 0) {
    out.add(('warn', '$late late period${late > 1 ? 's' : ''} — ${_i(st['minsLate'])} minutes lost.'));
  }
  final cur = (st['streak'] as Map)['current'] as int;
  if (cur >= 3) {
    out.add(('up', 'Currently $cur working days present in a row.'));
  }
  return out;
}

// ════════════════════════════════════════════════════════════════
//  Main screen
// ════════════════════════════════════════════════════════════════
class MasterPersonAttendanceScreen extends StatefulWidget {
  final String kind;      // teacher | student | director
  final String personId;
  const MasterPersonAttendanceScreen({
    super.key,
    required this.kind,
    required this.personId,
  });

  @override
  State<MasterPersonAttendanceScreen> createState() =>
      _MasterPersonAttendanceScreenState();
}

class _MasterPersonAttendanceScreenState
    extends State<MasterPersonAttendanceScreen> {
  // ── range / view state ──────────────────────────────────────
  String _win = 'monthly';
  String _anchor = '';
  String _cFrom = '';
  String _cTo = '';
  String _calMonth = '';
  String _selected = '';

  // ── data ────────────────────────────────────────────────────
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _profile = {};
  bool _tracked = true;
  String _today = '';
  List<Map<String, dynamic>> _days = [];

  // ── computed (rebuilt whenever data or range changes) ───────
  late String _rangeFrom;
  late String _rangeTo;
  late String _rangeLabel;
  Map<String, Map<String, dynamic>> _dayMap = {};
  Map<String, dynamic> _stats = {};
  List<(String, String)> _insights = const [];

  String get _backLabel => _kindOne(widget.kind);

  static String _kindOne(String k) => switch (k) {
        'teacher' => 'Teacher',
        'student' => 'Student',
        'director' => 'Director',
        _ => 'Person',
      };

  @override
  void initState() {
    super.initState();
    _today = _istToday();
    _anchor = _today;
    _recomputeRange();
    _load();
  }

  void _recomputeRange() {
    final r = _rangeFor(_win, _anchor, _cFrom, _cTo);
    _rangeFrom = r['from']!;
    _rangeTo = r['to']!;
    _rangeLabel = r['label']!;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final y1 = int.parse(_rangeFrom.substring(0, 4));
      final y2 = int.parse(_rangeTo.substring(0, 4));
      final r1 = await ApiService.getMasterPersonAttendance(
        kind: widget.kind,
        id: widget.personId,
        year: y1,
      );
      List<Map<String, dynamic>> allDays = _maps(r1['days']);
      if (y2 != y1) {
        final r2 = await ApiService.getMasterPersonAttendance(
          kind: widget.kind,
          id: widget.personId,
          year: y2,
        );
        allDays = _mergeDays(allDays, _maps(r2['days']));
      }
      if (!mounted) return;
      final today = _s(r1['today']).isEmpty ? _istToday() : _s(r1['today']);
      final st = _analyse(allDays, _rangeFrom, _rangeTo, today);
      final insights = _buildInsightList(st, _rangeLabel);
      final dayMap = {for (final d in allDays) _s(d['d']): d};
      setState(() {
        _profile = (r1['profile'] as Map?)?.cast<String, dynamic>() ?? {};
        _tracked = r1['tracked'] == true;
        _today = today;
        _days = allDays;
        _dayMap = dayMap;
        _stats = st;
        _insights = insights;
        _loading = false;
        // default calendar + selected day
        final defaultMonth =
            (_rangeTo.compareTo(_today) > 0 ? _today : _rangeTo).substring(0, 7);
        _calMonth = defaultMonth;
        final last = (_stats['days'] as List<Map<String, dynamic>>).reversed
            .firstWhere(
              (d) => _s(d['d']).compareTo(_today) <= 0,
              orElse: () => <String, dynamic>{},
            );
        _selected = _s(last['d']);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _setParams({
    String? window,
    String? date,
    String? from,
    String? to,
  }) {
    setState(() {
      if (window != null) {
        _win = window;
        if (window == 'custom') {
          _cFrom = from ?? _rangeFrom;
          _cTo = to ?? _rangeTo;
        }
      }
      if (date != null) _anchor = date;
      if (from != null) _cFrom = from;
      if (to != null) _cTo = to;
      _recomputeRange();
    });
    _load();
  }

  // ── calendar helpers ────────────────────────────────────────
  String get _minMonth => _rangeFrom.substring(0, 7);
  String get _maxMonth =>
      (_rangeTo.compareTo(_today) > 0 ? _today : _rangeTo).substring(0, 7);

  void _stepMonth(int dir) {
    final parts = _calMonth.split('-').map(int.parse).toList();
    final d = DateTime(parts[0], parts[1] + dir, 1);
    final next = '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}';
    if (next.compareTo(_minMonth) >= 0 && next.compareTo(_maxMonth) <= 0) {
      setState(() => _calMonth = next);
    }
  }

  bool get _atLatest => _win == 'custom' || _rangeTo.compareTo(_today) >= 0;

  Future<void> _pickCustomDate({required bool isFrom}) async {
    final cur = isFrom ? _cFrom : _cTo;
    final initial = _isYmd(cur) ? DateTime.parse(cur) : DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(DateTime.now().year - 2),
      lastDate: DateTime(DateTime.now().year + 1, 12, 31),
    );
    if (picked == null) return;
    final s = _ymd(picked);
    _setParams(from: isFrom ? s : _cFrom, to: isFrom ? _cTo : s);
  }

  bool _exporting = false;

  /// Downloads this person's record for the range on screen (Excel or PDF).
  /// Mirrors the web `exportPerson`.
  Future<void> _export(String fmt) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await exportAttendancePerson(
        format: fmt,
        kind: widget.kind,
        profile: _profile,
        rangeLabel: _rangeLabel,
        stats: _stats,
        days: (_stats['days'] as List?)?.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() ??
            const <Map<String, dynamic>>[],
      );
      messenger.showSnackBar(
        SnackBar(content: Text('${fmt == 'xlsx' ? 'Excel' : 'PDF'} record ready.')),
      );
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Download failed. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ════════════════════════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFFAF8F6),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Scaffold(
        backgroundColor: const Color(0xFFFAF8F6),
        appBar: AppBar(title: Text(_backLabel)),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Icon(Icons.error_outline_rounded,
                size: 40, color: AppColors.signalRed),
            const SizedBox(height: 12),
            Text('Could not load this record',
                style: AppTheme.body(
                    size: 16, weight: FontWeight.w700, color: AppColors.ink900)),
            const SizedBox(height: 6),
            Text(_error!,
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 12, color: AppColors.ink500)),
            const SizedBox(height: 16),
            ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Back to reports')),
          ]),
        ),
      );
    }

    final st = _stats;
    final pct = _d(st['pct']);
    final color = _pctColor(pct);

    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F6),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('Attendance — ${_backLabel}'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
          children: [
            _buildHero(color),
            if (!_tracked)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(children: [
                    const Icon(Icons.info_outline_rounded,
                        color: AppColors.gold600, size: 32),
                    const SizedBox(height: 8),
                    Text('Attendance is not recorded for directors yet',
                        textAlign: TextAlign.center,
                        style: AppTheme.body(
                            size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                    const SizedBox(height: 4),
                    Text(
                        'Once director attendance is captured, the calendar, daily record and trends will appear here.',
                        textAlign: TextAlign.center,
                        style: AppTheme.body(
                            size: 12, color: AppColors.ink500)),
                  ]),
                ),
              )
            else ...[
              _buildRangeCard(),
              _buildKpis(st),
              if (_insights.isNotEmpty) _buildInsights(),
              _buildCalendarCard(),
              _buildDayDetailCard(),
              _buildDonutCard(st),
            ],
          ],
        ),
      ),
    );
  }

  // ── HERO ────────────────────────────────────────────────────
  Widget _buildHero(Color color) {
    final name = _s(_profile['name']);
    final code = _s(_profile['code']);
    final extra = _s(_profile['extra']);
    final tags = [
      _s(_profile['college']),
      _s(_profile['branch']),
      _s(_profile['department']),
    ].where((t) => t.isNotEmpty).toList();
    final status = _s(_profile['status']);
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0D1B33), Color(0xFF1A2C50)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 72,
                height: 72,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(colors: [
                    color,
                    color.withValues(alpha: 0.4),
                    color,
                  ]),
                ),
                child: Container(
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFE2B65B),
                  ),
                  child: Text(
                    initials.isEmpty ? '?' : initials,
                    style: AppTheme.body(
                        size: 22,
                        weight: FontWeight.w700,
                        color: const Color(0xFF0D1B33)),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_backLabel.toUpperCase()} ATTENDANCE',
                        style: AppTheme.body(
                            size: 10,
                            weight: FontWeight.w700,
                            color: const Color(0xFFE2B65B))
                            .copyWith(letterSpacing: 2)),
                    const SizedBox(height: 2),
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(
                            size: 22,
                            weight: FontWeight.w700,
                            color: Colors.white)),
                    if (code.isNotEmpty || extra.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                            [code, extra]
                                .where((x) => x.isNotEmpty)
                                .join(' | '),
                            style: AppTheme.body(
                                size: 11,
                                color: const Color(0xFFE2B65B))),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (tags.isNotEmpty || status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.business_rounded,
                          size: 11, color: Colors.white),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(t,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(
                                size: 11, color: Colors.white)),
                      ),
                    ]),
                  ),
                if (status.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    child: Text(status,
                        style:
                            AppTheme.body(size: 11, color: Colors.white)),
                  ),
              ]),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Ring(
                value: _d(_stats['pct']) ?? 0,
                size: 90,
                stroke: 8,
                track: Colors.white.withValues(alpha: 0.14),
                color: color,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(
                    _d(_stats['pct']) == null
                        ? '—'
                        : '${(_d(_stats['pct'])!).round()}',
                    style: AppTheme.body(
                        size: 22,
                        weight: FontWeight.w700,
                        color: Colors.white),
                  ),
                  Text('%',
                      style: AppTheme.body(
                          size: 10, color: Colors.white.withValues(alpha: 0.65))),
                ]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pctWord(_d(_stats['pct'])),
                      style: AppTheme.body(
                          size: 15,
                          weight: FontWeight.w700,
                          color: Colors.white),
                    ),
                    Text(_rangeLabel,
                        style: AppTheme.body(
                            size: 11,
                            color: Colors.white.withValues(alpha: 0.65))),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, children: [
                      _heroBtn(
                        icon: Icons.grid_on_rounded,
                        label: 'Excel',
                        onTap: _tracked && !_exporting ? () => _export('xlsx') : null,
                      ),
                      _heroBtn(
                        icon: Icons.picture_as_pdf_outlined,
                        label: 'PDF',
                        gold: true,
                        onTap: _tracked && !_exporting ? () => _export('pdf') : null,
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroBtn({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool gold = false,
  }) {
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Material(
        color: gold ? const Color(0xFFE2B65B) : Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(99),
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 13,
                  color: gold ? const Color(0xFF0D1B33) : Colors.white),
              const SizedBox(width: 5),
              Text(label,
                  style: AppTheme.body(
                      size: 11,
                      weight: FontWeight.w600,
                      color: gold ? const Color(0xFF0D1B33) : Colors.white)),
            ]),
          ),
        ),
      ),
    );
  }

  // ── RANGE CARD ──────────────────────────────────────────────
  Widget _buildRangeCard() {
    const windows = [
      ('weekly', 'Week'),
      ('monthly', 'Month'),
      ('quarterly', 'Quarter'),
      ('annual', 'Year'),
      ('custom', 'Custom'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x11000000)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final w in windows)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: GestureDetector(
                          onTap: () => _setParams(window: w.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: _win == w.$1 ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                              boxShadow: _win == w.$1
                                  ? [
                                      BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.06),
                                          blurRadius: 3,
                                          offset: const Offset(0, 1))
                                    ]
                                  : null,
                            ),
                            child: Text(w.$2,
                                style: AppTheme.body(
                                    size: 12.5,
                                    weight: _win == w.$1
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: _win == w.$1
                                        ? AppColors.ink900
                                        : AppColors.ink500)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_win == 'custom')
              Row(children: [
                Expanded(
                  child: _dateField(
                      label: 'From',
                      value: _cFrom,
                      onTap: () => _pickCustomDate(isFrom: true)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _dateField(
                      label: 'To',
                      value: _cTo,
                      onTap: () => _pickCustomDate(isFrom: false)),
                ),
              ])
            else
              Row(children: [
                _navArrow(Icons.chevron_left_rounded,
                    () => _setParams(
                        date: _shiftAnchor(_win, _anchor.isEmpty ? _rangeTo : _anchor, -1))),
                Expanded(
                  child: Text(_rangeLabel,
                      textAlign: TextAlign.center,
                      style: AppTheme.body(
                          size: 14,
                          weight: FontWeight.w700,
                          color: AppColors.ink900)),
                ),
                _navArrow(Icons.chevron_right_rounded,
                    _atLatest
                        ? null
                        : () => _setParams(
                            date: _shiftAnchor(_win, _anchor.isEmpty ? _rangeTo : _anchor, 1))),
                if (!_atLatest)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: TextButton(
                      onPressed: () => _setParams(date: _today),
                      child: const Text('Now'),
                    ),
                  ),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _dateField({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xFFD1D5DB)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            const Icon(Icons.calendar_today_rounded,
                size: 14, color: AppColors.ink500),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label.toUpperCase(),
                      style: AppTheme.body(
                          size: 9, color: AppColors.ink500)),
                  Text(value.isEmpty ? 'Select' : value,
                      style: AppTheme.body(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: AppColors.ink900)),
                ],
              ),
            ),
          ]),
        ),
      );

  Widget _navArrow(IconData icon, VoidCallback? onTap) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0x11000000)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon,
                size: 16,
                color: onTap == null ? AppColors.ink400 : AppColors.ink900),
          ),
        ),
      );

  // ── KPI TILES ───────────────────────────────────────────────
  Widget _buildKpis(Map<String, dynamic> st) {
    final color = _pctColor(_d(st['pct']));
    final subjectWord = widget.kind == 'teacher' ? 'classes taken' : 'classes attended';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.55,
        children: [
          _kpiTile(
            icon: Icons.trending_up_rounded,
            label: 'Attendance',
            value: _pct(_d(st['pct'])),
            color: color,
            sub: '${_i(st['workingDays'])} working days',
          ),
          _kpiTile(
            icon: Icons.check_circle_outline_rounded,
            label: 'Present',
            value: '${_i(st['present'])}',
            color: AppColors.signalGreen,
            sub: _i(st['half']) > 0
                ? '+ ${_i(st['half'])} half day${_i(st['half']) > 1 ? "s" : ""}'
                : 'full days',
          ),
          _kpiTile(
            icon: Icons.person_off_outlined,
            label: 'Absent',
            value: '${_i(st['absent'])}',
            color: _i(st['absent']) > 0 ? AppColors.signalRed : AppColors.ink900,
            sub: _i(st['longestAbsent']) > 1
                ? 'longest run ${_i(st['longestAbsent'])} days'
                : 'unexcused days',
          ),
          _kpiTile(
            icon: Icons.flight_takeoff_rounded,
            label: 'Leave',
            value: '${_i(st['leave'])}',
            color: AppColors.gold600,
            sub: '${_i(st['weekOff'])} week offs, ${_i(st['holiday'])} holidays',
          ),
          _kpiTile(
            icon: Icons.layers_outlined,
            label: 'Periods',
            value: _i(st['periodsTotal']) > 0
                ? '${_i(st['periodsAttended'])}/${_i(st['periodsTotal'])}'
                : '—',
            sub: _d(st['periodPct']) != null
                ? '${_pct(_d(st['periodPct']))} $subjectWord'
                : 'no periods marked',
          ),
          _kpiTile(
            icon: Icons.timer_outlined,
            label: 'Late periods',
            value: '${_i(st['late'])}',
            color: _i(st['late']) > 0 ? AppColors.gold600 : AppColors.ink900,
            sub: '${_i(st['minsLate'])} minutes lost',
          ),
          _kpiTile(
            icon: Icons.local_fire_department_rounded,
            label: 'Current streak',
            value: '${(st['streak'] as Map)['current']}d',
            color: AppColors.signalGreen,
            sub: 'working days present in a row',
          ),
          _kpiTile(
            icon: Icons.auto_awesome_rounded,
            label: 'Best streak',
            value: '${(st['streak'] as Map)['best']}d',
            sub: 'in this range',
          ),
        ],
      ),
    );
  }

  Widget _kpiTile({
    required IconData icon,
    required String label,
    required String value,
    required String sub,
    Color? color,
  }) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x11000000)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF0D1B33),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 13, color: const Color(0xFFE2B65B)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(
                        size: 10.5, color: AppColors.ink500)),
              ),
            ]),
            const Spacer(),
            Text(value,
                style: AppTheme.body(
                    size: 20,
                    weight: FontWeight.w700,
                    color: color ?? AppColors.ink900)),
            const SizedBox(height: 2),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 10, color: AppColors.ink500)),
          ],
        ),
      );

  // ── INSIGHTS ────────────────────────────────────────────────
  Widget _buildInsights() {
    const toneColors = {
      'up': AppColors.signalGreen,
      'warn': AppColors.signalAmber,
      'info': const Color(0xFF21B5B8),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(children: [
        for (final x in _insights)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x11000000)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: toneColors[x.$1] ?? AppColors.ink400,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(x.$2,
                        style: AppTheme.body(
                            size: 12.5, color: AppColors.ink900)),
                  ),
                ],
              ),
            ),
          ),
      ]),
    );
  }

  // ── CALENDAR ────────────────────────────────────────────────
  Widget _buildCalendarCard() {
    final y = int.parse(_calMonth.substring(0, 4));
    final m = int.parse(_calMonth.substring(5, 7));
    final first = DateTime(y, m, 1);
    final lead = first.weekday % 7; // Sun = 0
    final dim = DateTime(y, m + 1, 0).day;
    final cells = <String?>[
      ...List<String?>.filled(lead, null),
      ...List.generate(
          dim, (i) => '$y-${m.toString().padLeft(2, '0')}-${(i + 1).toString().padLeft(2, '0')}'),
    ];
    const headers = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x11000000)),
        ),
        child: Column(children: [
          Row(children: [
            _navArrow(Icons.chevron_left_rounded,
                _calMonth.compareTo(_minMonth) <= 0 ? null : () => _stepMonth(-1)),
            Expanded(
              child: Text('${_monthName(m)} $y',
                  textAlign: TextAlign.center,
                  style: AppTheme.body(
                      size: 14,
                      weight: FontWeight.w700,
                      color: AppColors.ink900)),
            ),
            _navArrow(Icons.chevron_right_rounded,
                _calMonth.compareTo(_maxMonth) >= 0 ? null : () => _stepMonth(1)),
          ]),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final h in headers)
                Expanded(
                  child: Text(h,
                      textAlign: TextAlign.center,
                      style: AppTheme.body(
                          size: 9,
                          weight: FontWeight.w600,
                          color: AppColors.ink400)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              childAspectRatio: 0.92,
            ),
            itemCount: cells.length,
            itemBuilder: (_, i) {
              final d = cells[i];
              if (d == null) return const SizedBox.shrink();
              final rec = _dayMap[d];
              final future = d.compareTo(_today) > 0;
              final outside =
                  d.compareTo(_rangeFrom) < 0 || d.compareTo(_rangeTo) > 0;
              final c = rec != null ? _statusTone(_s(rec['s'])) : const Color(0xFFCFC9C3);
              final att = rec != null ? _attendedCount(rec) : 0;
              final total = rec != null ? _maps(rec['periods']).length : 0;
              final isSel = _selected == d;
              return Opacity(
                opacity: future ? 0.35 : (outside ? 0.55 : 1),
                child: InkWell(
                  onTap: future ? null : () => setState(() => _selected = d),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: rec != null && !future
                          ? c.withValues(alpha: 0.12)
                          : const Color(0xFFFAF8F6),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSel
                            ? const Color(0xFF0D1B33)
                            : (rec != null && !future
                                ? c.withValues(alpha: 0.4)
                                : const Color(0xFFECE8E4)),
                        width: isSel ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${int.parse(d.substring(8))}',
                            style: AppTheme.body(
                                size: 11,
                                weight: FontWeight.w700,
                                color: rec != null && !future
                                    ? c
                                    : AppColors.ink400)),
                        const Spacer(),
                        if (rec != null && !future && total > 0)
                          Text('$att/$total',
                              style: AppTheme.body(
                                  size: 8.5, color: AppColors.ink500)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final s in const [
              'Present',
              'Half Day',
              'Paid Leave',
              'Unpaid Leave',
              'Absent',
              'Week Off',
              'Holiday',
            ])
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        color: _statusTone(s),
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 4),
                Text(s,
                    style: AppTheme.body(
                        size: 10, color: AppColors.ink500)),
              ]),
          ]),
        ]),
      ),
    );
  }

  // ── DAY DETAIL ──────────────────────────────────────────────
  Widget _buildDayDetailCard() {
    final day = _dayMap[_selected];
    final date = _selected;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x11000000)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.access_time_rounded,
                  size: 15, color: AppColors.ink500),
              const SizedBox(width: 6),
              Text('Selected day',
                  style:
                      AppTheme.body(size: 11, color: AppColors.ink500)),
            ]),
            const SizedBox(height: 8),
            if (date.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text('Pick a day on the calendar',
                      style:
                          AppTheme.body(size: 12, color: AppColors.ink400)),
                ),
              )
            else if (day == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_fmtLong(date),
                          style: AppTheme.body(
                              size: 14,
                              weight: FontWeight.w700,
                              color: AppColors.ink900)),
                      const SizedBox(height: 2),
                      Text(
                          '${_fmtWeekday(date)} — no attendance record for this day.',
                          style: AppTheme.body(
                              size: 12, color: AppColors.ink500)),
                    ]),
              )
            else
              _buildDayBody(day, date),
          ],
        ),
      ),
    );
  }

  Widget _buildDayBody(Map<String, dynamic> day, String date) {
    final s = _s(day['s']);
    final c = _statusTone(s);
    final periods = _maps(day['periods']);
    final first = _s(day['in']).isNotEmpty
        ? _s(day['in'])
        : (periods.isNotEmpty ? _s(periods.first['t']) : '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_fmtLong(date),
                    style: AppTheme.body(
                        size: 15,
                        weight: FontWeight.w700,
                        color: AppColors.ink900)),
                Text(
                    '${_fmtWeekday(date)}${first.isNotEmpty ? " | first in ${_fmtTime(first)}" : ""}',
                    style: AppTheme.body(
                        size: 11, color: AppColors.ink500)),
              ],
            ),
          ),
          _statusChip(s, c),
        ]),
        if (_s(day['rm']).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Text(_s(day['rm']),
                  style:
                      AppTheme.body(size: 11, color: AppColors.ink500)),
            ),
          ),
        if (periods.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final p in periods)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        color: _statusTone(_s(p['st'])),
                        shape: BoxShape.circle),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                              '${_s(p['p'])}${_s(p['sub']).isNotEmpty ? " | ${_s(p['sub'])}" : ""}',
                              style: AppTheme.body(
                                  size: 12.5,
                                  weight: FontWeight.w600,
                                  color: AppColors.ink900)),
                        ),
                        _statusChip(_s(p['st']), _statusTone(_s(p['st']))),
                      ]),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [
                            _i(p['late']) > 0
                                ? '${_i(p['late'])} min late'
                                : '',
                            _s(p['room']),
                            _s(p['by']).isNotEmpty
                                ? 'marked by ${_s(p['by'])}'
                                : '',
                            _s(p['t']).isNotEmpty ? _fmtTime(p['t']) : '',
                            p['sp'] == true ? 'special class' : '',
                            p['sb'] == true ? 'substitute' : '',
                            _s(p['rm']),
                          ].where((s) => s.isNotEmpty).join(' | ').ifEmpty('No extra details'),
                          style: AppTheme.body(
                              size: 10.5, color: AppColors.ink500),
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('No periods were scheduled on this day.',
                style:
                    AppTheme.body(size: 12, color: AppColors.ink500)),
          ),
      ],
    );
  }

  Widget _statusChip(String label, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: c.withValues(alpha: 0.25)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(label,
              style: AppTheme.body(
                  size: 10.5, weight: FontWeight.w600, color: c)),
        ]),
      );

  // ── DONUT (status mix) ──────────────────────────────────────
  Widget _buildDonutCard(Map<String, dynamic> st) {
    final mix = (st['statusMix'] as List<(String, int, Color)>);
    if (mix.isEmpty) {
      return _emptyCard('Day status', 'No days to show');
    }
    final total = mix.fold<int>(0, (a, b) => a + b.$2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x11000000)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Day status',
              style: AppTheme.body(
                  size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 160,
              height: 160,
              child: CustomPaint(
                painter: _DonutPainter(
                  segments: [for (final s in mix) (s.$2 / total, s.$3)],
                ),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('$total',
                          style: AppTheme.body(
                              size: 22,
                              weight: FontWeight.w700,
                              color: AppColors.ink900)),
                      Text('Working days',
                          style: AppTheme.body(
                              size: 10, color: AppColors.ink500)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 12, runSpacing: 6, children: [
            for (final s in mix)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        color: s.$3,
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 4),
                Text('${s.$1} ',
                    style:
                        AppTheme.body(size: 10.5, color: AppColors.ink500)),
                Text('${s.$2}',
                    style: AppTheme.body(
                        size: 10.5,
                        weight: FontWeight.w700,
                        color: AppColors.ink900)),
              ]),
          ]),
        ]),
      ),
    );
  }

  Widget _emptyCard(String title, String body) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x11000000)),
          ),
          child: Column(children: [
            Text(title,
                style: AppTheme.body(
                    size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
            const SizedBox(height: 6),
            Text(body,
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 11, color: AppColors.ink500)),
          ]),
        ),
      );

  String _pctWord(double? v) {
    if (v == null) return 'No data';
    if (v >= 95) return 'Excellent consistency';
    if (v >= 85) return 'Strong attendance';
    if (v >= 75) return 'Fair attendance';
    return 'Below target';
  }
}

// ════════════════════════════════════════════════════════════════
//  Charts (CustomPaint ring + donut)
// ════════════════════════════════════════════════════════════════
class _Ring extends StatelessWidget {
  final double value;
  final double size;
  final double stroke;
  final Color track;
  final Color color;
  final Widget? child;
  const _Ring({
    required this.value,
    this.size = 90,
    this.stroke = 8,
    required this.track,
    required this.color,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
            value: value, stroke: stroke, track: track, color: color),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final double stroke;
  final Color track;
  final Color color;
  _RingPainter({
    required this.value,
    required this.stroke,
    required this.track,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = (size.width - stroke) / 2;
    final bg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawCircle(center, radius, bg);
    final fg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    final sweep = (value.clamp(0, 100) / 100) * 2 * math.pi;
    canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        fg);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

class _DonutPainter extends CustomPainter {
  final List<(double, Color)> segments; // (fraction, color)
  _DonutPainter({required this.segments});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 10;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = 20.0;
    double start = -math.pi / 2;
    for (final s in segments) {
      final sweep = s.$1 * 2 * math.pi;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = s.$2;
      canvas.drawArc(rect, start + 0.01, sweep - 0.02, false, p);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.segments != segments;
}

// ════════════════════════════════════════════════════════════════
//  Extension for nicer null-safe string joining
// ════════════════════════════════════════════════════════════════
extension _StrX on String {
  String ifEmpty(String alt) => isEmpty ? alt : this;
}