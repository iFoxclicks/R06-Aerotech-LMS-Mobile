import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Student Performance — mirrors the web page, live data from
/// GET /api/teacher-dashboard/student-performance (no sample data: if no
/// assessment results exist yet, an empty state is shown).
class TeacherPerformanceScreen extends StatefulWidget {
  const TeacherPerformanceScreen({super.key});

  @override
  State<TeacherPerformanceScreen> createState() => _TeacherPerformanceScreenState();
}

class _TeacherPerformanceScreenState extends State<TeacherPerformanceScreen> {
  static const _statusOrder = ['Excelling', 'On Track', 'Needs Attention', 'At Risk'];
  static const _sorts = {
    'score-desc': 'Score: high to low',
    'score-asc': 'Score: low to high',
    'att-desc': 'Attendance: high to low',
    'att-asc': 'Attendance: low to high',
    'name': 'Name (A–Z)',
  };

  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};

  String _subject = 'all';
  String _klass = 'all';
  String _status = 'all';
  String _sort = 'score-desc';
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final d = await ApiService.getTeacherStudentPerformance();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  // ------------------------------------------------------------ helpers
  static List<Map<String, dynamic>> _maps(dynamic v) =>
      (v as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  static num? _n(dynamic v) => v is num ? v : null;

  static int? _avg(Iterable<num?> xs) {
    final v = xs.whereType<num>().toList();
    if (v.isEmpty) return null;
    return (v.reduce((a, b) => a + b) / v.length).round();
  }

  static Color _scoreColor(num? v) => v == null
      ? AppColors.ink400
      : v >= 85
          ? AppColors.signalGreen
          : v >= 70
              ? const Color(0xFF21B5B8)
              : v >= 55
                  ? AppColors.signalAmber
                  : AppColors.signalRed;

  static Color _statusColor(String s) => switch (s) {
        'Excelling' => AppColors.signalGreen,
        'On Track' => AppColors.signalBlue,
        'Needs Attention' => AppColors.signalAmber,
        'At Risk' => AppColors.signalRed,
        _ => AppColors.ink400,
      };

  static String _initials(String n) =>
      n.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0]).join().toUpperCase();

  num? _shown(Map<String, dynamic> s) {
    if (_subject == 'all') return _n(s['score']);
    for (final sub in _maps(s['subjects'])) {
      if ('${sub['id']}' == _subject) return _n(sub['score']);
    }
    return null;
  }

  /// Students after class/subject filters, each with `shown` score + `rankShown`.
  List<Map<String, dynamic>> _base() {
    final rows = <Map<String, dynamic>>[];
    for (final s in _maps(_data['students'])) {
      if (_klass != 'all' && '${s['className']}' != _klass) continue;
      if (_subject != 'all' && !_maps(s['subjects']).any((x) => '${x['id']}' == _subject)) continue;
      rows.add({...s, 'shown': _shown(s)});
    }
    final ranked = [...rows]..sort((a, b) => ((b['shown'] as num?) ?? -1).compareTo((a['shown'] as num?) ?? -1));
    final rank = <String, int?>{};
    for (var i = 0; i < ranked.length; i++) {
      rank['${ranked[i]['id']}'] = ranked[i]['shown'] == null ? null : i + 1;
    }
    return [for (final r in rows) {...r, 'rankShown': rank['${r['id']}']}];
  }

  // --------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.signalRed)),
          ),
          AppButton(label: 'Retry', small: true, onPressed: _load),
        ]),
      );
    }

    final allStudents = _maps(_data['students']);
    if (allStudents.isEmpty || _data['hasData'] != true) {
      return ListView(children: const [
        PageHeader(
          eyebrow: 'Students',
          title: 'Student Performance',
          description: 'Live progress, scores and weak topics for every student you teach.',
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: EmptyState(
            icon: Icons.leaderboard_outlined,
            title: 'No results yet',
            subtitle: 'Scores appear here as soon as your students attempt unit assessments.',
          ),
        ),
      ]);
    }

    final subjectOpts = _maps(_data['subjects']);
    final classOpts = <String>{for (final s in allStudents) '${s['className']}'}.toList();
    if (_subject != 'all' && !subjectOpts.any((s) => '${s['id']}' == _subject)) _subject = 'all';
    if (_klass != 'all' && !classOpts.contains(_klass)) _klass = 'all';

    final base = _base();
    final scored = base.where((s) => s['shown'] != null).toList();
    final totalAssess = base.fold<int>(0, (n, s) => n + ((s['assessments'] as num?)?.toInt() ?? 0));
    final passed = base.fold<int>(0, (n, s) => n + ((s['passed'] as num?)?.toInt() ?? 0));
    final classAvg = _avg(scored.map((s) => s['shown'] as num?));
    final attendance = _avg(base.map((s) => _n(s['attendance'])));
    final passRate = totalAssess > 0 ? (passed / totalAssess * 100).round() : null;
    final excelling = base.where((s) => s['status'] == 'Excelling').length;
    final atRisk = base.where((s) => s['status'] == 'At Risk').length;
    final inReview = base.fold<int>(0, (n, s) => n + ((s['inReview'] as num?)?.toInt() ?? 0));

    final statusCounts = {for (final k in _statusOrder) k: base.where((s) => s['status'] == k).length};

    final term = _q.trim().toLowerCase();
    final list = base.where((s) {
      if (_status != 'all' && s['status'] != _status) return false;
      if (term.isNotEmpty && !'${s['name']}'.toLowerCase().contains(term) && !'${s['roll']}'.toLowerCase().contains(term)) {
        return false;
      }
      return true;
    }).toList();
    int cmpNum(num? a, num? b, {required bool desc, required num nullVal}) {
      final x = a ?? nullVal, y = b ?? nullVal;
      return desc ? y.compareTo(x) : x.compareTo(y);
    }

    list.sort((a, b) => switch (_sort) {
          'score-asc' => cmpNum(a['shown'] as num?, b['shown'] as num?, desc: false, nullVal: 101),
          'att-desc' => cmpNum(_n(a['attendance']), _n(b['attendance']), desc: true, nullVal: -1),
          'att-asc' => cmpNum(_n(a['attendance']), _n(b['attendance']), desc: false, nullVal: 101),
          'name' => '${a['name']}'.compareTo('${b['name']}'),
          _ => cmpNum(a['shown'] as num?, b['shown'] as num?, desc: true, nullVal: -1),
        });

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // Hero
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [AppColors.navy900, AppColors.navy700], begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(kRadiusXl),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('STUDENTS', style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: AppColors.gold300)),
                    const SizedBox(height: 4),
                    Text('Student Performance', style: AppTheme.display(size: 20, weight: FontWeight.w700, color: Colors.white)),
                    const SizedBox(height: 6),
                    Text('${base.length} students · ${subjectOpts.length} subjects',
                        style: AppTheme.body(size: 12, color: Colors.white70)),
                  ]),
                ),
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: _scoreColor(classAvg), width: 6),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(classAvg == null ? '-' : '$classAvg%',
                        style: AppTheme.display(size: 22, weight: FontWeight.w700, color: Colors.white)),
                    Text('Class avg', style: AppTheme.body(size: 9.5, color: Colors.white60)),
                  ]),
                ),
              ]),
            ),
          ),

          // KPIs
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(children: [
              Expanded(child: StatTile(label: 'Pass rate', value: passRate == null ? '-' : '$passRate%', icon: Icons.check_circle_rounded, valueColor: AppColors.signalGreen, sub: 'assessments cleared')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Avg attendance', value: attendance == null ? '-' : '$attendance%', icon: Icons.event_available_rounded, valueColor: AppColors.signalBlue, sub: 'across the class')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(children: [
              Expanded(child: StatTile(label: 'Excelling', value: '$excelling', icon: Icons.emoji_events_rounded, valueColor: AppColors.gold600, sub: 'scoring 85%+')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Need support', value: '$atRisk', icon: Icons.warning_amber_rounded, valueColor: AppColors.signalRed, sub: inReview > 0 ? '$inReview in review' : 'flagged at risk')),
            ]),
          ),

          // Filters
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                hintText: 'Search by name or roll…',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(children: [
              if (subjectOpts.isNotEmpty)
                Expanded(
                  child: _dropdown<String>(
                    value: _subject,
                    items: {'all': 'All subjects', for (final s in subjectOpts) '${s['id']}': '${s['name']}'},
                    onChanged: (v) => setState(() => _subject = v),
                  ),
                ),
              if (subjectOpts.isNotEmpty && classOpts.length > 1) const SizedBox(width: 10),
              if (classOpts.length > 1)
                Expanded(
                  child: _dropdown<String>(
                    value: _klass,
                    items: {'all': 'All classes', for (final c in classOpts) c: c},
                    onChanged: (v) => setState(() => _klass = v),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: _dropdown<String>(
              value: _sort,
              items: _sorts,
              onChanged: (v) => setState(() => _sort = v),
            ),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _chip('All ${base.length}', _status == 'all', AppColors.navy900, () => setState(() => _status = 'all')),
                for (final k in _statusOrder)
                  _chip('$k ${statusCounts[k]}', _status == k, _statusColor(k), () => setState(() => _status = k)),
              ],
            ),
          ),
          const SizedBox(height: 10),

          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'No students match',
                subtitle: 'Try a different search or clear the filters.',
              ),
            )
          else
            for (final s in list)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _studentCard(s, classAvg),
              ),
        ],
      ),
    );
  }

  Widget _dropdown<T>({required T value, required Map<T, String> items, required ValueChanged<T> onChanged}) {
    return DropdownButtonFormField<T>(
      value: value,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
      ),
      items: [for (final e in items.entries) DropdownMenuItem<T>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _chip(String label, bool active, Color tone, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: active ? tone : AppTheme.adapt(AppColors.surface0),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? tone : AppTheme.adapt(AppColors.surface300)),
          ),
          child: Text(label,
              style: AppTheme.body(size: 12, weight: FontWeight.w600, color: active ? Colors.white : AppColors.ink600)),
        ),
      ),
    );
  }

  Widget _studentCard(Map<String, dynamic> s, int? classAvg) {
    final shown = s['shown'] as num?;
    final att = _n(s['attendance']);
    final status = '${s['status'] ?? 'No data'}';
    final rank = s['rankShown'];
    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _openStudent(s, classAvg),
      child: Row(children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: _scoreColor(shown).withOpacity(0.14),
          child: Text(_initials('${s['name']}'), style: AppTheme.body(size: 13, weight: FontWeight.w700, color: _scoreColor(shown))),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: Text('${s['name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
              ),
              if (rank != null) ...[
                const SizedBox(width: 6),
                Text('#$rank', style: AppTheme.mono(size: 11, color: AppColors.gold600)),
              ],
            ]),
            const SizedBox(height: 2),
            Text('Roll ${s['roll'] ?? '-'} · ${s['className'] ?? ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            const SizedBox(height: 6),
            Row(children: [
              AppBadge(status, tone: _statusColor(status)),
              const SizedBox(width: 8),
              Text(att == null ? 'Att -' : 'Att $att%',
                  style: AppTheme.body(size: 11, color: att != null && att < 75 ? AppColors.signalRed : AppColors.ink500)),
            ]),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(shown == null ? '-' : '$shown%',
              style: AppTheme.display(size: 18, weight: FontWeight.w700, color: _scoreColor(shown))),
          Text('score', style: AppTheme.body(size: 10, color: AppColors.ink400)),
        ]),
      ]),
    );
  }

  // ------------------------------------------------------ student detail
  void _openStudent(Map<String, dynamic> s, int? classAvg) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.97,
        builder: (_, scroll) => _StudentSheet(student: s, classAvg: classAvg, controller: scroll),
      ),
    );
  }
}

class _StudentSheet extends StatelessWidget {
  final Map<String, dynamic> student;
  final int? classAvg;
  final ScrollController controller;
  const _StudentSheet({required this.student, required this.classAvg, required this.controller});

  static List<Map<String, dynamic>> _maps(dynamic v) =>
      (v as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  List<(Color, IconData, String)> _insights() {
    final s = student;
    final out = <(Color, IconData, String)>[];
    final score = s['shown'] as num? ?? s['score'] as num?;
    final att = s['attendance'] as num?;
    final trend = _maps(s['trend']).map((t) => t['score']).whereType<num>().toList();
    if (trend.length >= 2) {
      final d = trend.last - trend[trend.length - 2];
      if (d >= 5) out.add((AppColors.signalGreen, Icons.trending_up_rounded, 'Score is up $d points over the last month.'));
      if (d <= -5) out.add((AppColors.signalRed, Icons.trending_down_rounded, 'Score is down ${-d} points over the last month.'));
    }
    if (att != null && att < 75) {
      out.add((AppColors.signalRed, Icons.event_busy_rounded,
          'Attendance is $att%, below the 75% threshold.${score != null && score < 70 ? ' Low attendance is likely dragging scores down.' : ''}'));
    }
    final scored = _maps(s['subjects']).where((x) => x['score'] != null).toList()
      ..sort((a, b) => (b['score'] as num).compareTo(a['score'] as num));
    if (scored.length >= 2) {
      final hi = scored.first, lo = scored.last;
      if ((hi['score'] as num) - (lo['score'] as num) >= 12) {
        out.add((AppColors.signalAmber, Icons.track_changes_rounded,
            'Strongest in ${hi['name']} (${hi['score']}%), weakest in ${lo['name']} (${lo['score']}%).'));
      }
    }
    final weak = _maps(s['weakTopics']);
    if (weak.isNotEmpty) {
      out.add((AppColors.signalAmber, Icons.lightbulb_outline_rounded,
          'Revise ${weak.take(2).map((t) => t['topic']).join(' and ')}: most missed questions.'));
    }
    final fa = s['firstAttemptRate'] as num?;
    if (fa != null && fa >= 80) {
      out.add((AppColors.signalGreen, Icons.check_circle_outline_rounded, 'Clears $fa% of assessments on the first attempt.'));
    }
    final rev = (s['inReview'] as num?)?.toInt() ?? 0;
    if (rev > 0) {
      out.add((AppColors.signalBlue, Icons.schedule_rounded, '$rev attempt${rev > 1 ? 's are' : ' is'} waiting for your review.'));
    }
    if (score != null && classAvg != null) {
      if (score >= classAvg! + 10) out.add((AppColors.signalGreen, Icons.military_tech_rounded, '${(score - classAvg!).round()} points above the class average.'));
      if (score <= classAvg! - 10) out.add((AppColors.signalRed, Icons.shield_outlined, '${(classAvg! - score).round()} points below the class average.'));
    }
    return out;
  }

  Widget _bars(List<Map<String, dynamic>> pts, String valueKey, {Color Function(num?)? colorOf}) {
    if (pts.isEmpty) return Text('No data yet.', style: AppTheme.body(size: 12, color: AppColors.ink500));
    return SizedBox(
      height: 96,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final p in pts)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text(p[valueKey] == null ? '-' : '${p[valueKey]}', style: AppTheme.body(size: 9.5, color: AppColors.ink500)),
                  const SizedBox(height: 2),
                  Container(
                    height: ((p[valueKey] as num?) ?? 0).clamp(0, 100) * 0.55 + 2,
                    decoration: BoxDecoration(
                      color: (colorOf ?? (_) => AppColors.navy900)(p[valueKey] as num?),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text('${p['month'] ?? p['label'] ?? ''}', style: AppTheme.body(size: 9.5, color: AppColors.ink400)),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _block(String title, Widget child) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: AppTheme.display(size: 14, weight: FontWeight.w700)),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = student;
    final score = s['shown'] as num? ?? s['score'] as num?;
    final status = '${s['status'] ?? 'No data'}';
    final insights = _insights();
    final subjects = _maps(s['subjects']);
    final weak = _maps(s['weakTopics']);
    final strong = _maps(s['strongTopics']);
    final attTrend = _maps(s['attTrend']);
    final trend = _maps(s['trend']);
    Widget metric(String label, String v) => Expanded(
          child: Column(children: [
            Text(v, style: AppTheme.display(size: 16, weight: FontWeight.w700, color: Colors.white)),
            Text(label, style: AppTheme.body(size: 10, color: Colors.white60)),
          ]),
        );

    return ListView(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [AppColors.navy900, AppColors.navy700]),
            borderRadius: BorderRadius.circular(kRadiusLg),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ROLL ${s['roll'] ?? '-'}', style: AppTheme.mono(size: 10.5, color: AppColors.gold300)),
            const SizedBox(height: 2),
            Text('${s['name']}', style: AppTheme.display(size: 20, weight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 2),
            Text('${s['className'] ?? ''}${s['rankShown'] != null ? ' · Rank #${s['rankShown']}' : ''}',
                style: AppTheme.body(size: 12, color: Colors.white70)),
            const SizedBox(height: 14),
            Row(children: [
              metric('Score', score == null ? '-' : '$score%'),
              metric('Attendance', s['attendance'] == null ? '-' : '${s['attendance']}%'),
              metric('First-try', s['firstAttemptRate'] == null ? '-' : '${s['firstAttemptRate']}%'),
              metric('Attempts', '${s['attempts'] ?? 0}'),
            ]),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerLeft, child: AppBadge(status, tone: _TeacherPerformanceScreenState._statusColor(status))),
          ]),
        ),
        if (insights.isNotEmpty)
          _block(
            'Insights',
            Column(children: [
              for (final i in insights)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(i.$2, size: 17, color: i.$1),
                    const SizedBox(width: 8),
                    Expanded(child: Text(i.$3, style: AppTheme.body(size: 12.5, color: AppColors.ink900))),
                  ]),
                ),
            ]),
          ),
        _block('Score trend (6 months)', _bars(trend.map((t) => {'month': t['month'], 'v': t['score']}).toList(), 'v',
            colorOf: (v) => _TeacherPerformanceScreenState._scoreColor(v))),
        _block('Attendance trend', _bars(attTrend.map((t) => {'month': t['month'] ?? t['label'], 'v': t['pct']}).toList(), 'v',
            colorOf: (v) => v != null && v < 75 ? AppColors.signalRed : AppColors.navy900)),
        _block(
          'Subjects & units',
          subjects.isEmpty
              ? Text('No subject progress recorded yet.', style: AppTheme.body(size: 12, color: AppColors.ink500))
              : Column(children: [
                  for (final sub in subjects)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text('${sub['name']}', style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900))),
                          Text(sub['score'] == null ? '-' : '${sub['score']}%',
                              style: AppTheme.body(size: 13, weight: FontWeight.w700, color: _TeacherPerformanceScreenState._scoreColor(sub['score'] as num?))),
                        ]),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final u in _maps(sub['units']))
                            _cell('U${u['order']}', u['best'] as num?, locked: u['unlocked'] == false),
                          _cell('Final', (sub['final'] as Map?)?['best'] as num?, locked: sub['final'] == null),
                        ]),
                      ]),
                    ),
                ]),
        ),
        _block(
          'Weak topics',
          weak.isEmpty
              ? Text('Not enough answered questions to detect weak topics.', style: AppTheme.body(size: 12, color: AppColors.ink500))
              : Column(children: [
                  for (final t in weak)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(child: Text('${t['topic']}', style: AppTheme.body(size: 12.5, color: AppColors.ink900))),
                        Text('${t['wrongRate'] ?? ''}% missed', style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: AppColors.signalRed)),
                      ]),
                    ),
                ]),
        ),
        if (strong.isNotEmpty)
          _block(
            'Strong topics',
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in strong) AppBadge('${t['topic']}', tone: AppColors.signalGreen),
            ]),
          ),
      ],
    );
  }

  Widget _cell(String label, num? v, {bool locked = false}) {
    final c = locked ? AppColors.ink400 : _TeacherPerformanceScreenState._scoreColor(v);
    return Container(
      width: 52,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: c.withOpacity(0.10),
        borderRadius: BorderRadius.circular(kRadiusSm),
        border: Border.all(color: c.withOpacity(0.35)),
      ),
      child: Column(children: [
        Text(label, style: AppTheme.body(size: 10, color: AppColors.ink500)),
        Text(locked ? '🔒' : (v == null ? '-' : '$v'), style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: c)),
      ]),
    );
  }
}
