import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../utils/file_export.dart';
import '../../widgets/student/flutter__async_screen.dart';

// ════════════════════════════════════════════════════════════════
//  STAFF STATISTICS (mobile) — mirrors web StaffStats.jsx
//  GET /api/master-dashboard/staff-stats
//
//  Drop-in replacement for MasterStaffStatsScreen that used to live in
//  master_reports_screens.dart. Delete that class (and its helpers
//  _staffBands … _StaffStatsViewState) there, then import this file
//  wherever MasterStaffStatsScreen is routed.
// ════════════════════════════════════════════════════════════════

const _navy = Color(0xFF142C57);
const _navyDeep = Color(0xFF0B1B3A);
const _gold = Color(0xFFD4A06A);
const _goldSoft = Color(0xFFF7E9D6);
const _teal = Color(0xFF21B5B8);
const _blue = Color(0xFF0C6FDA);
const _pageSize = 12;

// ───────────── tiny helpers ─────────────
double? _d(dynamic v) => v is num ? v.toDouble() : null;
int _i(dynamic v) => v is num ? v.toInt() : 0;
String _s(dynamic v) => v == null ? '' : v.toString();

List<Map<String, dynamic>> _maps(dynamic v) =>
    (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

double? _avg(Iterable<double?> xs) {
  final v = xs.whereType<double>().toList();
  if (v.isEmpty) return null;
  return v.reduce((a, b) => a + b) / v.length;
}

String _pct(double? v, {int digits = 0}) => v == null ? '—' : '${v.toStringAsFixed(digits)}%';

Color _scoreColor(double? v) {
  if (v == null) return AppColors.ink400;
  if (v >= 85) return AppColors.signalGreen;
  if (v >= 70) return AppColors.gold600;
  if (v >= 55) return AppColors.signalAmber;
  return AppColors.signalRed;
}

// ───────────── classification (same rules as web analytics.js) ─────────────
const _bands = ['Star', 'Solid', 'Watch', 'Concern', 'No data'];
const _bandColor = {
  'Star': AppColors.signalGreen,
  'Solid': AppColors.gold600,
  'Watch': AppColors.signalAmber,
  'Concern': AppColors.signalRed,
  'No data': AppColors.ink400,
};

double? _latePct(Map<String, dynamic> s) {
  final pp = _i(s['pp']);
  return pp > 0 ? _i(s['lt']) / pp * 100 : null;
}

double? _punctuality(Map<String, dynamic> s) {
  final l = _latePct(s);
  return l == null ? null : 100 - l;
}

double? _perfIndex(Map<String, dynamic> s) {
  final parts = <List<double>>[];
  final at = _d(s['at']);
  if (at != null) parts.add([at, 40]);
  final p = _punctuality(s);
  if (p != null) parts.add([p, 20]);
  final so = _d(s['so']);
  if (so != null) parts.add([so, 40]);
  if (parts.isEmpty) return null;
  final w = parts.fold<double>(0, (a, e) => a + e[1]);
  return (parts.fold<double>(0, (a, e) => a + e[0] * e[1]) / w).roundToDouble();
}

String _classify(Map<String, dynamic> s) {
  final ix = _perfIndex(s);
  if (ix == null) return 'No data';
  final late = _latePct(s);
  final at = _d(s['at']);
  final so = _d(s['so']);
  if ((at != null && at < 75) || (so != null && so < 50) || (late != null && late > 25)) return 'Concern';
  if ((at != null && at < 85) || (so != null && so < 62) || (late != null && late > 12)) return 'Watch';
  if (ix >= 88 && (at == null || at >= 94)) return 'Star';
  return 'Solid';
}

int? _daysUntil(dynamic iso) {
  final raw = _s(iso);
  if (raw.isEmpty || raw == 'ongoing') return null;
  final t = DateTime.tryParse(raw);
  if (t == null) return null;
  return (t.difference(DateTime.now()).inHours / 24).ceil();
}

double? _yearsSince(dynamic iso) {
  final t = DateTime.tryParse(_s(iso));
  if (t == null) return null;
  return DateTime.now().difference(t).inDays / 365.25;
}

class _Risk {
  final String key;
  final String label;
  final String action; // label used in the "Needs your action" list
  final bool Function(Map<String, dynamic>) test;
  const _Risk(this.key, this.label, this.action, this.test);
}

final List<_Risk> _risks = [
  _Risk('att', 'Attendance below 80%', 'Attendance below 80%',
      (s) => _d(s['at']) != null && _d(s['at'])! < 80),
  _Risk('late', 'Late to more than 15% of periods', 'Frequently late to class',
      (s) => (_latePct(s) ?? 0) > 15),
  _Risk('missed', '3+ missed punches in 90 days', '3+ missed punches', (s) => _i(s['ms']) >= 3),
  _Risk('outcome', 'Student scores under 55% in their classes', 'Low student results',
      (s) => _d(s['so']) != null && _d(s['so'])! < 55),
  _Risk('notimetable', 'Active, but no timetable allocated', 'No timetable allocated',
      (s) => s['st'] == 'Active' && _i(s['pw']) == 0),
  _Risk('overload', 'More than 30 periods a week', 'Overloaded (30+ periods)', (s) => _i(s['pw']) > 30),
  _Risk('ethics', 'Code of Ethics not accepted', 'Code of Ethics pending',
      (s) => s['st'] == 'Active' && s['et'] != true),
  _Risk('kyc', 'KYC documents missing', 'KYC incomplete', (s) => _i(s['km']) > 0),
  _Risk('docs', 'Documents awaiting verification', 'Documents awaiting verification',
      (s) => _i(s['dv']) > 0),
  _Risk('noaccount', 'Has not created a password yet', 'Password not created yet',
      (s) => s['rg'] != true),
  _Risk('probation', 'Probation ends within 30 days', 'Probation ending within 30 days', (s) {
    final d = _daysUntil(s['pb']);
    return d != null && d <= 30;
  }),
  _Risk('leave', 'Leave or permission requests waiting', 'Leave and permission requests',
      (s) => _i(s['lp']) + _i(s['pq']) > 0),
  _Risk('salary', 'Latest salary not fully paid', 'Salary not fully paid',
      (s) => s['ps'] == 'Pending' || s['ps'] == 'Partial'),
];

/// One staff member plus everything derived from them.
class _R {
  final Map<String, dynamic> m;
  final double? ix, at, pu, so, late;
  final String band;
  final List<String> reasons;
  final List<String> reasonKeys;
  _R._(this.m, this.ix, this.at, this.pu, this.so, this.late, this.band, this.reasons, this.reasonKeys);

  factory _R(Map<String, dynamic> m) {
    final hit = _risks.where((r) => r.test(m)).toList();
    return _R._(m, _perfIndex(m), _d(m['at']), _punctuality(m), _d(m['so']), _latePct(m), _classify(m),
        hit.map((r) => r.label).toList(), hit.map((r) => r.key).toList());
  }

  String get id => _s(m['i']);
  String get name => _s(m['n']);
  String get code => _s(m['e']);
  String get desig => _s(m['de']);
  int get pw => _i(m['pw']);
  bool get active => m['st'] == 'Active';
  String get today => _s(m['td']);
}

/// Today's attendance bucket, from the free-text `td` field.
String _todayBucket(String td) {
  final t = td.toLowerCase();
  if (t.isEmpty) return '';
  if (t.contains('leave')) return 'leave';
  if (t.contains('half')) return 'half';
  if (t.contains('week') || t.contains('holiday')) return 'off';
  if (t.contains('not') || t.contains('absent')) return 'notin';
  return 'in';
}

String _healthLabel(int? h) {
  if (h == null) return '—';
  if (h >= 85) return 'Excellent';
  if (h >= 72) return 'Healthy';
  if (h >= 58) return 'Fair';
  return 'Needs work';
}

// ════════════════════════════════════════════════════════════════
//  Screen
// ════════════════════════════════════════════════════════════════
class MasterStaffStatsScreen extends StatelessWidget {
  const MasterStaffStatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<Map<String, dynamic>>(
      loader: ApiService.getMasterStaffStats,
      builder: (ctx, data, reload) => _StaffStatsView(data: data, onRefresh: () => reload()),
    );
  }
}

class _StaffStatsView extends StatefulWidget {
  final Map<String, dynamic> data;
  final VoidCallback onRefresh;
  const _StaffStatsView({required this.data, required this.onRefresh});

  @override
  State<_StaffStatsView> createState() => _StaffStatsViewState();
}

class _StaffStatsViewState extends State<_StaffStatsView> {
  String _college = '';
  String _designation = '';
  String _status = '';
  String _gender = '';
  String _band = '';
  String _flag = '';
  String _query = '';
  String _sort = 'rank';
  String _cmp = 'index';
  int _page = 1;
  bool _filtersOpen = false;
  bool _more = false;
  final _dirKey = GlobalKey();

  static const _sorts = {
    'rank': 'Rank: index high to low',
    'low': 'Index low to high',
    'att': 'Attendance low to high',
    'late': 'Most late first',
    'load': 'Heaviest workload first',
    'outcome': 'Student score high to low',
    'risk': 'Needs attention first',
    'tenure': 'Longest serving first',
    'name': 'Name A to Z',
  };

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _dirKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  void _pickBand(String b) {
    setState(() {
      _band = b;
      _flag = '';
      _page = 1;
    });
    if (b.isNotEmpty) _jump();
  }

  void _pickFlag(String k) {
    setState(() {
      _flag = k;
      _band = '';
      _page = 1;
    });
    if (k.isNotEmpty) _jump();
  }

  void _resetAll() => setState(() {
        _college = '';
        _designation = '';
        _status = '';
        _gender = '';
        _band = '';
        _flag = '';
        _page = 1;
      });

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data['hasData'] != true) {
      return ListView(children: [
        const PageHeader(
          eyebrow: 'Insights',
          title: 'Staff Statistics',
          description: 'Faculty attendance, punctuality, outcomes and compliance.',
        ),
        _empty('No staff data yet.'),
      ]);
    }

    final structure = _maps(data['structure']);
    final allMaps = _maps(data['staff']);
    final total = _i(data['total']) == 0 ? allMaps.length : _i(data['total']);

    final designations = {for (final s in allMaps) _s(s['de'])}..remove('');
    final hasGender = allMaps.any((s) => _s(s['g']).isNotEmpty);

    final scoped = allMaps.where((s) {
      if (_college.isNotEmpty && _s(s['c']) != _college) return false;
      if (_designation.isNotEmpty && _s(s['de']) != _designation) return false;
      if (_status.isNotEmpty && _s(s['st']) != _status) return false;
      if (_gender.isNotEmpty && _s(s['g']) != _gender) return false;
      return true;
    }).toList();
    final rows = scoped.map(_R.new).toList();
    final st = _Stats.of(rows);

    final scopeName = () {
      final bits = <String>[];
      final c = structure.where((x) => _s(x['id']) == _college);
      if (c.isNotEmpty) bits.add(_s(c.first['name']));
      if (_designation.isNotEmpty) bits.add(_designation);
      return bits.isEmpty ? 'All colleges' : bits.join(' / ');
    }();

    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _hero(st, rows, total, scopeName),
        _filters(structure, designations.toList()..sort(), hasGender),
        if (rows.isEmpty)
          _empty('No staff match these filters.\nWiden the filters or reset them to see everyone.')
        else ...[
          _kpis(st, rows),
          _leaderboardPanel(rows, top: false),
          _moreToggle(),
          if (_more) ...[
            _leaderboardPanel(rows, top: true),
            _workforcePanel(rows, hasGender),
            _experiencePanel(rows),
            _attendancePanel(rows),
            _punctualityPanel(rows),
            _workloadPanel(rows),
            _driversPanel(rows),
            _comparePanel(rows, structure),
            _outcomesPanel(rows),
            _compliancePanel(st, rows),
          ],
          _directory(rows),
          if (data['truncated'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('Showing the first ${allMaps.length} of $total staff.',
                  textAlign: TextAlign.center, style: AppTheme.body(size: 11, color: AppColors.ink500)),
            ),
        ],
      ],
    );
  }


  Widget _moreToggle() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: OutlinedButton.icon(
          onPressed: () => setState(() => _more = !_more),
          icon: Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
          label: Text(_more ? 'Show fewer insights' : 'More insights'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: const StadiumBorder()),
        ),
      );

  // ───────────────────────── HERO ─────────────────────────
  Widget _hero(_Stats st, List<_R> rows, int total, String scope) {
    final brief = _briefing(st, rows);
    Widget chip(String label, String value, Color c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(.12)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label.toUpperCase(),
                style: AppTheme.body(size: 9.5, color: Colors.white60, weight: FontWeight.w600)
                    .copyWith(letterSpacing: .8)),
            const SizedBox(height: 2),
            Text(value, style: AppTheme.display(size: 20).copyWith(color: c)),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_navyDeep, _navy],
          ),
          boxShadow: [BoxShadow(color: _navyDeep.withOpacity(.35), blurRadius: 24, offset: const Offset(0, 12))],
        ),
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('INSIGHTS',
              style: AppTheme.body(size: 10, weight: FontWeight.w700, color: _gold).copyWith(letterSpacing: 2.2)),
          const SizedBox(height: 6),
          Text('Staff Statistics', style: AppTheme.display(size: 30).copyWith(color: Colors.white, height: 1.05)),
          const SizedBox(height: 8),
          Text(
            '$scope. Workforce, attendance, workload, student outcomes, leave and compliance in one view.',
            style: AppTheme.body(size: 12.5, color: Colors.white70),
          ),
          const SizedBox(height: 18),
          Text('${rows.length}',
              style: AppTheme.display(size: 60).copyWith(color: _goldSoft, height: 1, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'staff in this view${total != rows.length ? ' of $total' : ''}',
            style: AppTheme.body(size: 12, color: Colors.white60),
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            chip('Active', '${st.active}', Colors.white),
            chip('Need attention', '${st.bandCount['Concern']}', const Color(0xFFFF8A98)),
            chip('Stars', '${st.bandCount['Star']}', const Color(0xFF6EE0A8)),
          ]),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Refresh'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withOpacity(.25)),
              shape: const StadiumBorder(),
            ),
          ),
          const SizedBox(height: 16),
          // health card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.08),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(.12)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _Ring(
                  value: (st.health ?? 0).toDouble(),
                  size: 92,
                  stroke: 9,
                  color: _gold,
                  track: Colors.white.withOpacity(.14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(st.health?.toString() ?? '—',
                        style: AppTheme.display(size: 26).copyWith(color: Colors.white, height: 1)),
                    Text('HEALTH', style: AppTheme.body(size: 8.5, color: Colors.white60)),
                  ]),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('WORKFORCE HEALTH INDEX',
                        style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: _gold)
                            .copyWith(letterSpacing: 1.4)),
                    const SizedBox(height: 2),
                    Text(_healthLabel(st.health), style: AppTheme.display(size: 19).copyWith(color: Colors.white)),
                    const SizedBox(height: 4),
                    Text('Blend of attendance, punctuality, outcomes, compliance and salary clearance.',
                        style: AppTheme.body(size: 11, color: Colors.white60)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Divider(color: Colors.white.withOpacity(.12), height: 1),
              const SizedBox(height: 12),
              if (brief.isEmpty)
                Text('Insights appear once data is recorded.', style: AppTheme.body(size: 12, color: Colors.white60))
              else
                for (final b in brief.take(4))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(color: b.$1, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(b.$2, style: AppTheme.body(size: 12.5, color: Colors.white.withOpacity(.88)))),
                    ]),
                  ),
            ]),
          ),
        ]),
      ),
    );
  }

  List<(Color, String)> _briefing(_Stats st, List<_R> rows) {
    final out = <(Color, String)>[];
    final concern = st.bandCount['Concern'] ?? 0;
    if (concern > 0) out.add((const Color(0xFFEF4B5F), '$concern of ${rows.length} staff need attention.'));
    if (st.avgAtt != null) {
      out.add((st.avgAtt! >= 85 ? const Color(0xFF179360) : const Color(0xFFFEB013),
          'Average attendance is ${st.avgAtt!.toStringAsFixed(1)}%.'));
    }
    final noTt = rows.where((r) => r.active && r.pw == 0).length;
    if (noTt > 0) out.add((const Color(0xFFFEB013), '$noTt active staff have no timetable allocated.'));
    final leave = rows.fold<int>(0, (a, r) => a + _i(r.m['lp']) + _i(r.m['pq']));
    if (leave > 0) out.add((_teal, '$leave leave or permission requests are waiting.'));
    final kyc = rows.where((r) => _i(r.m['km']) > 0).length;
    if (kyc > 0) out.add((_teal, '$kyc staff have KYC documents missing.'));
    return out;
  }

  // ───────────────────────── FILTERS ─────────────────────────
  Widget _filters(List<Map<String, dynamic>> structure, List<String> designations, bool hasGender) {
    final count = [_college, _designation, _status, _gender].where((e) => e.isNotEmpty).length;
    final any = count > 0 || _band.isNotEmpty || _flag.isNotEmpty;

    Widget pick(String label, String value, Map<String, String> options, String placeholder, ValueChanged<String> on) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label.toUpperCase(),
            style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500).copyWith(letterSpacing: 1)),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          value: options.containsKey(value) || value.isEmpty ? value : '',
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
          items: [
            DropdownMenuItem(value: '', child: Text(placeholder, overflow: TextOverflow.ellipsis)),
            for (final e in options.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            on(v ?? '');
            _page = 1;
          }),
        ),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            InkWell(
              onTap: () => setState(() => _filtersOpen = !_filtersOpen),
              child: Row(children: [
                const Icon(Icons.tune_rounded, size: 18, color: AppColors.gold600),
                const SizedBox(width: 8),
                Text('Filters', style: AppTheme.display(size: 14.5)),
                if (count > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(10)),
                    child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10)),
                  ),
                ],
                Icon(_filtersOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20),
              ]),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: any ? _resetAll : null,
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reset'),
            ),
          ]),
          if (_filtersOpen) ...[
            const SizedBox(height: 10),
            pick('College', _college, {for (final c in structure) _s(c['id']): _s(c['name'])}, 'All colleges',
                (v) => _college = v),
            const SizedBox(height: 10),
            pick('Designation', _designation, {for (final d in designations) d: d}, 'All designations',
                (v) => _designation = v),
            const SizedBox(height: 10),
            Row(children: [
              if (hasGender) ...[
                Expanded(
                    child: pick('Gender', _gender, const {'M': 'Male', 'F': 'Female', 'O': 'Other'}, 'All genders',
                        (v) => _gender = v)),
                const SizedBox(width: 10),
              ],
              Expanded(
                  child: pick('Status', _status, const {'Active': 'Active', 'Inactive': 'Inactive'}, 'Any status',
                      (v) => _status = v)),
            ]),
          ],
        ]),
      ),
    );
  }

  // ───────────────────────── KPIs ─────────────────────────
  Widget _kpis(_Stats st, List<_R> rows) {
    final n = rows.length;
    final now = DateTime.now();
    final joined = rows.where((r) {
      final t = DateTime.tryParse(_s(r.m['jn']));
      return t != null && t.year == now.year && t.month == now.month;
    }).length;
    final loads = rows.where((r) => r.pw > 0).map((r) => r.pw.toDouble());
    final avgLoad = loads.isEmpty ? null : loads.reduce((a, b) => a + b) / loads.length;
    final unalloc = rows.where((r) => r.active && r.pw == 0).length;
    final over = rows.where((r) => r.pw > 30).length;
    final leave = rows.fold<int>(0, (a, r) => a + _i(r.m['lp']) + _i(r.m['pq']));
    final periods = rows.fold<int>(0, (a, r) => a + _i(r.m['pp']));
    final lates = rows.fold<int>(0, (a, r) => a + _i(r.m['lt']));
    final taught = rows.fold<int>(0, (a, r) => a + _i(r.m['sc']));

    final tiles = <Widget>[
      _Kpi(icon: Icons.groups_rounded, label: 'Total staff', value: '$n', meter: n == 0 ? 0 : st.active / n * 100,
          hint: '${n - st.active} inactive'),
      _Kpi(icon: Icons.how_to_reg_rounded, label: 'Active', value: '${st.active}', color: AppColors.signalGreen,
          meter: n == 0 ? 0 : st.active / n * 100, hint: '${n == 0 ? 0 : (st.active / n * 100).round()}% of this view'),
      _Kpi(icon: Icons.shield_outlined, label: 'Need attention', value: '${st.bandCount['Concern']}',
          color: AppColors.signalRed, meter: n == 0 ? 0 : (st.bandCount['Concern'] ?? 0) / n * 100,
          hint: 'Tap to list them', onTap: () => _pickBand('Concern')),
      _Kpi(icon: Icons.speed_rounded, label: 'Performance index', value: st.avgIx?.toStringAsFixed(1) ?? '—',
          color: _navy, meter: st.avgIx, hint: 'Attendance, punctuality, outcomes'),
      _Kpi(icon: Icons.event_available_rounded, label: 'Avg. attendance', value: _pct(st.avgAtt, digits: 1),
          color: _scoreColor(st.avgAtt), meter: st.avgAtt),
      _Kpi(icon: Icons.schedule_rounded, label: 'On-time rate', value: _pct(st.avgPunct, digits: 1),
          color: _scoreColor(st.avgPunct), meter: st.avgPunct,
          hint: periods > 0 ? '$lates late of $periods periods' : null),
      _Kpi(icon: Icons.school_rounded, label: 'Student outcomes', value: _pct(st.avgOutcome, digits: 1),
          color: _scoreColor(st.avgOutcome), meter: st.avgOutcome,
          hint: taught > 0 ? '$taught students taught' : 'Avg. score in their classes'),
      _Kpi(icon: Icons.person_add_alt_1_rounded, label: 'Joined this month', value: '$joined'),
      _Kpi(icon: Icons.layers_rounded, label: 'Avg. weekly load', value: avgLoad == null ? '—' : avgLoad.toStringAsFixed(1),
          hint: '$unalloc no timetable · $over overloaded'),
      _Kpi(icon: Icons.flight_takeoff_rounded, label: 'Leave waiting', value: '$leave',
          color: leave > 0 ? AppColors.signalAmber : null, hint: 'Leave + permission requests'),
      _Kpi(icon: Icons.verified_user_outlined, label: 'Fully compliant', value: _pct(st.fullPct),
          color: AppColors.signalGreen, meter: st.fullPct, hint: 'Account, ethics and KYC done'),
      _Kpi(icon: Icons.account_balance_wallet_outlined, label: 'Salary cleared', value: _pct(st.salaryPct),
          color: _scoreColor(st.salaryPct), meter: st.salaryPct, hint: 'Latest month fully paid'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.08,
        children: _more ? tiles : tiles.take(6).toList(),
      ),
    );
  }

  // ───────────────────────── WORKFORCE ─────────────────────────
  Widget _workforcePanel(List<_R> rows, bool hasGender) {
    final byDesig = <String, int>{};
    for (final r in rows) {
      final k = r.desig.isEmpty ? 'Unspecified' : r.desig;
      byDesig[k] = (byDesig[k] ?? 0) + 1;
    }
    final list = byDesig.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxV = list.isEmpty ? 1 : list.first.value;
    final hods = rows.where((r) => r.m['hod'] == true).length;
    final g = {'M': 0, 'F': 0, 'O': 0};
    for (final r in rows) {
      final k = _s(r.m['g']);
      if (g.containsKey(k)) g[k] = g[k]! + 1;
    }
    Widget pill(String text, {Color bg = AppColors.surface200, Color fg = AppColors.ink900}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: AppTheme.body(size: 11, weight: FontWeight.w600, color: fg)),
        );

    return _panel(
      'Workforce',
      'Designation mix',
      Icons.work_outline_rounded,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final e in list) _bar(e.key, e.value, maxV, _navy),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (hasGender && g['M']! > 0) pill('Male ${g['M']}'),
          if (hasGender && g['F']! > 0) pill('Female ${g['F']}'),
          if (hasGender && g['O']! > 0) pill('Other ${g['O']}'),
          if (hods > 0) pill('HODs $hods', bg: _goldSoft, fg: AppColors.gold600),
        ]),
      ]),
    );
  }

  Widget _experiencePanel(List<_R> rows) {
    final yrs = rows.map((r) => _yearsSince(r.m['jn'])).whereType<double>().toList();
    if (yrs.isEmpty) return const SizedBox.shrink();
    int c(bool Function(double) t) => yrs.where(t).length;
    final bandsList = [
      ('Under 1 yr', c((y) => y < 1)),
      ('1–3 yrs', c((y) => y >= 1 && y < 3)),
      ('3–5 yrs', c((y) => y >= 3 && y < 5)),
      ('5–10 yrs', c((y) => y >= 5 && y < 10)),
      ('10+ yrs', c((y) => y >= 10)),
    ];
    final avg = yrs.reduce((a, b) => a + b) / yrs.length;
    final mx = bandsList.map((b) => b.$2).fold<int>(1, math.max);
    return _panel(
      'Experience',
      'Years of service (avg ${avg.toStringAsFixed(1)})',
      Icons.hourglass_bottom_rounded,
      Column(children: [for (final b in bandsList) _bar(b.$1, b.$2, mx, _navy)]),
    );
  }

  // ───────────────────────── ATTENDANCE / PUNCTUALITY / LOAD ─────────────────────────
  Widget _attendancePanel(List<_R> rows) {
    int c(bool Function(double) t) => rows.where((r) => r.at != null && t(r.at!)).length;
    final items = [
      ('<60', c((v) => v < 60), AppColors.signalRed),
      ('60–75', c((v) => v >= 60 && v < 75), AppColors.signalRed),
      ('75–85', c((v) => v >= 75 && v < 85), AppColors.signalAmber),
      ('85–95', c((v) => v >= 85 && v < 95), AppColors.gold600),
      ('95+', c((v) => v >= 95), AppColors.signalGreen),
    ];
    return _panel(
      'Spread',
      'Attendance bands',
      Icons.event_available_outlined,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _ColumnBars(items: items),
        const SizedBox(height: 8),
        Text('Share of finished working days present over the last 12 months. Half days count as half.',
            style: AppTheme.body(size: 11, color: AppColors.ink500)),
      ]),
    );
  }

  Widget _punctualityPanel(List<_R> rows) {
    final late = rows.fold<int>(0, (a, r) => a + _i(r.m['lt']));
    final missed = rows.fold<int>(0, (a, r) => a + _i(r.m['ms']));
    final periods = rows.fold<int>(0, (a, r) => a + _i(r.m['pp']));
    int c(bool Function(double) t) => rows.where((r) => r.pu != null && t(r.pu!)).length;
    final items = [
      ('<70', c((v) => v < 70), AppColors.signalRed),
      ('70–85', c((v) => v >= 70 && v < 85), AppColors.signalAmber),
      ('85–95', c((v) => v >= 85 && v < 95), AppColors.gold600),
      ('95+', c((v) => v >= 95), AppColors.signalGreen),
    ];
    Widget box(String v, String l, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(color: c.withOpacity(.1), borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              Text(v, style: AppTheme.display(size: 18).copyWith(color: c)),
              Text(l, style: AppTheme.body(size: 10, color: AppColors.ink500)),
            ]),
          ),
        );
    return _panel(
      'Discipline',
      'Punctuality',
      Icons.timer_outlined,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          box('$late', 'Late periods', AppColors.signalAmber),
          const SizedBox(width: 8),
          box('$missed', 'Missed punches', AppColors.signalRed),
          const SizedBox(width: 8),
          box('$periods', 'Periods tracked', AppColors.ink500),
        ]),
        const SizedBox(height: 14),
        Text('ON-TIME SHARE PER STAFF',
            style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500).copyWith(letterSpacing: 1)),
        const SizedBox(height: 8),
        _ColumnBars(items: items),
      ]),
    );
  }

  Widget _workloadPanel(List<_R> rows) {
    int c(bool Function(int) t) => rows.where((r) => t(r.pw)).length;
    final items = [
      ('0', c((v) => v == 0), AppColors.ink400),
      ('1–15', c((v) => v >= 1 && v <= 15), AppColors.signalAmber),
      ('16–25', c((v) => v >= 16 && v <= 25), AppColors.signalGreen),
      ('26–30', c((v) => v >= 26 && v <= 30), AppColors.gold600),
      ('30+', c((v) => v > 30), AppColors.signalRed),
    ];
    return _panel(
      'Balance',
      'Workload spread (periods / week)',
      Icons.repeat_rounded,
      _ColumnBars(items: items),
    );
  }

  Widget _driversPanel(List<_R> rows) {
    final drivers = [for (final r in _risks) (r, rows.where((x) => r.test(x.m)).length)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
    final top = drivers.where((d) => d.$2 > 0).take(7).toList();
    final mx = top.isEmpty ? 1 : top.first.$2;
    return _panel(
      'Drivers',
      'Why staff need attention',
      Icons.local_fire_department_outlined,
      top.isEmpty
          ? Text('No risk flags right now.', style: AppTheme.body(size: 12.5, color: AppColors.ink500))
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var k = 0; k < top.length; k++)
                InkWell(
                  onTap: () => _pickFlag(top[k].$1.key),
                  child: _bar(top[k].$1.label, top[k].$2, mx, k == 0 ? AppColors.signalRed : _gold),
                ),
              const SizedBox(height: 6),
              Text('A person can appear under several flags. Tap a bar to list them.',
                  style: AppTheme.body(size: 11, color: AppColors.ink500)),
            ]),
    );
  }

  // ───────────────────────── COMPARISON ─────────────────────────
  Widget _comparePanel(List<_R> rows, List<Map<String, dynamic>> structure) {
    if (_college.isNotEmpty || structure.length < 2) return const SizedBox.shrink();
    final groups = <_Group>[];
    for (final c in structure) {
      final g = rows.where((r) => _s(r.m['c']) == _s(c['id'])).toList();
      if (g.isEmpty) continue;
      groups.add(_Group(
        id: _s(c['id']),
        name: _s(c['name']),
        count: g.length,
        index: _avg(g.map((r) => r.ix)),
        att: _avg(g.map((r) => r.at)),
        outcome: _avg(g.map((r) => r.so)),
        concern: g.where((r) => r.band == 'Concern').length,
      ));
    }
    double? val(_Group g) => switch (_cmp) {
          'att' => g.att,
          'outcome' => g.outcome,
          'concern' => g.count == 0 ? null : g.concern / g.count * 100,
          _ => g.index,
        };
    final sorted = groups.where((g) => val(g) != null).toList()
      ..sort((a, b) => _cmp == 'concern' ? val(a)!.compareTo(val(b)!) : val(b)!.compareTo(val(a)!));

    const opts = {'index': 'Index', 'att': 'Attend.', 'outcome': 'Results', 'concern': 'Risk'};
    return _panel(
      'Compare',
      'Colleges ranked',
      Icons.apartment_rounded,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, children: [
          for (final e in opts.entries)
            ChoiceChip(label: Text(e.value), selected: _cmp == e.key, onSelected: (_) => setState(() => _cmp = e.key)),
        ]),
        const SizedBox(height: 10),
        if (sorted.isEmpty)
          Text('Needs at least one group with recorded attendance.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
        for (var k = 0; k < sorted.length; k++)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() {
              _college = sorted[k].id;
              _page = 1;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: k == 0 && _cmp != 'concern' ? _gold : AppColors.surface200,
                    shape: BoxShape.circle,
                  ),
                  child: Text('${k + 1}',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: k == 0 && _cmp != 'concern' ? Colors.white : AppColors.ink500)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                          child: Text(sorted[k].name,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900))),
                      Text(
                        _cmp == 'index' ? '${val(sorted[k])!.round()}' : _pct(val(sorted[k]), digits: 0),
                        style: AppTheme.body(
                            size: 12,
                            weight: FontWeight.w700,
                            color: _cmp == 'concern'
                                ? (val(sorted[k])! >= 25
                                    ? AppColors.signalRed
                                    : val(sorted[k])! >= 12
                                        ? AppColors.signalAmber
                                        : AppColors.signalGreen)
                                : _scoreColor(val(sorted[k]))),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (val(sorted[k])!.clamp(3, 100)) / 100,
                        minHeight: 7,
                        color: _cmp == 'concern' ? AppColors.signalAmber : _scoreColor(val(sorted[k])),
                        backgroundColor: AppColors.surface200,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${sorted[k].count} staff · att. ${sorted[k].att?.round() ?? '—'}% · results ${sorted[k].outcome?.round() ?? '—'}% · ${sorted[k].concern} need attention',
                      style: AppTheme.body(size: 10.5, color: AppColors.ink500),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        if (sorted.isNotEmpty)
          Text('Tap a row to drill into it.', style: AppTheme.body(size: 11, color: AppColors.ink500)),
      ]),
    );
  }

  Widget _outcomesPanel(List<_R> rows) {
    int c(bool Function(double) t) => rows.where((r) => r.so != null && t(r.so!)).length;
    final items = [
      ('<50', c((v) => v < 50), AppColors.signalRed),
      ('50–62', c((v) => v >= 50 && v < 62), AppColors.signalAmber),
      ('62–75', c((v) => v >= 62 && v < 75), AppColors.gold600),
      ('75–85', c((v) => v >= 75 && v < 85), AppColors.signalGreen),
      ('85+', c((v) => v >= 85), AppColors.signalGreen),
    ];
    final withOutcome = rows.where((r) => r.so != null).length;
    return _panel(
      'Impact',
      'Student results by teacher',
      Icons.school_outlined,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _ColumnBars(items: items),
        const SizedBox(height: 8),
        Text('Average assessment score of the students in each teacher\'s classes. $withOutcome of ${rows.length} staff have linked results.',
            style: AppTheme.body(size: 11, color: AppColors.ink500)),
      ]),
    );
  }

  // ───────────────────────── COMPLIANCE ─────────────────────────
  Widget _compliancePanel(_Stats st, List<_R> rows) {
    final n = rows.length;
    double p(bool Function(_R) t) => n == 0 ? 0 : rows.where(t).length / n * 100;
    final items = [
      ('Account', p((r) => r.m['rg'] == true), rows.where((r) => r.m['rg'] != true).length),
      ('Ethics', p((r) => r.m['et'] == true), rows.where((r) => r.m['et'] != true).length),
      ('KYC', p((r) => _i(r.m['km']) == 0), rows.where((r) => _i(r.m['km']) > 0).length),
      ('Verified docs', p((r) => _i(r.m['dv']) == 0), rows.where((r) => _i(r.m['dv']) > 0).length),
    ];
    final prob = rows
        .map((r) => (r, _daysUntil(r.m['pb'])))
        .where((e) => _s(e.$1.m['pb']).isNotEmpty && _s(e.$1.m['pb']) != 'ongoing' && e.$2 != null)
        .toList()
      ..sort((a, b) => a.$2!.compareTo(b.$2!));

    return _panel(
      'Governance',
      'Compliance',
      Icons.verified_user_outlined,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (final it in items)
            Expanded(
              child: Column(children: [
                _Ring(
                  value: it.$2,
                  size: 64,
                  stroke: 7,
                  color: it.$2 >= 90
                      ? AppColors.signalGreen
                      : it.$2 >= 70
                          ? AppColors.signalAmber
                          : AppColors.signalRed,
                  track: AppColors.surface200,
                  child: Text('${it.$2.round()}%', style: AppTheme.display(size: 13)),
                ),
                const SizedBox(height: 6),
                Text(it.$1,
                    textAlign: TextAlign.center,
                    style: AppTheme.body(size: 10.5, weight: FontWeight.w600, color: AppColors.ink900)),
                Text(it.$3 == 0 ? 'All clear' : '${it.$3} to chase',
                    style: AppTheme.body(size: 9.5, color: AppColors.ink500)),
              ]),
            ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text('Fully compliant', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900))),
          Text(_pct(st.fullPct), style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (st.fullPct ?? 0) / 100,
            minHeight: 9,
            color: _gold,
            backgroundColor: AppColors.surface200,
          ),
        ),
        if (prob.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('PROBATION TRACKER',
              style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500).copyWith(letterSpacing: 1)),
          const SizedBox(height: 6),
          for (final e in prob.take(3))
            InkWell(
              onTap: () => _openDetail(e.$1),
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.surface200),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  _Face(r: e.$1, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(e.$1.name,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900))),
                  Text(
                    e.$2! < 0 ? '${e.$2!.abs()}d overdue' : '${e.$2}d left',
                    style: AppTheme.body(size: 11, weight: FontWeight.w700,
                        color: e.$2! <= 30 ? AppColors.gold600 : AppColors.ink500),
                  ),
                ]),
              ),
            ),
        ],
      ]),
    );
  }

  // ───────────────────────── LEADERBOARD ─────────────────────────
  Widget _leaderboardPanel(List<_R> rows, {required bool top}) {
    final list = top
        ? (rows.where((r) => r.ix != null).toList()
          ..sort((a, b) => b.ix!.compareTo(a.ix!) != 0 ? b.ix!.compareTo(a.ix!) : (b.at ?? 0).compareTo(a.at ?? 0)))
        : (rows.where((r) => r.band == 'Concern').toList()
          ..sort((a, b) => b.reasons.length.compareTo(a.reasons.length)));
    final shown = list.take(5).toList();
    return _panel(
      top ? 'Leaderboard' : 'Watchlist',
      top ? 'Top performers' : 'Needs attention first',
      top ? Icons.workspace_premium_outlined : Icons.shield_outlined,
      shown.isEmpty
          ? Text(top ? 'No scores yet.' : 'Nobody flagged. No staff member crosses the concern thresholds.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500))
          : Column(children: [
              for (var k = 0; k < shown.length; k++) ...[
                if (k > 0) const Divider(height: 1, thickness: 1, color: AppColors.surface200),
                InkWell(
                  onTap: () => _openDetail(shown[k]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(children: [
                      if (top)
                        SizedBox(
                          width: 26,
                          child: k < 3
                              ? Icon(Icons.workspace_premium_rounded,
                                  size: 22, color: [_gold, const Color(0xFF9AA0AE), const Color(0xFFB5794A)][k])
                              : Text('${k + 1}', textAlign: TextAlign.center, style: AppTheme.body(size: 12, color: AppColors.ink400)),
                        ),
                      if (top) const SizedBox(width: 8),
                      _Face(r: shown[k], size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(shown[k].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                          const SizedBox(height: 2),
                          Text(
                            top
                                ? [shown[k].desig, shown[k].code].where((x) => x.isNotEmpty).join(' · ')
                                : (shown[k].reasons.take(2).join(' · ').isEmpty ? shown[k].desig : shown[k].reasons.take(2).join(' · ')),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(shown[k].ix?.round().toString() ?? '—',
                            style: AppTheme.display(size: 19)
                                .copyWith(color: top ? AppColors.signalGreen : AppColors.signalRed)),
                        Text(shown[k].at != null ? '${shown[k].at!.round()}% att.' : 'Index',
                            style: AppTheme.body(size: 10, color: AppColors.ink500)),
                      ]),
                      const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.ink400),
                    ]),
                  ),
                ),
              ],
            ]),
    );
  }

  // ───────────────────────── DIRECTORY ─────────────────────────
  bool _exportingCsv = false;

  /// Same columns as the web `toCsv` (staffStats/analytics.js). Exports the
  /// directory exactly as filtered / sorted on screen.
  Future<void> _exportCsv(List<_R> list) async {
    if (_exportingCsv) return;
    setState(() => _exportingCsv = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final structure = _maps(widget.data['structure']);
      String cName(String id) {
        for (final c in structure) {
          if (_s(c['id']) == id) return _s(c['name']);
        }
        return '';
      }

      String dName(String c, dynamic ids) {
        final col = structure.where((x) => _s(x['id']) == c).toList();
        if (col.isEmpty) return '';
        final depts = _maps(col.first['depts']);
        return [
          for (final d in (ids is List ? ids : const []))
            for (final x in depts)
              if (_s(x['id']) == _s(d)) _s(x['name'])
        ].where((e) => e.isNotEmpty).join(' / ');
      }

      final head = [
        'Name', 'Employee ID', 'College', 'Departments', 'Designation', 'Qualification', 'Employment type', 'Status',
        'Standing', 'Performance index', 'Attendance %', 'On-time %', 'Late periods (90d)', 'Missed punches (90d)',
        'Periods per week', 'Subjects', 'Classes', 'Students taught', 'Student avg score %', 'Leave days (12m)',
        'Pending leave requests', 'Materials approved', 'Question banks approved', 'Code of Ethics accepted',
        'KYC documents missing', 'Joined',
      ];
      final rows = <List<dynamic>>[
        for (final r in list)
          [
            r.name, r.code, cName(_s(r.m['c'])), dName(_s(r.m['c']), r.m['dp']), r.desig, r.m['q'], r.m['ty'] ?? '',
            r.m['st'], r.band, r.ix == null ? '' : r.ix!.round(), r.at ?? '', r.pu == null ? '' : r.pu!.round(),
            r.m['lt'], r.m['ms'], r.m['pw'], r.m['ns'], r.m['nc'], r.m['sn'], r.so ?? '', r.m['ld'], r.m['lp'],
            r.m['ma'], r.m['qa'], r.m['et'] == true ? 'Yes' : 'No', r.m['km'], r.m['jn'] ?? '',
          ],
      ];
      final d = DateTime.now();
      final stamp = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      await exportCsvFile('staff-$stamp.csv', head, rows, subject: 'Staff statistics (${list.length} staff)');
      messenger.showSnackBar(SnackBar(content: Text('Exported ${list.length} staff')));
    } catch (e) {
      messenger.showSnackBar(const SnackBar(content: Text('Export failed. Please try again.')));
    } finally {
      if (mounted) setState(() => _exportingCsv = false);
    }
  }

  Widget _directory(List<_R> rows) {
    final q = _query.trim().toLowerCase();
    final flagDef = _risks.where((r) => r.key == _flag).toList();
    var list = rows.where((r) {
      if (_band.isNotEmpty && r.band != _band) return false;
      if (flagDef.isNotEmpty && !flagDef.first.test(r.m)) return false;
      if (q.isNotEmpty && !r.name.toLowerCase().contains(q) && !r.code.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    int cmp(_R a, _R b) {
      switch (_sort) {
        case 'low':
          return (a.ix ?? 101).compareTo(b.ix ?? 101);
        case 'att':
          return (a.at ?? 101).compareTo(b.at ?? 101);
        case 'late':
          return (b.late ?? -1).compareTo(a.late ?? -1);
        case 'load':
          return b.pw.compareTo(a.pw);
        case 'outcome':
          return (b.so ?? -1).compareTo(a.so ?? -1);
        case 'risk':
          return b.reasons.length.compareTo(a.reasons.length);
        case 'tenure':
          final x = _s(a.m['jn']).isEmpty ? '9' : _s(a.m['jn']);
          final y = _s(b.m['jn']).isEmpty ? '9' : _s(b.m['jn']);
          return x.compareTo(y);
        case 'name':
          return a.name.compareTo(b.name);
        default:
          final c = (b.ix ?? -1).compareTo(a.ix ?? -1);
          return c != 0 ? c : (b.at ?? 0).compareTo(a.at ?? 0);
      }
    }

    list.sort(cmp);
    final pages = math.max(1, (list.length / _pageSize).ceil());
    final page = math.min(_page, pages);
    final view = list.skip((page - 1) * _pageSize).take(_pageSize).toList();
    final ranks = <String, int>{};
    final ranked = rows.where((r) => r.ix != null).toList()
      ..sort((a, b) => (b.ix!).compareTo(a.ix!) != 0 ? b.ix!.compareTo(a.ix!) : (b.at ?? 0).compareTo(a.at ?? 0));
    for (var k = 0; k < ranked.length; k++) {
      ranks[ranked[k].id] = k + 1;
    }

    Widget meter(String label, double? v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: AppTheme.body(size: 10, color: AppColors.ink500)),
            const SizedBox(height: 4),
            if (v == null)
              Text('—', style: AppTheme.body(size: 11, color: AppColors.ink400))
            else
              Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (v / 100).clamp(0, 1),
                      minHeight: 5,
                      color: _scoreColor(v),
                      backgroundColor: AppColors.surface200,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text('${v.round()}', style: AppTheme.body(size: 10.5, weight: FontWeight.w700, color: AppColors.ink900)),
              ]),
          ]),
        );

    return Padding(
      key: _dirKey,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.badge_outlined, size: 18, color: _gold),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('DIRECTORY',
                    style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.gold600)
                        .copyWith(letterSpacing: 1.4)),
                Text('Staff directory (${list.length})', style: AppTheme.display(size: 15)),
              ]),
            ),
            TextButton.icon(
              onPressed: _exportingCsv || list.isEmpty ? null : () => _exportCsv(list),
              icon: _exportingCsv
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download_rounded, size: 16),
              label: const Text('CSV'),
            ),
          ]),
          const SizedBox(height: 12),
          // ── search bar + filter icon on the same line ──
          Row(children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() {
                  _query = v;
                  _page = 1;
                }),
                decoration: const InputDecoration(
                  hintText: 'Search by name or employee ID',
                  prefixIcon: Icon(Icons.search_rounded),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _filterButton(
              active: (_sort != 'rank' ? 1 : 0) +
                  (_band.isNotEmpty ? 1 : 0) +
                  (_flag.isNotEmpty ? 1 : 0),
              onTap: () => _openDirectoryFilters(rows, flagDef),
            ),
          ]),
          if (_flag.isNotEmpty && flagDef.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                label: Text(flagDef.first.action),
                onDeleted: () => setState(() {
                  _flag = '';
                  _page = 1;
                }),
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (view.isEmpty)
            _empty('No staff match.\nTry a different search, segment or flag.')
          else
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.surface200),
              ),
              child: Column(children: [
                for (var k = 0; k < view.length; k++) ...[
                  if (k > 0) const Divider(height: 1, thickness: 1, indent: 66, color: AppColors.surface200),
                  _staffTile(view[k], ranks[view[k].id]),
                ],
              ]),
            ),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: Text(
                list.isEmpty
                    ? '0 results'
                    : '${(page - 1) * _pageSize + 1}–${math.min(page * _pageSize, list.length)} of ${list.length}',
                style: AppTheme.body(size: 11.5, color: AppColors.ink500),
              ),
            ),
            IconButton(
              onPressed: page <= 1 ? null : () => setState(() => _page = page - 1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Text('$page / $pages', style: AppTheme.body(size: 12, weight: FontWeight.w700)),
            IconButton(
              onPressed: page >= pages ? null : () => setState(() => _page = page + 1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ]),
        ]),
      ),
    );
  }

  /// Square filter-icon button with an active-filter count badge.
  Widget _filterButton({required int active, required VoidCallback onTap}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: Material(
            color: active > 0 ? _navy : AppColors.surface200,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Icon(
                Icons.tune_rounded,
                size: 20,
                color: active > 0 ? _gold : _navy,
              ),
            ),
          ),
        ),
        if (active > 0)
          Positioned(
            right: -4,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: _gold,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                '$active',
                style: const TextStyle(
                  color: _navyDeep,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Sort + segment + flag controls in a bottom sheet.
  void _openDirectoryFilters(List<_R> rows, List<_Risk> flagDef) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setSheet) {
          void apply(VoidCallback fn) {
            setState(fn);
            setSheet(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.tune_rounded,
                        size: 18, color: AppColors.gold600),
                    const SizedBox(width: 8),
                    Text('Filter & sort', style: AppTheme.display(size: 16)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => apply(() {
                        _sort = 'rank';
                        _band = '';
                        _flag = '';
                        _page = 1;
                      }),
                      icon: const Icon(Icons.restart_alt_rounded, size: 16),
                      label: const Text('Reset'),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    'SORT BY',
                    style: AppTheme.body(
                            size: 9.5,
                            weight: FontWeight.w700,
                            color: AppColors.ink500)
                        .copyWith(letterSpacing: 1),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _sort,
                    isExpanded: true,
                    isDense: true,
                    decoration: const InputDecoration(
                        border: OutlineInputBorder(), isDense: true),
                    items: [
                      for (final e in _sorts.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => apply(() {
                      _sort = v ?? 'rank';
                      _page = 1;
                    }),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'SEGMENT',
                    style: AppTheme.body(
                            size: 9.5,
                            weight: FontWeight.w700,
                            color: AppColors.ink500)
                        .copyWith(letterSpacing: 1),
                  ),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final b in ['', ..._bands])
                      ChoiceChip(
                        label: Text(b.isEmpty
                            ? 'All'
                            : '$b · ${rows.where((r) => r.band == b).length}'),
                        selected: _band == b && _flag.isEmpty,
                        onSelected: (_) => apply(() {
                          _band = b;
                          _flag = '';
                          _page = 1;
                        }),
                      ),
                  ]),
                  if (_flag.isNotEmpty && flagDef.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'FLAG',
                      style: AppTheme.body(
                              size: 9.5,
                              weight: FontWeight.w700,
                              color: AppColors.ink500)
                          .copyWith(letterSpacing: 1),
                    ),
                    const SizedBox(height: 6),
                    InputChip(
                      label: Text(flagDef.first.action),
                      onDeleted: () => apply(() {
                        _flag = '';
                        _page = 1;
                      }),
                    ),
                  ],
                ],
              ),
            ),
          );
        });
      },
    );
  }

  // ───────────────────────── STAFF TILE (mobile list row) ─────────────────────────
  Widget _staffTile(_R r, int? rank) {
    final bandC = _bandColor[r.band] ?? AppColors.ink400;
    final sub = [r.desig, r.code].where((x) => x.isNotEmpty).join(' · ');

    InlineSpan stat(String label, double? v) => TextSpan(children: [
          TextSpan(text: '$label ', style: AppTheme.body(size: 11, color: AppColors.ink500)),
          TextSpan(
              text: v == null ? '—' : '${v.round()}%',
              style: AppTheme.body(size: 11, weight: FontWeight.w700, color: v == null ? AppColors.ink400 : _scoreColor(v))),
        ]);
    const gap = TextSpan(text: '    ');

    final meta = [
      r.pw > 0 ? '${r.pw} periods/wk' : 'No timetable',
      if (rank != null) 'Rank #$rank',
      if (r.active && r.today.isNotEmpty) r.today,
    ].join(' · ');

    return InkWell(
      onTap: () => _openDetail(r),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Face(r: r, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(r.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                ),
                if (r.m['hod'] == true) ...[
                  const SizedBox(width: 6),
                  const AppBadge('HOD', tone: AppColors.gold600),
                ],
              ]),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                ),
              const SizedBox(height: 7),
              Text.rich(TextSpan(children: [
                stat('Att', r.at),
                gap,
                stat('On time', r.pu),
                gap,
                stat('Results', r.so),
              ])),
              const SizedBox(height: 4),
              Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 10.5, color: AppColors.ink400)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(r.ix?.round().toString() ?? '—',
                style: AppTheme.display(size: 20).copyWith(color: bandC)),
            Text('Index', style: AppTheme.body(size: 9.5, color: AppColors.ink500)),
            const SizedBox(height: 4),
            Text(r.band,
                style: AppTheme.body(size: 10.5, weight: FontWeight.w700, color: bandC)),
          ]),
          const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.ink400),
        ]),
      ),
    );
  }

  // ───────────────────────── DETAIL SHEET ─────────────────────────
  void _openDetail(_R r) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        Widget tile(String label, String value, Color? c) => Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.surface200),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label.toUpperCase(),
                    style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500)
                        .copyWith(letterSpacing: .8)),
                const SizedBox(height: 4),
                Text(value, style: AppTheme.display(size: 18).copyWith(color: c)),
              ]),
            );
        final w = (MediaQuery.of(ctx).size.width - 40 - 10) / 2;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _Face(r: r, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.name, style: AppTheme.display(size: 18)),
                    Text([r.desig, r.code].where((x) => x.isNotEmpty).join(' · '),
                        style: AppTheme.body(size: 12, color: AppColors.ink500)),
                  ]),
                ),
                AppBadge(r.band, tone: _bandColor[r.band] ?? AppColors.ink400),
              ]),
              const SizedBox(height: 16),
              Wrap(spacing: 10, runSpacing: 10, children: [
                SizedBox(width: w, child: tile('Index', r.ix?.round().toString() ?? '—', _scoreColor(r.ix))),
                SizedBox(width: w, child: tile('Attendance', _pct(r.at, digits: 1), _scoreColor(r.at))),
                SizedBox(width: w, child: tile('On time', _pct(r.pu, digits: 1), _scoreColor(r.pu))),
                SizedBox(width: w, child: tile('Student results', _pct(r.so, digits: 1), _scoreColor(r.so))),
                SizedBox(width: w, child: tile('Weekly load', r.pw > 0 ? '${r.pw} periods' : '—', null)),
                SizedBox(width: w, child: tile('Today', r.today.isEmpty ? '—' : r.today, null)),
              ]),
              const SizedBox(height: 18),
              Text('FLAGS',
                  style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500).copyWith(letterSpacing: 1)),
              const SizedBox(height: 6),
              if (r.reasons.isEmpty)
                Text('No risk flags. All clear.', style: AppTheme.body(size: 12.5, color: AppColors.ink500))
              else
                for (final f in r.reasons)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(color: AppColors.signalAmber, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(f, style: AppTheme.body(size: 12.5, color: AppColors.ink900))),
                    ]),
                  ),
            ]),
          ),
        );
      },
    );
  }

  // ───────────────────────── shared UI bits ─────────────────────────
  Widget _panel(String eyebrow, String title, IconData icon, Widget child) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 18, color: _gold),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(eyebrow.toUpperCase(),
                      style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.gold600)
                          .copyWith(letterSpacing: 1.4)),
                  Text(title, style: AppTheme.display(size: 15)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            child,
          ]),
        ),
      );

  Widget _bar(String label, int count, int max, Color color) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: AppTheme.body(size: 12.5))),
            Text('$count', style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppColors.ink900)),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: max == 0 ? 0 : count / max,
              minHeight: 6,
              color: color,
              backgroundColor: AppColors.surface200,
            ),
          ),
        ]),
      );

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(text, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
        ),
      );
}

// ════════════════════════════════════════════════════════════════
//  Aggregates
// ════════════════════════════════════════════════════════════════
class _Stats {
  final int n, active;
  final Map<String, int> bandCount;
  final double? avgAtt, avgPunct, avgOutcome, avgIx, fullPct, salaryPct;
  final int? health;
  _Stats._(this.n, this.active, this.bandCount, this.avgAtt, this.avgPunct, this.avgOutcome, this.avgIx,
      this.fullPct, this.salaryPct, this.health);

  factory _Stats.of(List<_R> rows) {
    final n = rows.length;
    final bc = {for (final b in _bands) b: 0};
    for (final r in rows) {
      bc[r.band] = (bc[r.band] ?? 0) + 1;
    }
    final avgAtt = _avg(rows.map((r) => r.at));
    final avgPunct = _avg(rows.map((r) => r.pu));
    final avgOutcome = _avg(rows.map((r) => r.so));
    final avgIx = _avg(rows.map((r) => r.ix));
    final full = n == 0
        ? null
        : rows.where((r) => r.m['rg'] == true && r.m['et'] == true && _i(r.m['km']) == 0).length / n * 100;
    final paySet = rows.where((r) => _s(r.m['ps']).isNotEmpty).toList();
    final salary = paySet.isEmpty ? null : paySet.where((r) => r.m['ps'] == 'Paid').length / paySet.length * 100;
    final parts = [avgAtt, avgPunct, avgOutcome, full, salary].whereType<double>().toList();
    final health = parts.isEmpty ? null : (parts.reduce((a, b) => a + b) / parts.length).round();
    return _Stats._(n, rows.where((r) => r.active).length, bc, avgAtt, avgPunct, avgOutcome, avgIx, full, salary, health);
  }
}

class _Group {
  final String id, name;
  final int count, concern;
  final double? index, att, outcome;
  _Group({
    required this.id,
    required this.name,
    required this.count,
    required this.index,
    required this.att,
    required this.outcome,
    required this.concern,
  });
}

// ════════════════════════════════════════════════════════════════
//  Small widgets
// ════════════════════════════════════════════════════════════════
class _Kpi extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color? color;
  final double? meter;
  final String? hint;
  final VoidCallback? onTap;
  const _Kpi({required this.icon, required this.label, required this.value, this.color, this.meter, this.hint, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 15, color: _gold),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 11, weight: FontWeight.w500, color: AppColors.ink500)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: AppTheme.display(size: 24).copyWith(color: color)),
            ),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (meter != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (meter! / 100).clamp(0, 1),
                  minHeight: 5,
                  color: color ?? _gold,
                  backgroundColor: AppColors.surface200,
                ),
              ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 10, color: AppColors.ink500)),
            ],
          ]),
        ]),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  final _R r;
  final double size;
  const _Face({required this.r, required this.size});

  @override
  Widget build(BuildContext context) {
    final parts = r.name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final initials = parts.isEmpty ? '?' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    final c = _bandColor[r.band] ?? AppColors.ink400;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withOpacity(.14), shape: BoxShape.circle, border: Border.all(color: c.withOpacity(.5))),
      child: Text(initials, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: size * .34)),
    );
  }
}

class _ColumnBars extends StatelessWidget {
  final List<(String, int, Color)> items;
  const _ColumnBars({required this.items});

  @override
  Widget build(BuildContext context) {
    final mx = items.map((e) => e.$2).fold<int>(1, math.max);
    return SizedBox(
      height: 130,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final it in items)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text('${it.$2}', style: AppTheme.body(size: 11, weight: FontWeight.w700, color: AppColors.ink900)),
                const SizedBox(height: 4),
                Container(
                  height: math.max(4, it.$2 / mx * 80),
                  decoration: BoxDecoration(color: it.$3, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
                ),
                const SizedBox(height: 6),
                Text(it.$1, maxLines: 1, style: AppTheme.body(size: 10, color: AppColors.ink500)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _Ring extends StatelessWidget {
  final double value, size, stroke;
  final Color color, track;
  final Widget child;
  const _Ring({required this.value, required this.size, required this.stroke, required this.color, required this.track, required this.child});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(value.clamp(0, 100).toDouble(), stroke, color, track),
          child: Center(child: child),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final double value, stroke;
  final Color color, track;
  _RingPainter(this.value, this.stroke, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    if (value > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value / 100, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter o) =>
      o.value != value || o.color != color || o.track != track || o.stroke != stroke;
}

class _Donut extends StatelessWidget {
  final double size;
  final List<double> segments;
  final List<Color> colors;
  final String centre, sub;
  const _Donut({required this.size, required this.segments, required this.colors, required this.centre, required this.sub});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _DonutPainter(segments, colors),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(centre, style: AppTheme.display(size: 24)),
              Text(sub, style: AppTheme.body(size: 10, color: AppColors.ink500)),
            ]),
          ),
        ),
      );
}

class _DonutPainter extends CustomPainter {
  final List<double> segments;
  final List<Color> colors;
  _DonutPainter(this.segments, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final total = segments.fold<double>(0, (a, b) => a + b);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    if (total == 0) {
      p.color = AppColors.surface200;
      canvas.drawArc(rect, 0, math.pi * 2, false, p);
      return;
    }
    var start = -math.pi / 2;
    for (var k = 0; k < segments.length; k++) {
      if (segments[k] <= 0) continue;
      final sweep = math.pi * 2 * segments[k] / total;
      p.color = colors[k];
      canvas.drawArc(rect, start, math.max(0.0, sweep - 0.03), false, p);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter o) => o.segments != segments;
}