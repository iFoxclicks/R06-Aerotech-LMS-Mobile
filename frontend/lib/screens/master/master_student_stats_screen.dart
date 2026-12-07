import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

// Web-specific import (only used when kIsWeb is true)
import 'package:universal_html/html.dart' as html;

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/student/flutter__async_screen.dart';
import 'master_teacher_student_screens.dart' show MasterStudentDetailScreen;

// ════════════════════════════════════════════════════════════════
//  STUDENT STATISTICS   GET /api/master-dashboard/student-stats
//  Mobile version of the web page (pages/master/StudentStats.jsx).
//  All maths is a port of web studentStats/analytics.js so both show
//  the same numbers: hero + health index, filters, KPI cards, trend,
//  segments, comparison, subjects, engagement, fees, risk drivers,
//  leaderboards and a searchable student directory.
// ════════════════════════════════════════════════════════════════

// ───────────── tiny helpers ─────────────
double? _d(dynamic v) => v is num ? v.toDouble() : null;
int _i(dynamic v) => v is num ? v.toInt() : 0;
String _s(dynamic v) => v == null ? '' : v.toString();
double? _r1(double? v) => v == null ? null : (v * 10).round() / 10;
int? _r0(double? v) => v?.round();

List<Map<String, dynamic>> _maps(dynamic v) =>
    (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

double? _avg(Iterable<double?> xs) {
  final v = xs.whereType<double>().where((x) => !x.isNaN).toList();
  if (v.isEmpty) return null;
  return v.reduce((a, b) => a + b) / v.length;
}

double? _at(dynamic list, int i) {
  if (list is! List || i >= list.length) return null;
  return _d(list[i]);
}

String _num(num v) {
  final s = v.round().toString();
  return s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
}

String _inr(double v) {
  if (v >= 1e7) return '₹${(v / 1e7).toStringAsFixed(2)} Cr';
  if (v >= 1e5) return '₹${(v / 1e5).toStringAsFixed(1)} L';
  return '₹${_num(v)}';
}

// ───────────── palette (same as web) ─────────────
const _green = Color(0xFF179360);
const _blue = Color(0xFF0C6FDA);
const _amber = Color(0xFFFEB013);
const _red = Color(0xFFEF4B5F);
const _teal = Color(0xFF21B5B8);
const _orange = Color(0xFFFD6E0B);
const _grey = Color(0xFFB7B9C6);

const _bands = ['Excelling', 'On Track', 'Needs Attention', 'At Risk'];
const _bandColor = {
  'Excelling': _green,
  'On Track': _blue,
  'Needs Attention': _amber,
  'At Risk': _red,
  'No data': _grey,
};

Color _scoreColor(double? v) {
  if (v == null) return _grey;
  if (v >= 85) return _green;
  if (v >= 70) return _teal;
  if (v >= 55) return _amber;
  return _red;
}

String _healthLabel(int? s) {
  if (s == null) return 'No data';
  if (s >= 85) return 'Excellent';
  if (s >= 70) return 'Healthy';
  if (s >= 50) return 'Needs attention';
  return 'Critical';
}

// ───────────── analytics port ─────────────
String _classify(Map<String, dynamic> s) {
  final sc = _d(s['sc']);
  final at = _d(s['at']);
  if (sc == null && at == null) return 'No data';
  if ((sc != null && sc < 55) || (at != null && at < 65)) return 'At Risk';
  if ((sc != null && sc < 70) || (at != null && at < 75)) return 'Needs Attention';
  if (sc != null && sc >= 85) return 'Excelling';
  return 'On Track';
}

int? _daysSince(dynamic iso) {
  final t = DateTime.tryParse(_s(iso));
  return t == null ? null : DateTime.now().difference(t).inDays;
}

class _Risk {
  final String key;
  final String label;
  final bool Function(Map<String, dynamic>) test;
  const _Risk(this.key, this.label, this.test);
}

final List<_Risk> _riskDefs = [
  _Risk('score', 'Low assessment scores', (s) => _d(s['sc']) != null && _d(s['sc'])! < 55),
  _Risk('attendance', 'Attendance below 75%', (s) => _d(s['at']) != null && _d(s['at'])! < 75),
  _Risk('failed', 'Repeated failed assessments', (s) => _i(s['f']) >= 2 && _i(s['f']) > _i(s['p'])),
  _Risk('dormant', 'No assessment activity in 30+ days', (s) {
    if (s['st'] != 'Active' || _i(s['cp']) >= 100) return false;
    return s['la'] != null ? (_daysSince(s['la']) ?? 0) > 30 : _i(s['ax']) == 0;
  }),
  _Risk('fees', 'Fees less than half paid', (s) {
    final fb = _d(s['fb']) ?? 0;
    return fb > 0 && (_d(s['fp']) ?? 0) / fb < 0.5;
  }),
  _Risk('docs', 'Documents pending verification', (s) => _i(s['dp']) > 0),
];

List<_Risk> _riskReasons(Map<String, dynamic> s) => _riskDefs.where((d) => d.test(s)).toList();

double _riskSeverity(Map<String, dynamic> s) {
  var v = 0.0;
  final sc = _d(s['sc']);
  final at = _d(s['at']);
  if (sc != null) v += math.max(0, 70 - sc);
  if (at != null) v += math.max(0, 80 - at) * 0.8;
  v += _riskReasons(s).length * 4;
  return v;
}

class _F {
  final String college, dept, batch, year, gender, status;
  const _F({this.college = '', this.dept = '', this.batch = '', this.year = '', this.gender = '', this.status = ''});
  _F copy({String? college, String? dept, String? batch, String? year, String? gender, String? status}) => _F(
        college: college ?? this.college,
        dept: dept ?? this.dept,
        batch: batch ?? this.batch,
        year: year ?? this.year,
        gender: gender ?? this.gender,
        status: status ?? this.status,
      );
  int get count => [college, dept, batch, year, gender, status].where((e) => e.isNotEmpty).length;
}

class _Pt {
  final String month;
  final double? score;
  final double? att;
  const _Pt(this.month, this.score, this.att);
}

class _Bucket {
  final String label;
  final Color color;
  final int count;
  const _Bucket(this.label, this.color, this.count);
}

class _Cmp {
  final String id, name;
  final int count, atRisk;
  final double? score, attendance, pass, riskPct;
  const _Cmp(this.id, this.name, this.count, this.score, this.attendance, this.pass, this.atRisk, this.riskPct);
}

class _Subj {
  final String name;
  final int students;
  final int score;
  final int? passRate;
  const _Subj(this.name, this.students, this.score, this.passRate);
}

class _Brief {
  final String tone, text;
  const _Brief(this.tone, this.text);
}

class _Stats {
  late List<Map<String, dynamic>> rows;
  int n = 0, total = 0, active = 0;
  Map<String, int> bandCount = {};
  double? avgScore, avgAtt, passRate, collection, deltaScore, deltaAtt;
  int? avgCompletion, firstTry;
  double billed = 0, paid = 0;
  List<_Pt> trend = [];
  List<double?> admissions = [];
  int thisMonthAdm = 0, lastMonthAdm = 0;
  List<_Bucket> scoreBands = [], attBands = [], engagement = [], feeSplit = [], drivers = [];
  String level = 'college';
  List<_Cmp> comparison = [];
  List<_Subj> subjects = [];
  List<Map<String, dynamic>> top = [], watch = [];
  int? health;
  List<_Brief> briefing = [];
}

_Stats _compute(Map<String, dynamic> data, _F f) {
  final all = _maps(data['students']);
  final rows = all
      .where((s) =>
          (f.college.isEmpty || _s(s['c']) == f.college) &&
          (f.dept.isEmpty || _s(s['d']) == f.dept) &&
          (f.batch.isEmpty || _s(s['b']) == f.batch) &&
          (f.year.isEmpty || _s(s['y']) == f.year) &&
          (f.gender.isEmpty || _s(s['g']) == f.gender) &&
          (f.status.isEmpty || _s(s['st']) == f.status))
      .map((s) => {...s, 'band': _classify(s)})
      .toList();

  final months = _maps(data['months']);
  final keys = months.map((m) => _s(m['key'])).toList();
  final labels = months.map((m) => _s(m['label'])).toList();
  final st = _Stats()..rows = rows;
  st.n = rows.length;
  st.total = all.length;

  st.bandCount = {for (final b in [..._bands, 'No data']) b: 0};
  for (final s in rows) {
    st.bandCount[_s(s['band'])] = (st.bandCount[_s(s['band'])] ?? 0) + 1;
  }
  st.active = rows.where((s) => s['st'] == 'Active').length;
  st.avgScore = _r1(_avg(rows.map((s) => _d(s['sc']))));
  st.avgAtt = _r1(_avg(rows.map((s) => _d(s['at']))));
  st.avgCompletion = _r0(_avg(rows.map((s) => _d(s['cp']))));
  final passed = rows.fold<int>(0, (a, s) => a + _i(s['p']));
  final failed = rows.fold<int>(0, (a, s) => a + _i(s['f']));
  st.passRate = (passed + failed) > 0 ? _r1(passed / (passed + failed) * 100) : null;
  st.firstTry = _r0(_avg(rows.map((s) => _d(s['ft']))));
  st.billed = rows.fold<double>(0, (a, s) => a + (_d(s['fb']) ?? 0));
  st.paid = rows.fold<double>(0, (a, s) => a + (_d(s['fp']) ?? 0));
  st.collection = st.billed > 0 ? _r1(st.paid / st.billed * 100) : null;

  // trends
  st.trend = [
    for (var i = 0; i < labels.length; i++)
      _Pt(labels[i], _r1(_avg(rows.map((s) => _at(s['tr'], i)))), _r1(_avg(rows.map((s) => _at(s['ta'], i)))))
  ];
  double? lastTwo(double? Function(_Pt) pick) {
    final v = st.trend.map(pick).whereType<double>().toList();
    return v.length >= 2 ? _r1(v[v.length - 1] - v[v.length - 2]) : null;
  }

  st.deltaScore = lastTwo((p) => p.score);
  st.deltaAtt = lastTwo((p) => p.att);

  // admissions
  String joinKey(dynamic iso) => _s(iso).length >= 7 ? _s(iso).substring(0, 7) : '';
  final adm = [for (final k in keys) rows.where((s) => joinKey(s['jn']) == k).length];
  st.admissions = adm.map((e) => e.toDouble()).toList();
  st.thisMonthAdm = adm.isNotEmpty ? adm.last : 0;
  st.lastMonthAdm = adm.length >= 2 ? adm[adm.length - 2] : 0;

  // distributions
  int between(String k, double from, double to) =>
      rows.where((s) => _d(s[k]) != null && _d(s[k])! >= from && _d(s[k])! < to).length;
  st.scoreBands = [
    _Bucket('Below 40', _red, between('sc', 0, 40)),
    _Bucket('40-54', _orange, between('sc', 40, 55)),
    _Bucket('55-69', _amber, between('sc', 55, 70)),
    _Bucket('70-84', _teal, between('sc', 70, 85)),
    _Bucket('85+', _green, between('sc', 85, 101)),
  ];
  st.attBands = [
    _Bucket('Below 65', _red, between('at', 0, 65)),
    _Bucket('65-74', _amber, between('at', 65, 75)),
    _Bucket('75-84', _teal, between('at', 75, 85)),
    _Bucket('85+', _green, between('at', 85, 101)),
  ];

  // comparison: college → department → batch
  final structure = _maps(data['structure']);
  String Function(String) nameOf = (id) {
    final c = structure.firstWhere((c) => _s(c['id']) == id, orElse: () => {});
    return _s(c['name']).isEmpty ? 'College' : _s(c['name']);
  };
  String Function(Map<String, dynamic>) groupKey = (s) => _s(s['c']);
  st.level = 'college';
  if (f.college.isNotEmpty && f.dept.isEmpty) {
    st.level = 'department';
    groupKey = (s) => _s(s['d']);
    final col = structure.firstWhere((c) => _s(c['id']) == f.college, orElse: () => {});
    nameOf = (id) {
      final d = _maps(col['depts']).firstWhere((d) => _s(d['id']) == id, orElse: () => {});
      return _s(d['name']).isEmpty ? 'Department' : _s(d['name']);
    };
  } else if (f.dept.isNotEmpty) {
    st.level = 'batch';
    groupKey = (s) => _s(s['b']);
    nameOf = (id) {
      final r = rows.firstWhere((s) => _s(s['b']) == id, orElse: () => {});
      return _s(r['bl']).isEmpty ? 'Batch' : _s(r['bl']);
    };
  }
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final s in rows) {
    groups.putIfAbsent(groupKey(s), () => []).add(s);
  }
  st.comparison = groups.entries.map((e) {
    final g = e.value;
    final p = g.fold<int>(0, (a, s) => a + _i(s['p']));
    final fl = g.fold<int>(0, (a, s) => a + _i(s['f']));
    final atRisk = g.where((s) => s['band'] == 'At Risk').length;
    return _Cmp(
      e.key,
      nameOf(e.key),
      g.length,
      _r1(_avg(g.map((s) => _d(s['sc'])))),
      _r1(_avg(g.map((s) => _d(s['at'])))),
      (p + fl) > 0 ? _r1(p / (p + fl) * 100) : null,
      atRisk,
      g.isNotEmpty ? _r1(atRisk / g.length * 100) : 0,
    );
  }).toList();

  // subjects (in scope)
  bool inScope(Map<String, dynamic> r) =>
      (f.college.isEmpty || _s(r['c']) == f.college) &&
      (f.dept.isEmpty || _s(r['d']).isEmpty || _s(r['d']) == f.dept) &&
      (f.year.isEmpty || _s(r['y']).isEmpty || _s(r['y']) == f.year);
  final sub = <String, Map<String, dynamic>>{};
  for (final r in _maps(data['subjects']).where(inScope)) {
    final cur = sub.putIfAbsent(_s(r['id']), () => {'name': _s(r['name']), 'sum': 0.0, 'n': 0, 'pass': 0, 'res': 0});
    cur['sum'] = (cur['sum'] as double) + (_d(r['sum']) ?? 0);
    cur['n'] = (cur['n'] as int) + _i(r['n']);
    cur['pass'] = (cur['pass'] as int) + _i(r['pass']);
    cur['res'] = (cur['res'] as int) + _i(r['res']);
  }
  st.subjects = sub.values
      .where((s) => (s['n'] as int) > 0)
      .map((s) => _Subj(
            s['name'] as String,
            s['n'] as int,
            ((s['sum'] as double) / (s['n'] as int)).round(),
            (s['res'] as int) > 0 ? ((s['pass'] as int) / (s['res'] as int) * 100).round() : null,
          ))
      .toList();

  // engagement
  int? idle(Map<String, dynamic> s) => s['la'] != null ? _daysSince(s['la']) : null;
  st.engagement = [
    _Bucket('Active this week', _green, rows.where((s) => idle(s) != null && idle(s)! <= 7).length),
    _Bucket('Active this month', _teal, rows.where((s) => idle(s) != null && idle(s)! > 7 && idle(s)! <= 30).length),
    _Bucket('Quiet 30+ days', _amber, rows.where((s) => idle(s) != null && idle(s)! > 30).length),
    _Bucket('Never attempted', _grey, rows.where((s) => _i(s['ax']) == 0).length),
  ];

  // fees
  String feeState(Map<String, dynamic> s) {
    final fb = _d(s['fb']) ?? 0, fp = _d(s['fp']) ?? 0;
    return fb <= 0 ? 'none' : fp >= fb ? 'paid' : fp > 0 ? 'partial' : 'due';
  }

  st.feeSplit = [
    _Bucket('Fully paid', _green, rows.where((s) => feeState(s) == 'paid').length),
    _Bucket('Part paid', _amber, rows.where((s) => feeState(s) == 'partial').length),
    _Bucket('Nothing paid', _red, rows.where((s) => feeState(s) == 'due').length),
  ];

  // risk drivers
  st.drivers = (_riskDefs.map((d) => _Bucket(d.label, _red, rows.where(d.test).length)).toList()
    ..sort((a, b) => b.count.compareTo(a.count)));

  // leaderboards
  final scored = rows.where((s) => _d(s['sc']) != null).toList()
    ..sort((a, b) {
      final c = _d(b['sc'])!.compareTo(_d(a['sc'])!);
      return c != 0 ? c : (_d(b['at']) ?? 0).compareTo(_d(a['at']) ?? 0);
    });
  st.top = scored.take(5).toList();
  st.watch = (rows.where((s) => s['band'] == 'At Risk').toList()
        ..sort((a, b) => _riskSeverity(b).compareTo(_riskSeverity(a))))
      .take(8)
      .toList();

  // health index
  final parts = <List<double>>[];
  if (st.avgScore != null) parts.add([st.avgScore!, 30]);
  if (st.avgAtt != null) parts.add([st.avgAtt!, 30]);
  if (st.passRate != null) parts.add([st.passRate!, 15]);
  parts.add([(st.avgCompletion ?? 0).toDouble(), 10]);
  if (st.collection != null) parts.add([st.collection!, 15]);
  final wsum = parts.fold<double>(0, (a, p) => a + p[1]);
  st.health = st.n > 0
      ? (parts.fold<double>(0, (a, p) => a + p[0] * p[1]) / (wsum == 0 ? 1 : wsum)).round()
      : null;

  // briefing
  final atRisk = st.bandCount['At Risk'] ?? 0;
  if (st.n > 0 && atRisk > 0) {
    st.briefing.add(_Brief('warn',
        '$atRisk student${atRisk == 1 ? ' is' : 's are'} at risk (${_r1(atRisk / st.n * 100)}% of this view)'));
  }
  if (st.deltaAtt != null) {
    st.briefing.add(_Brief(st.deltaAtt! >= 0 ? 'up' : 'down',
        'Attendance ${st.deltaAtt! >= 0 ? 'rose' : 'fell'} ${st.deltaAtt!.abs()} pts month on month'));
  }
  if (st.deltaScore != null) {
    st.briefing.add(_Brief(st.deltaScore! >= 0 ? 'up' : 'down',
        'Average score ${st.deltaScore! >= 0 ? 'improved' : 'slipped'} ${st.deltaScore!.abs()} pts on last month'));
  }
  final pending = _maps(data['leaves'])
      .where((r) => (f.college.isEmpty || _s(r['c']) == f.college) && _s(r['s']) == 'Pending')
      .fold<int>(0, (a, r) => a + _i(r['n']));
  if (pending > 0) {
    st.briefing.add(_Brief('warn', '$pending leave request${pending == 1 ? '' : 's'} still pending'));
  }
  if (st.comparison.length > 1) {
    final withScore = st.comparison.where((c) => c.score != null).toList()
      ..sort((a, b) => b.score!.compareTo(a.score!));
    if (withScore.isNotEmpty) {
      st.briefing.add(_Brief('up', '${withScore.first.name} leads on average score at ${withScore.first.score}%'));
    }
  }
  return st;
}

String _toCsv(List<Map<String, dynamic>> rows, List<Map<String, dynamic>> structure) {
  String cName(String id) => _s(structure.firstWhere((c) => _s(c['id']) == id, orElse: () => {})['name']);
  String dName(String c, String d) {
    final col = structure.firstWhere((x) => _s(x['id']) == c, orElse: () => {});
    return _s(_maps(col['depts']).firstWhere((x) => _s(x['id']) == d, orElse: () => {})['name']);
  }

  String esc(dynamic v) => '"${_s(v).replaceAll('"', '""')}"';
  const head = [
    'Name', 'Roll', 'College', 'Department', 'Batch', 'Year', 'Semester', 'Status', 'Segment', 'Avg score %',
    'Attendance %', 'Course completion %', 'Assessments passed', 'Assessments failed', 'Fees billed', 'Fees paid',
  ];
  final lines = rows.map((s) => [
        s['n'], s['r'], cName(_s(s['c'])), dName(_s(s['c']), _s(s['d'])), s['bl'], s['y'], s['s'], s['st'],
        s['band'] ?? _classify(s), s['sc'], s['at'], s['cp'], s['p'], s['f'], s['fb'], s['fp'],
      ].map(esc).join(','));
  return [head.map(esc).join(','), ...lines].join('\n');
}

// ════════════════════════════════════════════════════════════════
//  Screen
// ════════════════════════════════════════════════════════════════
class MasterStudentStatsScreen extends StatelessWidget {
  const MasterStudentStatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<Map<String, dynamic>>(
      loader: ApiService.getMasterStudentStats,
      errorMessage: 'Could not load student statistics. Pull down to retry.',
      builder: (ctx, data, reload) => _StatsView(data: data, onRefresh: reload),
    );
  }
}

class _StatsView extends StatefulWidget {
  final Map<String, dynamic> data;
  final VoidCallback onRefresh;
  const _StatsView({required this.data, required this.onRefresh});

  @override
  State<_StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends State<_StatsView> {
  static const _pageSize = 12;

  _F _f = const _F();
  bool _filtersOpen = false;
  String _band = '';
  String _sort = 'rank';
  String _cmpMetric = 'score';
  bool _weak = true;
  int _shown = _pageSize;
  bool _exporting = false;
  final TextEditingController _search = TextEditingController();
  final GlobalKey _dirKey = GlobalKey();
  final ScrollController _scroll = ScrollController();
  int _dirTotal = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  // Infinite scroll: load the next page of students when near the bottom.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400 && _shown < _dirTotal) {
      setState(() => _shown += _pageSize);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _setF(_F f) => setState(() {
        _f = f;
        _shown = _pageSize;
      });

  void _resetAll() {
    _search.clear();
    setState(() {
      _f = const _F();
      _band = '';
      _shown = _pageSize;
    });
  }

  void _openStudent(Map<String, dynamic> s) {
    final id = _s(s['i']);
    if (id.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MasterStudentDetailScreen(studentId: id)));
  }

  /// Writes the current directory to a real .csv file and opens the
  /// system share sheet. Falls back to a snackbar on failure.
  Future<void> _exportCsv(
    List<Map<String, dynamic>> dir,
    List<Map<String, dynamic>> structure,
  ) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final csv = _toCsv(dir, structure);
      if (!mounted) return;

      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final filename = 'student_statistics_$stamp.csv';

      if (kIsWeb) {
        // Web: Use blob download
        final blob = html.Blob([csv], 'text/csv');
        final url = html.Url.createObjectUrlFromBlob(blob);
        final anchor = html.AnchorElement(href: url)
          ..setAttribute('download', filename)
          ..click();
        html.Url.revokeObjectUrl(url);

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Downloaded ${dir.length} student${dir.length == 1 ? '' : 's'}')),
        );
      } else {
        // Mobile: Persist to a temp file, then share it.
        final tmp = await getTemporaryDirectory();
        final file = File('${tmp.path}/$filename');
        await file.writeAsString(csv, flush: true);

        if (!mounted) return;

        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'text/csv', name: filename)],
          subject: 'Student statistics (${dir.length} students)',
          text: 'CSV export from the Student Statistics screen.',
        );

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported ${dir.length} student${dir.length == 1 ? '' : 's'}')),
        );
      }
    } catch (e, st) {
      debugPrint('CSV export failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data['hasData'] != true) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: const [
          PageHeader(
            eyebrow: 'Insights',
            title: 'Student Statistics',
            description: 'Enrollment, attendance and academic health across colleges.',
          ),
          EmptyState(
            icon: Icons.groups_outlined,
            title: 'No student data yet',
            subtitle: 'Statistics appear once students are enrolled.',
          ),
        ],
      );
    }

    final structure = _maps(data['structure']);
    final all = _maps(data['students']);
    final s = _compute(data, _f);

    // dropdown options
    final colOpts = [for (final c in structure) MapEntry(_s(c['id']), _s(c['name']))];
    final deptOpts = <MapEntry<String, String>>[];
    for (final c in structure.where((c) => _f.college.isEmpty || _s(c['id']) == _f.college)) {
      for (final d in _maps(c['depts'])) {
        deptOpts.add(MapEntry(_s(d['id']), _f.college.isNotEmpty ? _s(d['name']) : '${_s(d['name'])} · ${_s(c['name'])}'));
      }
    }
    final batchMap = <String, String>{};
    for (final c in structure.where((c) => _f.college.isEmpty || _s(c['id']) == _f.college)) {
      for (final d in _maps(c['depts']).where((d) => _f.dept.isEmpty || _s(d['id']) == _f.dept)) {
        for (final b in _maps(d['batches'])) {
          batchMap[_s(b['id'])] = _s(b['label']);
        }
      }
    }
    final years = (all.map((e) => _s(e['y'])).where((y) => y.isNotEmpty).toSet().toList()..sort())
        .map((y) => MapEntry(y, 'Year $y'))
        .toList();

    String scope() {
      final bits = <String>[];
      final c = colOpts.where((e) => e.key == _f.college);
      if (c.isNotEmpty) bits.add(c.first.value);
      final d = deptOpts.where((e) => e.key == _f.dept);
      if (d.isNotEmpty) bits.add(d.first.value);
      if (_f.batch.isNotEmpty && batchMap[_f.batch] != null) bits.add(batchMap[_f.batch]!);
      if (_f.year.isNotEmpty) bits.add('Year ${_f.year}');
      return bits.isEmpty ? 'All colleges' : bits.join(' / ');
    }

    // directory
    final q = _search.text.trim().toLowerCase();
    final dir = s.rows
        .where((r) =>
            (_band.isEmpty || r['band'] == _band) &&
            (q.isEmpty || _s(r['n']).toLowerCase().contains(q) || _s(r['r']).toLowerCase().contains(q)))
        .toList();
    _dirTotal = dir.length;
    int cmpNum(num? a, num? b, {bool nullsLast = true}) {
      if (a == null && b == null) return 0;
      if (a == null) return nullsLast ? 1 : -1;
      if (b == null) return nullsLast ? -1 : 1;
      return a.compareTo(b);
    }

    dir.sort((a, b) {
      switch (_sort) {
        case 'low':
          return cmpNum(_d(a['sc']), _d(b['sc']));
        case 'att':
          return cmpNum(_d(a['at']), _d(b['at']));
        case 'risk':
          return _riskSeverity(b).compareTo(_riskSeverity(a));
        case 'name':
          return _s(a['n']).compareTo(_s(b['n']));
        default:
          final c = cmpNum(_d(b['sc']), _d(a['sc']));
          return c != 0 ? c : (_d(b['at']) ?? 0).compareTo(_d(a['at']) ?? 0);
      }
    });

    final atRisk = s.bandCount['At Risk'] ?? 0;
    final rowsOut = <Widget>[
      _Hero(
        stats: s,
        scope: scope(),
        exporting: _exporting,
        onRefresh: widget.onRefresh,
        onExport: () => _exportCsv(dir, structure),
      ),
      _filtersCard(colOpts, deptOpts, batchMap, years),
    ];

    if (s.n == 0) {
      rowsOut.add(const EmptyState(
        icon: Icons.inbox_outlined,
        title: 'No students match these filters',
        subtitle: 'Widen the filters or reset them to see everyone.',
      ));
    } else {
      rowsOut.addAll([
        _kpiGrid(s, atRisk),
        if (s.top.isNotEmpty) _topPanel(s),
        _watchPanel(s),
        _directoryPanel(s, dir),
      ]);
    }

    return ListView.separated(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      itemCount: rowsOut.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (_, i) => rowsOut[i],
    );
  }


  // ───────────── filters ─────────────
  Widget _filtersCard(List<MapEntry<String, String>> colOpts, List<MapEntry<String, String>> deptOpts,
      Map<String, String> batchMap, List<MapEntry<String, String>> years) {
    final count = _f.count;
    Widget pick(String label, String value, List<MapEntry<String, String>> opts, String placeholder,
        ValueChanged<String> onChanged) {
      final valid = value.isEmpty || opts.any((o) => o.key == value);
      return Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(),
              style: AppTheme.mono(size: 9.5, weight: FontWeight.w500, color: AppColors.ink500)),
          const SizedBox(height: 6),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppTheme.adapt(AppColors.surface0),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.adapt(AppColors.surface200)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: valid ? value : '',
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                style: AppTheme.body(size: 12.5, color: AppColors.ink900),
                items: [
                  DropdownMenuItem(value: '', child: Text(placeholder, overflow: TextOverflow.ellipsis)),
                  for (final o in opts) DropdownMenuItem(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => onChanged(v ?? ''),
              ),
            ),
          ),
        ]),
      );
    }

    final batchOpts = batchMap.entries.map((e) => MapEntry(e.key, e.value)).toList();
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _filtersOpen = !_filtersOpen),
              child: Row(children: [
                const Icon(Icons.tune_rounded, size: 17, color: AppColors.gold600),
                const SizedBox(width: 8),
                Text('Filters', style: AppTheme.body(size: 14, weight: FontWeight.w600, color: AppColors.ink900)),
                if (count > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: AppColors.navy900, borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.center,
                    child: Text('$count', style: AppTheme.body(size: 10, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ],
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _filtersOpen ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppColors.ink500),
                ),
              ]),
            ),
          ),
          TextButton.icon(
            onPressed: (count == 0 && _band.isEmpty) ? null : _resetAll,
            icon: const Icon(Icons.restart_alt_rounded, size: 15),
            label: const Text('Reset'),
            style: TextButton.styleFrom(foregroundColor: AppColors.ink600, textStyle: AppTheme.body(size: 12, weight: FontWeight.w600)),
          ),
        ]),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 200),
          crossFadeState: _filtersOpen ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          firstChild: const SizedBox(width: double.infinity),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(children: [
              Row(children: [
                pick('College', _f.college, colOpts, 'All colleges',
                    (v) => _setF(_f.copy(college: v, dept: '', batch: ''))),
                const SizedBox(width: 10),
                pick('Department', _f.dept, deptOpts, 'All departments', (v) => _setF(_f.copy(dept: v, batch: ''))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                pick('Batch', _f.batch, batchOpts, 'All batches', (v) => _setF(_f.copy(batch: v))),
                const SizedBox(width: 10),
                pick('Year', _f.year, years, 'All years', (v) => _setF(_f.copy(year: v))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                pick('Gender', _f.gender,
                    const [MapEntry('M', 'Male'), MapEntry('F', 'Female'), MapEntry('O', 'Other')], 'All genders',
                    (v) => _setF(_f.copy(gender: v))),
                const SizedBox(width: 10),
                pick('Status', _f.status, const [MapEntry('Active', 'Active'), MapEntry('Inactive', 'Inactive')],
                    'Any status', (v) => _setF(_f.copy(status: v))),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  // ───────────── KPI cards ─────────────
  Widget _kpiGrid(_Stats s, int atRisk) {
    final n = s.n;
    final cards = <Widget>[
      _Kpi(
        icon: Icons.groups_outlined,
        label: 'Total students',
        value: n.toDouble(),
        meter: n > 0 ? s.active / n * 100 : 0,
        color: AppColors.iconGold,
        hint: '${_num(n - s.active)} inactive',
      ),
      _Kpi(
        icon: Icons.how_to_reg_outlined,
        label: 'Active',
        value: s.active.toDouble(),
        tone: _green,
        color: _green,
        meter: n > 0 ? s.active / n * 100 : 0,
        hint: '${n > 0 ? (s.active / n * 100).round() : 0}% of this view',
      ),
      _Kpi(
        icon: Icons.gpp_maybe_outlined,
        label: 'At risk',
        value: atRisk.toDouble(),
        tone: _red,
        color: _red,
        meter: n > 0 ? atRisk / n * 100 : 0,
        hint: 'Tap to list them',
        onTap: () {
          setState(() {
            _band = 'At Risk';
            _shown = _pageSize;
          });
          final ctx = _dirKey.currentContext;
          if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 400));
        },
      ),
      _Kpi(
        icon: Icons.event_available_outlined,
        label: 'Avg. attendance',
        value: s.avgAtt,
        decimals: 1,
        suffix: '%',
        delta: s.deltaAtt,
        spark: s.trend.map((t) => t.att).toList(),
        color: _teal,
      ),
      _Kpi(
        icon: Icons.track_changes_rounded,
        label: 'Avg. score',
        value: s.avgScore,
        decimals: 1,
        suffix: '%',
        delta: s.deltaScore,
        spark: s.trend.map((t) => t.score).toList(),
        color: AppColors.gold400,
      ),
      _Kpi(
        icon: Icons.verified_outlined,
        label: 'Assessment pass rate',
        value: s.passRate,
        decimals: 1,
        suffix: '%',
        color: _green,
        meter: s.passRate,
        hint: s.firstTry != null ? '${s.firstTry}% pass on first try' : null,
      ),
      _Kpi(
        icon: Icons.account_balance_wallet_outlined,
        label: 'Fee collection',
        value: s.collection,
        decimals: 1,
        suffix: '%',
        color: _blue,
        meter: s.collection,
        hint: s.billed > 0 ? '${_inr(s.paid)} of ${_inr(s.billed)}' : 'No fees billed',
      ),
      _Kpi(
        icon: Icons.person_add_alt_outlined,
        label: 'Joined this month',
        value: s.thisMonthAdm.toDouble(),
        delta: s.lastMonthAdm > 0 ? ((s.thisMonthAdm - s.lastMonthAdm) / s.lastMonthAdm * 100).roundToDouble() : null,
        spark: s.admissions,
        color: AppColors.iconNavy,
      ),
    ];
    return Column(children: [
      for (var i = 0; i < cards.length; i += 2)
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < cards.length ? 12 : 0),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: cards[i]),
              const SizedBox(width: 12),
              Expanded(child: cards[i + 1]),
            ]),
          ),
        ),
    ]);
  }

  // ───────────── panels ─────────────
  Widget _comparisonPanel(_Stats s) {
    double? val(_Cmp c) => switch (_cmpMetric) {
          'attendance' => c.attendance,
          'pass' => c.pass,
          'risk' => c.riskPct,
          _ => c.score,
        };
    final list = s.comparison.where((c) => val(c) != null).toList()
      ..sort((a, b) => _cmpMetric == 'risk' ? val(a)!.compareTo(val(b)!) : val(b)!.compareTo(val(a)!));
    final levelLabel = s.level == 'college' ? 'colleges' : s.level == 'department' ? 'departments' : 'batches';
    const metrics = [('score', 'Score'), ('attendance', 'Attendance'), ('pass', 'Pass rate'), ('risk', 'At risk')];
    return _Panel(
      eyebrow: 'Comparison',
      title: 'By $levelLabel',
      icon: Icons.bar_chart_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final m in metrics)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(m.$2),
                  selected: _cmpMetric == m.$1,
                  onSelected: (_) => setState(() => _cmpMetric = m.$1),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const _Note('No data for this metric yet.')
        else
          for (final c in list)
            _BarRow(
              label: c.name,
              sub: '${c.count} students',
              value: val(c)!,
              max: 100,
              color: _cmpMetric == 'risk' ? _red : _scoreColor(val(c)),
              trailing: '${val(c)}%',
              onTap: () {
                if (s.level == 'college') {
                  _setF(_f.copy(college: c.id, dept: '', batch: ''));
                } else if (s.level == 'department') {
                  _setF(_f.copy(dept: c.id, batch: ''));
                } else {
                  _setF(_f.copy(batch: c.id));
                }
              },
            ),
      ]),
    );
  }

  Widget _distributionPanel(_Stats s) {
    return _Panel(
      eyebrow: 'Distribution',
      title: 'Scores and attendance',
      icon: Icons.stacked_bar_chart_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('AVERAGE SCORE', style: AppTheme.mono(size: 9.5, color: AppColors.ink500)),
        const SizedBox(height: 6),
        _Buckets(items: s.scoreBands, total: s.n),
        const SizedBox(height: 14),
        Text('ATTENDANCE', style: AppTheme.mono(size: 9.5, color: AppColors.ink500)),
        const SizedBox(height: 6),
        _Buckets(items: s.attBands, total: s.n),
      ]),
    );
  }

  Widget _subjectsPanel(_Stats s) {
    final list = [...s.subjects]..sort((a, b) => _weak ? a.score.compareTo(b.score) : b.score.compareTo(a.score));
    return _Panel(
      eyebrow: 'Curriculum',
      title: _weak ? 'Subjects needing support' : 'Strongest subjects',
      icon: Icons.menu_book_outlined,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ChoiceChip(label: const Text('Weakest'), selected: _weak, onSelected: (_) => setState(() => _weak = true)),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('Strongest'), selected: !_weak, onSelected: (_) => setState(() => _weak = false)),
        ]),
        const SizedBox(height: 10),
        for (final x in list.take(6))
          _BarRow(
            label: x.name,
            sub: '${x.students} students${x.passRate != null ? ' · ${x.passRate}% pass' : ''}',
            value: x.score.toDouble(),
            max: 100,
            color: _scoreColor(x.score.toDouble()),
            trailing: '${x.score}%',
          ),
      ]),
    );
  }

  Widget _engagementFeesPanel(_Stats s) {
    return _Panel(
      eyebrow: 'Engagement and fees',
      title: 'Activity and collection',
      icon: Icons.bolt_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ASSESSMENT ACTIVITY', style: AppTheme.mono(size: 9.5, color: AppColors.ink500)),
        const SizedBox(height: 6),
        _Buckets(items: s.engagement, total: s.n),
        const SizedBox(height: 14),
        Text('FEES', style: AppTheme.mono(size: 9.5, color: AppColors.ink500)),
        const SizedBox(height: 6),
        Row(children: [
          _MiniStat('Billed', _inr(s.billed)),
          const SizedBox(width: 8),
          _MiniStat('Collected', _inr(s.paid), color: _green),
          const SizedBox(width: 8),
          _MiniStat('Due', _inr(math.max(0, s.billed - s.paid)), color: _red),
        ]),
        const SizedBox(height: 8),
        _Buckets(items: s.feeSplit, total: s.n),
      ]),
    );
  }

  Widget _driversPanel(_Stats s) {
    return _Panel(
      eyebrow: 'Risk',
      title: 'What is driving risk',
      icon: Icons.warning_amber_rounded,
      child: _Buckets(items: s.drivers, total: s.n),
    );
  }

  Widget _topPanel(_Stats s) {
    return _Panel(
      eyebrow: 'Leaderboard',
      title: 'Top performers',
      icon: Icons.emoji_events_outlined,
      child: Column(children: _withDividers([
        for (var k = 0; k < s.top.length; k++) _TopTile(rank: k + 1, s: s.top[k], onTap: () => _openStudent(s.top[k])),
      ])),
    );
  }

  Widget _watchPanel(_Stats s) {
    return _Panel(
      eyebrow: 'Watchlist',
      title: 'Students at risk (${s.bandCount['At Risk'] ?? 0})',
      icon: Icons.shield_outlined,
      child: s.watch.isEmpty
          ? const _Note('Nobody is at risk right now.')
          : Column(children: _withDividers([
              for (final w in s.watch)
                _PersonRow(
                  s: w,
                  caption: _riskReasons(w).map((r) => r.label).take(2).join(' · '),
                  onTap: () => _openStudent(w),
                ),
            ])),
    );
  }

  Widget _directoryPanel(_Stats s, List<Map<String, dynamic>> dir) {
    final visible = dir.take(_shown).toList();

    Widget pill(String b) {
      final on = _band == b;
      final c = b.isEmpty ? const Color(0xFF142C57) : (_bandColor[b] ?? _grey);
      final label = b.isEmpty ? 'All' : '$b · ${s.bandCount[b] ?? 0}';
      return GestureDetector(
        onTap: () => setState(() {
          _band = b;
          _shown = _pageSize;
        }),
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? c : c.withOpacity(.07),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? c : c.withOpacity(.33)),
          ),
          child: Text(label,
              style: AppTheme.body(size: 12, weight: FontWeight.w600, color: on ? Colors.white : c)),
        ),
      );
    }

    return Container(
      key: _dirKey,
      child: _Panel(
        eyebrow: 'Directory',
        title: 'All students (${dir.length})',
        icon: Icons.people_alt_outlined,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 46,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() => _shown = _pageSize),
              style: AppTheme.body(size: 13.5, color: AppColors.ink900),
              decoration: InputDecoration(
                hintText: 'Search name or roll number',
                hintStyle: AppTheme.body(size: 13, color: AppColors.ink400),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                filled: true,
                fillColor: const Color(0xFFF6F7F9),
                contentPadding: EdgeInsets.zero,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFF142C57), width: 1.2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 34,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final b in ['', ..._bands]) pill(b),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text(
                dir.isEmpty ? '0 results' : '${visible.length} of ${dir.length}',
                style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: AppColors.ink500),
              ),
            ),
            Text('SORT', style: AppTheme.mono(size: 9.5, color: AppColors.ink500)),
            const SizedBox(width: 8),
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _sort,
                isDense: true,
                style: AppTheme.body(size: 12.5, color: AppColors.ink900),
                items: const [
                  DropdownMenuItem(value: 'rank', child: Text('Score: high to low')),
                  DropdownMenuItem(value: 'low', child: Text('Score: low to high')),
                  DropdownMenuItem(value: 'att', child: Text('Attendance: low to high')),
                  DropdownMenuItem(value: 'risk', child: Text('Most at risk first')),
                  DropdownMenuItem(value: 'name', child: Text('Name A to Z')),
                ],
                onChanged: (v) => setState(() => _sort = v ?? 'rank'),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          if (visible.isEmpty)
            const _Note('No students match.')
          else
            Column(children: _withDividers([
              for (final r in visible) _PersonRow(s: r, onTap: () => _openStudent(r), showBand: true),
            ])),
          if (dir.length > visible.length)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
              ),
            ),
          if (widget.data['truncated'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Showing the first ${_maps(widget.data['students']).length} of ${widget.data['total']} students.',
                  style: AppTheme.body(size: 11, color: AppColors.ink500)),
            ),
        ]),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  Hero (navy gradient, gold count, glass chips, health ring)
// ════════════════════════════════════════════════════════════════
class _Hero extends StatelessWidget {
  final _Stats stats;
  final String scope;
  final VoidCallback onRefresh;
  final VoidCallback onExport;
  final bool exporting;
  const _Hero({
    required this.stats,
    required this.scope,
    required this.onRefresh,
    required this.onExport,
    this.exporting = false,
  });

  static const _tone = {'up': _green, 'down': _red, 'warn': _amber, 'info': _teal};

  Widget _glass({required Widget child, double radius = 16, EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10)}) {
    final white = Colors.white;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: white.withOpacity(0.13)),
      ),
      child: child,
    );
  }

  Widget _chip(String label, int value, Color color) => _glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(label.toUpperCase(),
              style: AppTheme.body(size: 9.5, weight: FontWeight.w500, color: Colors.white.withOpacity(0.55))),
          const SizedBox(height: 2),
          Text(_num(value), style: AppTheme.display(size: 19, weight: FontWeight.w600, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final hl = _healthLabel(s.health);
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.navy950, AppColors.navy800],
          ),
        ),
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _GridPainter())),
          Positioned(
            top: -70,
            right: -60,
            child: Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [AppColors.gold400.withOpacity(0.28), AppColors.gold400.withOpacity(0)]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('INSIGHTS', style: AppTheme.mono(size: 10, weight: FontWeight.w500, color: AppColors.gold300).copyWith(letterSpacing: 2.2)),
              const SizedBox(height: 6),
              Text('Student Statistics',
                  style: AppTheme.display(size: 29, weight: FontWeight.w600, color: Colors.white, height: 1.1)),
              const SizedBox(height: 8),
              Text('$scope. Enrolment, attendance, assessments, fees and risk, in one view.',
                  style: AppTheme.body(size: 12.5, color: Colors.white.withOpacity(0.65), height: 1.4)),
              const SizedBox(height: 20),
              Wrap(spacing: 14, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: [AppColors.gold100, AppColors.gold400]).createShader(r),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: s.n.toDouble()),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => Text(_num(v),
                          style: AppTheme.display(size: 56, weight: FontWeight.w600, color: Colors.white, height: 1)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('students in this view${s.total != s.n ? ' of ${_num(s.total)}' : ''}',
                      style: AppTheme.body(size: 11.5, color: Colors.white.withOpacity(0.6))),
                ]),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  _chip('Active', s.active, Colors.white),
                  const SizedBox(width: 8),
                  _chip('At risk', s.bandCount['At Risk'] ?? 0, const Color(0xFFFF8A98)),
                  const SizedBox(width: 8),
                  _chip('Excelling', s.bandCount['Excelling'] ?? 0, const Color(0xFF6EE0A8)),
                ]),
              ]),
              const SizedBox(height: 18),
              Row(children: [
                _pillButton(Icons.refresh_rounded, 'Refresh', onRefresh, filled: false),
                const SizedBox(width: 8),
                _pillButton(
                  Icons.download_rounded,
                  exporting ? 'Exporting…' : 'Export CSV',
                  exporting ? null : onExport,
                  filled: true,
                  busy: exporting,
                ),
              ]),
              const SizedBox(height: 20),
              _glass(
                radius: 22,
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Row(children: [
                    _Ring(value: (s.health ?? 0).toDouble(), size: 96),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('STUDENT HEALTH INDEX',
                            style: AppTheme.mono(size: 9.5, weight: FontWeight.w500, color: AppColors.gold300).copyWith(letterSpacing: 1.6)),
                        const SizedBox(height: 3),
                        Text(hl, style: AppTheme.display(size: 20, weight: FontWeight.w600, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text('Blend of scores, attendance, pass rate, completion and fee collection.',
                            style: AppTheme.body(size: 11, color: Colors.white.withOpacity(0.55), height: 1.4)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: Colors.white.withOpacity(0.1)),
                  const SizedBox(height: 12),
                  if (s.briefing.isEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Insights appear once data is recorded.',
                          style: AppTheme.body(size: 12, color: Colors.white.withOpacity(0.55))),
                    )
                  else
                    for (final b in s.briefing.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Container(width: 6, height: 6, decoration: BoxDecoration(color: _tone[b.tone], shape: BoxShape.circle)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(b.text,
                                style: AppTheme.body(size: 12.5, color: Colors.white.withOpacity(0.86), height: 1.35)),
                          ),
                        ]),
                      ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _pillButton(IconData icon, String label, VoidCallback? onTap, {required bool filled, bool busy = false}) {
    final disabled = onTap == null;
    return Material(
      color: filled ? AppColors.gold400 : Colors.white.withOpacity(0.10),
      shape: StadiumBorder(side: filled ? BorderSide.none : BorderSide(color: Colors.white.withOpacity(0.15))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: disabled ? null : onTap,
        child: Opacity(
          opacity: disabled ? 0.7 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (busy)
                SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(filled ? AppTheme.onGold : Colors.white),
                  ),
                )
              else
                Icon(icon, size: 15, color: filled ? AppTheme.onGold : Colors.white),
              const SizedBox(width: 7),
              Text(label,
                  style: AppTheme.body(size: 12, weight: FontWeight.w600, color: filled ? AppTheme.onGold : Colors.white)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  final double value;
  final double size;
  const _Ring({required this.value, required this.size});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 100).toDouble()),
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(size: Size(size, size), painter: _RingPainter(v)),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${v.round()}', style: AppTheme.display(size: 28, weight: FontWeight.w600, color: Colors.white, height: 1)),
            const SizedBox(height: 3),
            Text('HEALTH', style: AppTheme.body(size: 8.5, weight: FontWeight.w500, color: Colors.white.withOpacity(0.55))),
          ]),
        ]),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  const _RingPainter(this.value);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withOpacity(0.14);
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: const [AppColors.gold100, AppColors.gold400],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * (value / 100), false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.value != value;
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withOpacity(0.035)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y < size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

// ════════════════════════════════════════════════════════════════
//  Reusable pieces
// ════════════════════════════════════════════════════════════════
class _Kpi extends StatelessWidget {
  final IconData icon;
  final String label;
  final double? value;
  final int decimals;
  final String suffix;
  final double? delta;
  final List<double?>? spark;
  final double? meter;
  final String? hint;
  final Color color;
  final Color? tone;
  final VoidCallback? onTap;
  const _Kpi({
    required this.icon,
    required this.label,
    required this.value,
    this.decimals = 0,
    this.suffix = '',
    this.delta,
    this.spark,
    this.meter,
    this.hint,
    this.color = AppColors.iconGold,
    this.tone,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final v = value;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: AppColors.navy900, borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 17, color: AppColors.gold300),
          ),
          const Spacer(),
          if (delta != null) _DeltaBadge(delta!),
        ]),
        const SizedBox(height: 12),
        Text(label, style: AppTheme.body(size: 11, weight: FontWeight.w500, color: AppColors.ink500)),
        const SizedBox(height: 2),
        v == null
            ? Text('-', style: AppTheme.display(size: 26, weight: FontWeight.w600, color: AppColors.ink400))
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: v),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, x, __) => Text(
                  '${decimals > 0 ? x.toStringAsFixed(decimals) : _num(x)}$suffix',
                  style: AppTheme.display(size: 26, weight: FontWeight.w600, color: tone ?? AppColors.ink950, height: 1.15),
                ),
              ),
        const Spacer(),
        const SizedBox(height: 8),
        if (spark != null && spark!.whereType<double>().length >= 2)
          SizedBox(height: 34, width: double.infinity, child: CustomPaint(painter: _SparkPainter(spark!, color)))
        else if (meter != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (meter! / 100).clamp(0, 1).toDouble()),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, x, __) => LinearProgressIndicator(
                value: x,
                minHeight: 6,
                color: color,
                backgroundColor: AppTheme.adapt(AppColors.mist100),
              ),
            ),
          ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11, color: AppColors.ink500)),
        ],
      ]),
    );
  }
}

class _DeltaBadge extends StatelessWidget {
  final double value;
  const _DeltaBadge(this.value);

  @override
  Widget build(BuildContext context) {
    final up = value >= 0;
    final c = up ? _green : _red;
    final txt = value == value.roundToDouble() ? value.abs().toInt().toString() : value.abs().toStringAsFixed(1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: c.withOpacity(0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withOpacity(0.25)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(up ? Icons.north_east_rounded : Icons.south_east_rounded, size: 11, color: c),
        const SizedBox(width: 3),
        Text('$txt%', style: AppTheme.body(size: 10.5, weight: FontWeight.w700, color: c)),
      ]),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double?> data;
  final Color color;
  const _SparkPainter(this.data, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[];
    final vals = data.whereType<double>().toList();
    if (vals.length < 2) return;
    final lo = vals.reduce(math.min), hi = vals.reduce(math.max);
    final span = (hi - lo) == 0 ? 1.0 : (hi - lo);
    for (var i = 0; i < data.length; i++) {
      final v = data[i];
      if (v == null) continue;
      pts.add(Offset(size.width * i / math.max(1, data.length - 1), size.height - 3 - (v - lo) / span * (size.height - 8)));
    }
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(line)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withOpacity(0.28), color.withOpacity(0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.data != data;
}

class _Panel extends StatelessWidget {
  final String eyebrow;
  final String title;
  final IconData icon;
  final Widget child;
  const _Panel({required this.eyebrow, required this.title, required this.icon, required this.child});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: AppColors.gold100, borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 17, color: AppColors.gold600),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eyebrow.toUpperCase(),
                  style: AppTheme.mono(size: 9.5, weight: FontWeight.w500, color: AppColors.gold600).copyWith(letterSpacing: 1.4)),
              Text(title, style: AppTheme.display(size: 15, weight: FontWeight.w600)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        child,
      ]),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: AppTheme.body(size: 12.5, color: AppColors.ink500))),
      );
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _MiniStat(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: AppTheme.adapt(AppColors.surface50),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.adapt(AppColors.surface200)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: AppTheme.display(size: 14, weight: FontWeight.w600, color: color ?? AppColors.ink900)),
            ),
          ]),
        ),
      );
}

/// Label + animated horizontal bar + value (used by comparison / subjects).
class _BarRow extends StatelessWidget {
  final String label;
  final String? sub;
  final double value;
  final double max;
  final Color color;
  final String trailing;
  final VoidCallback? onTap;
  const _BarRow({required this.label, this.sub, required this.value, required this.max, required this.color, required this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
            ),
            Text(trailing, style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: color)),
            if (onTap != null) Icon(Icons.chevron_right_rounded, size: 16, color: AppTheme.adaptText(AppColors.ink400)),
          ]),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (value / max).clamp(0, 1).toDouble()),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (_, x, __) => LinearProgressIndicator(value: x, minHeight: 7, color: color, backgroundColor: AppTheme.adapt(AppColors.mist100)),
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 3),
            Text(sub!, style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
          ],
        ]),
      ),
    );
  }
}

/// Count buckets with coloured bars (bands, engagement, fees, risk drivers).
class _Buckets extends StatelessWidget {
  final List<_Bucket> items;
  final int total;
  const _Buckets({required this.items, required this.total});

  @override
  Widget build(BuildContext context) {
    final mx = items.fold<int>(0, (a, b) => math.max(a, b.count));
    return Column(children: [
      for (final b in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(b.label, style: AppTheme.body(size: 12, color: AppColors.ink800))),
              Text('${b.count}', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
              if (total > 0)
                SizedBox(
                  width: 38,
                  child: Text('${(b.count / total * 100).round()}%',
                      textAlign: TextAlign.right, style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
                ),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: mx == 0 ? 0 : b.count / mx),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, x, __) => LinearProgressIndicator(value: x, minHeight: 6, color: b.color, backgroundColor: AppTheme.adapt(AppColors.mist100)),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _PersonRow extends StatelessWidget {
  final Map<String, dynamic> s;
  final String? caption;
  final bool showBand;
  final VoidCallback onTap;
  const _PersonRow({required this.s, required this.onTap, this.caption, this.showBand = false});

  @override
  Widget build(BuildContext context) {
    final sc = _d(s['sc']);
    final at = _d(s['at']);
    final band = _s(s['band']).isEmpty ? _classify(s) : _s(s['band']);
    final bc = _bandColor[band] ?? _grey;
    final sub = caption ?? [if (_s(s['r']).isNotEmpty) _s(s['r']), if (_s(s['bl']).isNotEmpty) _s(s['bl'])].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          _Face(name: _s(s['n']), color: bc, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_s(s['n']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                ),
              const SizedBox(height: 6),
              Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (showBand)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: bc, shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text(band, style: AppTheme.body(size: 11, weight: FontWeight.w700, color: bc)),
                  ]),
                Text('Att ${at == null ? '—' : '${at.round()}%'}',
                    style: AppTheme.body(size: 11, color: AppColors.ink500)),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(sc == null ? '—' : '${sc.round()}%',
                style: AppTheme.body(size: 18, weight: FontWeight.w800, color: _scoreColor(sc))),
            Text('Score', style: AppTheme.body(size: 10, color: AppColors.ink500)),
          ]),
          const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.ink400),
        ]),
      ),
    );
  }
}

/// Top-performer row, same layout as the web leaderboard: medal or number,
/// band-coloured avatar, name, roll number and batch, score and attendance.
class _TopTile extends StatelessWidget {
  final int rank;
  final Map<String, dynamic> s;
  final VoidCallback onTap;
  const _TopTile({required this.rank, required this.s, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const medals = [Color(0xFFD4A06A), Color(0xFF9AA0AE), Color(0xFFB5794A)];
    final sc = _d(s['sc']);
    final at = _d(s['at']);
    final band = _s(s['band']).isEmpty ? _classify(s) : _s(s['band']);
    final sub = [if (_s(s['r']).isNotEmpty) _s(s['r']), if (_s(s['bl']).isNotEmpty) _s(s['bl'])].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          SizedBox(
            width: 28,
            child: rank <= 3
                ? Icon(Icons.workspace_premium_rounded, size: 24, color: medals[rank - 1])
                : Text('$rank',
                    textAlign: TextAlign.center,
                    style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink400)),
          ),
          const SizedBox(width: 8),
          _Face(name: _s(s['n']), color: _bandColor[band] ?? _grey, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_s(s['n']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                ),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(sc == null ? '—' : '${sc.round()}%',
                style: AppTheme.body(size: 17, weight: FontWeight.w800, color: _green)),
            Text(at == null ? '' : '${at.round()}% att.', style: AppTheme.body(size: 10, color: AppColors.ink500)),
          ]),
        ]),
      ),
    );
  }
}

/// Band-coloured initials circle (mirrors the web `Face`).
class _Face extends StatelessWidget {
  final String name;
  final Color color;
  final double size;
  const _Face({required this.name, required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final initials = parts.isEmpty ? '?' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withOpacity(.14),
        shape: BoxShape.circle,
        border: Border.all(color: color.withOpacity(.5)),
      ),
      child: Text(initials, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: size * .34)),
    );
  }
}

List<Widget> _withDividers(List<Widget> tiles) => [
      for (var k = 0; k < tiles.length; k++) ...[
        if (k > 0) const Divider(height: 1, thickness: 1, color: AppColors.surface200),
        tiles[k],
      ],
    ];  