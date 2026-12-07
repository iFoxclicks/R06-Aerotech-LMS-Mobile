import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/student/flutter__async_screen.dart';

// ════════════════════════════════════════════════════════════════
//  ASSESSMENT REPORTS (mobile) — mirrors web AssessmentReports.jsx
//  GET /api/master-dashboard/assessment-reports[/:id]
//
//  Replaces MasterAssessmentReportsScreen + MasterAssessmentDetailScreen
//  that used to live in master_reports_screens.dart (re-exported there).
// ════════════════════════════════════════════════════════════════

const _navy = Color(0xFF142C57);
const _navyDeep = Color(0xFF0B1B3A);
const _gold = Color(0xFFD4A06A);
const _goldSoft = Color(0xFFF7E9D6);
const _pageSize = 12;

// ───────────── tiny helpers ─────────────
double? _d(dynamic v) => v is num ? v.toDouble() : null;
int _i(dynamic v) => v is num ? v.toInt() : 0;
String _s(dynamic v) => v == null ? '' : v.toString();

List<Map<String, dynamic>> _maps(dynamic v) =>
    (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

String _pct(double? v, {int digits = 0}) => v == null ? '—' : '${v.toStringAsFixed(digits)}%';

Color _scoreColor(double? v) {
  if (v == null) return AppColors.ink400;
  if (v >= 85) return AppColors.signalGreen;
  if (v >= 70) return AppColors.gold600;
  if (v >= 55) return AppColors.signalAmber;
  return AppColors.signalRed;
}

String _ago(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '—';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  return '${t.day}/${t.month}/${t.year}';
}

// ───────────── aggregates ─────────────
/// Same idea as the web `summarize`: score stats use graded attempts only
/// (passed / not passed); attempts still in review are counted separately.
class _Sum {
  final int n, students, pass, fail, review;
  final double? avg, best, worst;
  final int? passRate, firstTry;
  const _Sum(this.n, this.students, this.pass, this.fail, this.review, this.avg, this.best, this.worst,
      this.passRate, this.firstTry);

  factory _Sum.of(Iterable<Map<String, dynamic>> rows) {
    var n = 0, pass = 0, fail = 0, review = 0, first = 0, firstPass = 0;
    final st = <String>{};
    final graded = <double>[];
    for (final r in rows) {
      n++;
      st.add(_s(r['s']));
      final o = _s(r['o']);
      if (o == 'p') {
        pass++;
      } else if (o == 'f') {
        fail++;
      } else {
        review++;
      }
      if (o == 'p' || o == 'f') {
        graded.add(_d(r['pct']) ?? 0);
        if (_i(r['no']) == 1) {
          first++;
          if (o == 'p') firstPass++;
        }
      }
    }
    double? avg, best, worst;
    if (graded.isNotEmpty) {
      avg = double.parse((graded.reduce((a, b) => a + b) / graded.length).toStringAsFixed(1));
      best = graded.reduce((a, b) => a > b ? a : b);
      worst = graded.reduce((a, b) => a < b ? a : b);
    }
    return _Sum(
      n,
      st.length,
      pass,
      fail,
      review,
      avg,
      best,
      worst,
      (pass + fail) == 0 ? null : (pass / (pass + fail) * 100).round(),
      first == 0 ? null : (firstPass / first * 100).round(),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  Screen
// ════════════════════════════════════════════════════════════════
class MasterAssessmentReportsScreen extends StatelessWidget {
  const MasterAssessmentReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<Map<String, dynamic>>(
      loader: ApiService.getMasterAssessmentReports,
      builder: (ctx, data, reload) => _AssessmentReportsView(data: data, onRefresh: () => reload()),
    );
  }
}

class _AssessmentReportsView extends StatefulWidget {
  final Map<String, dynamic> data;
  final VoidCallback onRefresh;
  const _AssessmentReportsView({required this.data, required this.onRefresh});

  @override
  State<_AssessmentReportsView> createState() => _AssessmentReportsViewState();
}

class _AssessmentReportsViewState extends State<_AssessmentReportsView> {
  String _q = '';
  String _college = '';
  String _dept = '';
  String _type = ''; // '', Unit, Final
  String _period = 'all'; // all, 7, 30, 90
  String _view = 'assessments'; // assessments | attempts
  String _sort = 'attempts';
  int _show = _pageSize;

  static const _sorts = {
    'attempts': 'Most attempted',
    'recent': 'Most recent',
    'avg': 'Highest avg. score',
    'low': 'Lowest pass rate',
  };

  void _set(VoidCallback f) => setState(() {
        f();
        _show = _pageSize;
      });

  void _open(String id, String title) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MasterAssessmentDetailScreen(id: id, title: title)));
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data['hasData'] != true) {
      return ListView(children: [
        const PageHeader(
          eyebrow: 'Insights',
          title: 'Assessment Reports',
          description: 'Attempts, pass rates and difficulty across all assessments.',
        ),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              'No assessments attempted yet.\nAs soon as students submit unit or final assessments they will appear here.',
              textAlign: TextAlign.center,
              style: AppTheme.body(size: 13, color: AppColors.ink500),
            ),
          ),
        ),
      ]);
    }

    final colleges = _maps(data['colleges']);
    final assessments = _maps(data['assessments']);
    final byId = {for (final a in assessments) _s(a['id']): a};
    final stuById = {for (final s in _maps(data['students'])) _s(s['i']): s};
    final depts = () {
      for (final c in colleges) {
        if (_s(c['id']) == _college) return _maps(c['depts']);
      }
      return <Map<String, dynamic>>[];
    }();

    final since = _period == 'all' ? null : DateTime.now().subtract(Duration(days: int.parse(_period)));
    final needle = _q.trim().toLowerCase();
    final filtered = _maps(data['attempts']).where((r) {
      final a = byId[_s(r['a'])];
      final s = stuById[_s(r['s'])];
      if (a == null) return false;
      if (_type.isNotEmpty && _s(a['type']) != _type) return false;
      if (_college.isNotEmpty && _s(s?['c']) != _college) return false;
      if (_dept.isNotEmpty && _s(s?['d']) != _dept) return false;
      if (since != null) {
        final t = DateTime.tryParse(_s(r['at']));
        if (t == null || t.isBefore(since)) return false;
      }
      if (needle.isNotEmpty) {
        final hay = '${_s(s?['n'])} ${_s(s?['r'])} ${_s(a['title'])} ${_s(a['subject'])} ${_s(a['code'])} ${_s(a['unit'])}'
            .toLowerCase();
        if (!hay.contains(needle)) return false;
      }
      return true;
    }).toList();

    final sum = _Sum.of(filtered);

    // per-assessment cards
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final r in filtered) {
      grouped.putIfAbsent(_s(r['a']), () => []).add(r);
    }
    final cards = [
      for (final e in grouped.entries)
        _Card(
          a: byId[e.key]!,
          sum: _Sum.of(e.value),
          last: e.value.fold<String>('', (m, r) => _s(r['at']).compareTo(m) > 0 ? _s(r['at']) : m),
        ),
    ];
    int cmp(_Card x, _Card y) {
      switch (_sort) {
        case 'recent':
          return y.last.compareTo(x.last);
        case 'avg':
          return (y.sum.avg ?? -1).compareTo(x.sum.avg ?? -1);
        case 'low':
          return (x.sum.passRate ?? 101).compareTo(y.sum.passRate ?? 101);
        default:
          return y.sum.n.compareTo(x.sum.n);
      }
    }

    cards.sort(cmp);

    final filtersOn = _q.isNotEmpty || _college.isNotEmpty || _dept.isNotEmpty || _type.isNotEmpty || _period != 'all';

    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _hero(sum, cards.length, _s(data['generatedAt'])),
        _filters(colleges, depts, filtersOn, filtered.length),
        _viewToggle(cards.length, filtered.length),
        if (_view == 'assessments') ...[
          if (cards.isEmpty)
            _note('No assessments match.\nTry widening the period or clearing a filter.')
          else ...[
            for (final c in cards.take(_show))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: _assessmentCard(c),
              ),
            if (cards.length > _show) _moreButton(cards.length - _show, _pageSize),
          ],
        ] else ...[
          if (filtered.isEmpty)
            _note('No attempts match.\nTry widening the period or clearing a filter.')
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: AppCard(
                child: Column(children: [
                  for (var k = 0; k < filtered.take(_show).length; k++) ...[
                    if (k > 0) Divider(height: 1, color: AppColors.surface200),
                    _attemptRow(filtered[k], stuById[_s(filtered[k]['s'])], byId[_s(filtered[k]['a'])]),
                  ],
                ]),
              ),
            ),
            if (filtered.length > _show) _moreButton(filtered.length - _show, _pageSize * 2),
          ],
        ],
        if (data['truncated'] == true)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Showing the latest ${_maps(data['attempts']).length} of ${_i(data['totalAttempts'])} attempts.',
              textAlign: TextAlign.center,
              style: AppTheme.body(size: 11, color: AppColors.ink500),
            ),
          ),
      ],
    );
  }

  // ───────────────────────── HERO ─────────────────────────
  Widget _hero(_Sum s, int assessmentCount, String generatedAt) {
    Widget tile(IconData icon, String label, String value, String hint) => Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withOpacity(.12)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(icon, size: 14, color: _gold),
              const SizedBox(width: 6),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 11, weight: FontWeight.w500, color: Colors.white70)),
              ),
            ]),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: AppTheme.display(size: 22).copyWith(color: Colors.white, height: 1)),
            ),
            const SizedBox(height: 5),
            Text(hint,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 10.5, color: Colors.white54)),
          ]),
        );

    final tiles = [
      tile(Icons.fact_check_outlined, 'Attempts submitted', '${s.n}', '$assessmentCount assessments'),
      tile(Icons.groups_outlined, 'Students assessed', '${s.students}', '${s.review} awaiting review'),
      tile(Icons.track_changes_rounded, 'Average score', s.avg == null ? '—' : '${s.avg!.toStringAsFixed(1)}%',
          s.best != null ? 'Best ${s.best!.round()}% · Low ${s.worst!.round()}%' : 'No graded attempts'),
      tile(Icons.verified_outlined, 'Pass rate', s.passRate == null ? '—' : '${s.passRate}%',
          s.firstTry != null ? '${s.firstTry}% pass on first try' : 'No graded attempts'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_navyDeep, _navy]),
          boxShadow: [BoxShadow(color: _navyDeep.withOpacity(.35), blurRadius: 24, offset: const Offset(0, 12))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('INSIGHTS',
                    style: AppTheme.body(size: 10, weight: FontWeight.w700, color: _gold).copyWith(letterSpacing: 2.2)),
                const SizedBox(height: 4),
                Text('Assessment Reports',
                    style: AppTheme.display(size: 26).copyWith(color: Colors.white, height: 1.1)),
              ]),
            ),
            IconButton(
              onPressed: widget.onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 18, color: Colors.white),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withOpacity(.1),
                side: BorderSide(color: Colors.white.withOpacity(.15)),
              ),
            ),
          ]),
          if (generatedAt.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withOpacity(.15)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(color: Color(0xFF34D399), shape: BoxShape.circle)),
                const SizedBox(width: 7),
                Text('Live · ${_ago(generatedAt)}', style: AppTheme.body(size: 11, color: Colors.white70)),
              ]),
            ),
          ],
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: tiles[0]),
            const SizedBox(width: 10),
            Expanded(child: tiles[1]),
          ]),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: tiles[2]),
            const SizedBox(width: 10),
            Expanded(child: tiles[3]),
          ]),
        ]),
      ),
    );
  }

  // ───────────────────────── FILTERS ─────────────────────────
  int _activeFilterCount() =>
      (_college.isNotEmpty ? 1 : 0) + (_dept.isNotEmpty ? 1 : 0) + (_type.isNotEmpty ? 1 : 0) + (_period != 'all' ? 1 : 0);

  Widget _filters(List<Map<String, dynamic>> colleges, List<Map<String, dynamic>> depts, bool on, int matches) {
    final count = _activeFilterCount();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: TextField(
              onChanged: (v) => _set(() => _q = v),
              decoration: const InputDecoration(
                hintText: 'Search student, assessment...',
                prefixIcon: Icon(Icons.search_rounded),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Badge(
            isLabelVisible: count > 0,
            label: Text('$count'),
            child: IconButton.outlined(
              onPressed: () => _openFilterSheet(colleges),
              icon: const Icon(Icons.tune_rounded, size: 20),
              tooltip: 'Filters',
            ),
          ),
        ]),
        if (on) ...[
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: Text('$matches attempts match',
                  style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            ),
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => _set(() {
                _q = '';
                _college = '';
                _dept = '';
                _type = '';
                _period = 'all';
              }),
              child: const Text('Clear'),
            ),
          ]),
        ],
      ]),
    );
  }

  void _openFilterSheet(List<Map<String, dynamic>> colleges) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        List<Map<String, dynamic>> depts = [];
        for (final c in colleges) {
          if (_s(c['id']) == _college) depts = _maps(c['depts']);
        }

        void apply(VoidCallback f) {
          _set(f);
          setSheet(() {});
        }

        Widget label(String t) => Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Text(t, style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
            );

        Widget dropdown(String value, Map<String, String> options, String placeholder, ValueChanged<String> onChanged) =>
            DropdownButtonFormField<String>(
              value: value.isEmpty || options.containsKey(value) ? value : '',
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
              items: [
                DropdownMenuItem(value: '', child: Text(placeholder, overflow: TextOverflow.ellipsis)),
                for (final e in options.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => apply(() => onChanged(v ?? '')),
            );

        Widget chips(Map<String, String> opts, String selected, ValueChanged<String> onChanged) => Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final e in opts.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: selected == e.key,
                    onSelected: (_) => apply(() => onChanged(e.key)),
                  ),
              ],
            );

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Filters', style: AppTheme.display(size: 18)),
                label('Type'),
                chips(const {'': 'All', 'Unit': 'Unit', 'Final': 'Final'}, _type, (v) => _type = v),
                label('Period'),
                chips(const {'7': '7D', '30': '30D', '90': '90D', 'all': 'All time'}, _period, (v) => _period = v),
                label('College'),
                dropdown(_college, {for (final c in colleges) _s(c['id']): _s(c['name'])}, 'All colleges', (v) {
                  _college = v;
                  _dept = '';
                }),
                label('Department'),
                dropdown(_dept, {for (final d in depts) _s(d['id']): _s(d['name'])}, 'All departments', (v) => _dept = v),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
                ),
              ]),
            ),
          ),
        );
      }),
    );
  }

  // ───────────────────────── LISTS ─────────────────────────
  Widget _viewToggle(int cardCount, int attemptCount) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            ButtonSegment(value: 'assessments', label: Text('Assessments ($cardCount)')),
            ButtonSegment(value: 'attempts', label: Text('Attempts ($attemptCount)')),
          ],
          selected: {_view},
          onSelectionChanged: (v) => _set(() => _view = v.first),
        ),
        if (_view == 'assessments') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _sort,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(
                border: OutlineInputBorder(), isDense: true, prefixIcon: Icon(Icons.sort_rounded, size: 18)),
            items: [for (final e in _sorts.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _sort = v ?? 'attempts'),
          ),
        ],
      ]),
    );
  }

  Widget _assessmentCard(_Card c) {
    final a = c.a;
    final s = c.sum;
    final isFinal = _s(a['type']) == 'Final';
    final avgColor = _scoreColor(s.avg ?? 0);
    final pr = s.passRate;

    Widget stat(String k, String v) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surface50,
              border: Border.all(color: AppColors.surface200),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(children: [
              Text(v, style: AppTheme.display(size: 15).copyWith(height: 1)),
              const SizedBox(height: 4),
              Text(k, style: AppTheme.body(size: 10, color: AppColors.ink500)),
            ]),
          ),
        );

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _open(_s(a['id']), _s(a['title'])),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isFinal ? _navy : _goldSoft.withOpacity(.6),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: isFinal ? _navy : _gold.withOpacity(.5)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(isFinal ? Icons.emoji_events_outlined : Icons.layers_outlined,
                          size: 11, color: isFinal ? _gold : AppColors.gold600),
                      const SizedBox(width: 4),
                      Text(isFinal ? 'FINAL' : 'UNIT',
                          style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: isFinal ? _gold : AppColors.gold600)
                              .copyWith(letterSpacing: .8)),
                    ]),
                  ),
                  if (_s(a['code']).isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(_s(a['code']), style: AppTheme.body(size: 10, color: AppColors.ink500)),
                  ],
                ]),
                const SizedBox(height: 8),
                Text(_s(a['title']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(size: 15).copyWith(height: 1.25)),
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.menu_book_outlined, size: 12, color: AppColors.ink500),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(_s(a['subject']),
                        overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                  ),
                ]),
              ]),
            ),
            const SizedBox(width: 10),
            _Ring(
              value: (pr ?? 0).toDouble(),
              size: 58,
              stroke: 6,
              color: (pr ?? 0) >= 60 ? AppColors.signalGreen : AppColors.signalRed,
              track: AppColors.surface200,
              child: Text(pr == null ? '—' : '$pr%', style: AppTheme.display(size: 12.5)),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text('Average score', style: AppTheme.body(size: 11, color: AppColors.ink500))),
            Text(s.avg == null ? '—' : '${s.avg!.toStringAsFixed(1)}%',
                style: AppTheme.display(size: 13).copyWith(color: avgColor)),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ((s.avg ?? 0) / 100).clamp(0, 1),
              minHeight: 6,
              color: avgColor,
              backgroundColor: AppColors.surface200,
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            stat('Attempts', '${s.n}'),
            const SizedBox(width: 8),
            stat('Students', '${s.students}'),
            const SizedBox(width: 8),
            stat('First try', s.firstTry == null ? '—' : '${s.firstTry}%'),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            const Icon(Icons.schedule_rounded, size: 12, color: AppColors.ink500),
            const SizedBox(width: 4),
            Expanded(
              child: Text(c.last.isEmpty ? 'No attempts' : _ago(c.last),
                  style: AppTheme.body(size: 11, color: AppColors.ink500)),
            ),
            Text('Open report', style: AppTheme.body(size: 11.5, weight: FontWeight.w700, color: AppColors.gold600)),
            const SizedBox(width: 2),
            const Icon(Icons.north_east_rounded, size: 13, color: AppColors.gold600),
          ]),
        ]),
      ),
    );
  }

  Widget _attemptRow(Map<String, dynamic> r, Map<String, dynamic>? student, Map<String, dynamic>? assessment) {
    final o = _s(r['o']);
    final review = o != 'p' && o != 'f';
    final pct = _d(r['pct']);
    final color = review ? AppColors.signalAmber : _scoreColor(pct);
    final name = _s(student?['n']).isEmpty ? 'Student' : _s(student?['n']);
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final initials = (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();

    return InkWell(
      onTap: () => _open(_s(r['a']), _s(assessment?['title'])),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: _navy.withOpacity(.1), shape: BoxShape.circle),
            child: Text(initials, style: const TextStyle(color: _navy, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
                ),
                if (_s(student?['r']).isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(_s(student?['r']), style: AppTheme.body(size: 10, color: AppColors.ink500)),
                ],
              ]),
              Text(
                '${_s(assessment?['title'])}${_s(assessment?['subject']).isEmpty ? '' : ' · ${_s(assessment?['subject'])}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 11, color: AppColors.ink500),
              ),
              const SizedBox(height: 5),
              Row(children: [
                AppBadge(o == 'p' ? 'Passed' : o == 'f' ? 'Not passed' : 'In review', tone: color),
                const SizedBox(width: 8),
                Text('Attempt ${_i(r['no'])}', style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(review ? '—' : '${(pct ?? 0).round()}%', style: AppTheme.display(size: 16).copyWith(color: color)),
            Text(_ago(_s(r['at'])), style: AppTheme.body(size: 10, color: AppColors.ink500)),
          ]),
        ]),
      ),
    );
  }

  Widget _moreButton(int remaining, int step) => Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: OutlinedButton(
            onPressed: () => setState(() => _show += step),
            child: Text('Show more ($remaining)'),
          ),
        ),
      );

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(text, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
        ),
      );
}

class _Card {
  final Map<String, dynamic> a;
  final _Sum sum;
  final String last;
  _Card({required this.a, required this.sum, required this.last});
}

// ════════════════════════════════════════════════════════════════
//  Ring
// ════════════════════════════════════════════════════════════════
class _Ring extends StatelessWidget {
  final double value, size, stroke;
  final Color color, track;
  final Widget child;
  const _Ring({
    required this.value,
    required this.size,
    required this.stroke,
    required this.color,
    required this.track,
    required this.child,
  });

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
    const full = 6.283185307179586;
    canvas.drawArc(rect, 0, full, false, base);
    if (value > 0) canvas.drawArc(rect, -1.5707963267948966, full * value / 100, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter o) =>
      o.value != value || o.color != color || o.track != track || o.stroke != stroke;
}

// ════════════════════════════════════════════════════════════════
//  Detail screen (unchanged behaviour; moved here from master_reports_screens.dart)
// ════════════════════════════════════════════════════════════════
class _AttemptAgg {
  int attempts = 0;
  int pass = 0;
  int fail = 0;
  int review = 0;
  final Set<String> students = {};
  double pctSum = 0;
  String latest = '';
  double? get avg => attempts == 0 ? null : pctSum / attempts;
  double? get passRate => (pass + fail) == 0 ? null : pass / (pass + fail) * 100;
}

_AttemptAgg _aggregate(Iterable<Map<String, dynamic>> attempts) {
  final a = _AttemptAgg();
  for (final t in attempts) {
    a.attempts += 1;
    a.pctSum += _d(t['pct']) ?? 0;
    a.students.add(_s(t['s']));
    switch (_s(t['o'])) {
      case 'p':
        a.pass += 1;
        break;
      case 'f':
        a.fail += 1;
        break;
      default:
        a.review += 1;
    }
    final at = _s(t['at']);
    if (at.compareTo(a.latest) > 0) a.latest = at;
  }
  return a;
}

Widget _tileGrid(List<StatTile> tiles) => GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.55,
      children: tiles,
    );

Widget _section(String title, Widget child) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTheme.display(size: 15)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );

Widget _barRow(String label, int count, int total, Color color) {
  final frac = total == 0 ? 0.0 : count / total;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(label, style: AppTheme.body(size: 12.5))),
          Text('$count', style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppColors.ink900)),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: frac,
            minHeight: 6,
            color: color,
            backgroundColor: AppColors.surface200,
          ),
        ),
      ],
    ),
  );
}

class MasterAssessmentDetailScreen extends StatelessWidget {
  final String id;
  final String title;
  const MasterAssessmentDetailScreen({super.key, required this.id, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: AsyncScreen<Map<String, dynamic>>(
          loader: () => ApiService.getMasterAssessmentReportDetail(id),
          builder: (ctx, data, reload) {
            final a = (data['assessment'] as Map?)?.cast<String, dynamic>() ?? {};
            final attempts = _maps(data['attempts']);
            final agg = _aggregate(attempts);
            final hard = _maps(data['hardQuestions']);
            final topics = _maps(data['topics']);
            return ListView(
              padding: const EdgeInsets.only(bottom: 24, top: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    [
                      _s(a['subject']),
                      _s(a['type']),
                      if (a['year'] != null) 'Year ${a['year']}',
                      if (a['sem'] != null) 'Sem ${a['sem']}',
                    ].where((x) => x.isNotEmpty).join(' · '),
                    style: AppTheme.body(size: 12, color: AppColors.ink500),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _tileGrid([
                    StatTile(label: 'Attempts', value: '${agg.attempts}'),
                    StatTile(label: 'Students', value: '${agg.students.length}'),
                    StatTile(label: 'Pass Rate', value: _pct(agg.passRate, digits: 1), valueColor: _scoreColor(agg.passRate)),
                    StatTile(label: 'Avg. Score', value: _pct(agg.avg, digits: 1), valueColor: _scoreColor(agg.avg)),
                    StatTile(label: 'Questions', value: '${_i(a['questionCount'])}'),
                    StatTile(
                      label: 'Pass mark',
                      value: a['passMarks'] != null ? '${a['passMarks']} marks' : '${_i(a['passPct'])}%',
                    ),
                  ]),
                ),
                _section(
                  'Hardest questions',
                  Column(children: [
                    if (hard.isEmpty)
                      Text('Not enough attempts yet.', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                    for (var k = 0; k < hard.length; k++) _QuestionTile(q: hard[k], index: k + 1),
                  ]),
                ),
                _section(
                  'Weak topics',
                  Column(children: [
                    if (topics.isEmpty)
                      Text('Not enough attempts yet.', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                    for (final t in topics)
                      _barRow('${_s(t['t'])}  (${_i(t['w'])} of ${_i(t['a'])} wrong)', _i(t['w']), _i(t['a']), AppColors.signalAmber),
                  ]),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  Question tile — prompt, wrong-rate, tap to reveal answer
// ════════════════════════════════════════════════════════════════
class _QuestionTile extends StatefulWidget {
  final Map<String, dynamic> q;
  final int index;
  const _QuestionTile({required this.q, required this.index});

  @override
  State<_QuestionTile> createState() => _QuestionTileState();
}

class _QuestionTileState extends State<_QuestionTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final q = widget.q;
    final attempts = _i(q['a']);
    final wrongPct = attempts == 0 ? 0 : (_i(q['w']) / attempts * 100).round();
    final options = _maps(q['options']);
    final answerText = _s(q['answer']);
    final correct = [for (final o in options) if (o['c'] == true) _s(o['t'])];
    final explanation = _s(q['explanation']);
    final hasAnswer = correct.isNotEmpty || answerText.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface50,
        border: Border.all(color: AppColors.surface200),
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(8)),
                child: Text('${widget.index}',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(_s(q['prompt']),
                    maxLines: _open ? null : 3,
                    overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
                    style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
              ),
              Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.ink500),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              AppBadge('$wrongPct% wrong', tone: AppColors.signalRed),
              Text('${_i(q['w'])} of $attempts answers',
                  style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
              if (_s(q['type']).isNotEmpty)
                Text(_s(q['type']), style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
              if (q['marks'] != null)
                Text('${q['marks']} mark${q['marks'] == 1 ? '' : 's'}',
                    style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
            ]),
            if (_open) ...[
              const SizedBox(height: 10),
              if (options.isNotEmpty)
                for (final o in options)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: o['c'] == true ? AppColors.signalGreen.withOpacity(.12) : Colors.transparent,
                      border: Border.all(color: o['c'] == true ? AppColors.signalGreen : AppColors.surface200),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(o['c'] == true ? Icons.check_circle_rounded : Icons.circle_outlined,
                          size: 16, color: o['c'] == true ? AppColors.signalGreen : AppColors.ink400),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_s(o['t']), style: AppTheme.body(size: 12, color: AppColors.ink900))),
                    ]),
                  ),
              if (options.isEmpty && answerText.isNotEmpty)
                _answerBlock('Answer', answerText),
              if (options.isNotEmpty && answerText.isNotEmpty && correct.isEmpty)
                _answerBlock('Answer', answerText),
              if (!hasAnswer)
                Text('No answer recorded for this question.',
                    style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
              if (explanation.isNotEmpty) ...[
                const SizedBox(height: 4),
                _answerBlock('Explanation', explanation, tone: AppColors.gold600),
              ],
            ],
          ]),
        ),
      ),
    );
  }

  Widget _answerBlock(String title, String text, {Color tone = AppColors.signalGreen}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: tone.withOpacity(.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tone.withOpacity(.4)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.toUpperCase(),
              style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: tone).copyWith(letterSpacing: 1.2)),
          const SizedBox(height: 4),
          Text(text, style: AppTheme.body(size: 12, color: AppColors.ink900)),
        ]),
      );
}