import 'package:flutter/material.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// The cards the web teacher dashboard shows below the hero/KPIs, built from
/// the same `/api/teacher-dashboard/summary` payload:
///   classTeacher { isClassTeacher, classes[], leaves{pending[],pendingCount}, birthdays[] }
///   performance  { hasData, overall, subjects[], trend[], weakTopics[], atRisk[], pendingReview, malpractice }
///   assignments  { pending, overdue, approved, sentBack, awaitingStudents, reviewedThisWeek, items[] }
class TeacherDashboardSections extends StatefulWidget {
  final Map<String, dynamic> summary;
  final Future<void> Function() onChanged;
  const TeacherDashboardSections({super.key, required this.summary, required this.onChanged});

  @override
  State<TeacherDashboardSections> createState() => _TeacherDashboardSectionsState();
}

class _TeacherDashboardSectionsState extends State<TeacherDashboardSections> {
  String _perfSubject = 'all';

  static List<Map<String, dynamic>> _maps(dynamic v) =>
      (v as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  static Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static int _i(dynamic v) => v is num ? v.toInt() : 0;

  static Color _scoreColor(num? v) => v == null
      ? AppColors.ink400
      : v >= 85
          ? AppColors.signalGreen
          : v >= 70
              ? AppColors.gold600
              : v >= 55
                  ? AppColors.signalAmber
                  : AppColors.signalRed;

  static String _date(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    if (d == null) return '';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final l = d.toUtc();
    return '${l.day} ${m[l.month - 1]}';
  }

  Widget _section(String title, {String? subtitle, required Widget child, Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: AppTheme.display(size: 15, weight: FontWeight.w700)),
                if (subtitle != null) Text(subtitle, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
              ]),
            ),
            if (trailing != null) trailing,
          ]),
          const SizedBox(height: 10),
          child,
        ]),
      ),
    );
  }

  Widget _empty(String text) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(text, style: AppTheme.body(size: 12, color: AppColors.ink500)));

  // ------------------------------------------------------------ leaves
  // ------------------------------------------------------- class pulse
  Widget _classPulse(Map<String, dynamic> ct) {
    final classes = _maps(ct['classes']);
    if (classes.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final c in classes) _classCard(c),
    ]);
  }

  Widget _classCard(Map<String, dynamic> c) {
    final counts = _map(c['counts']);
    final rate = c['presentRate'] as num?;
    final absentees = _maps(c['absentees']);
    final late = _maps(c['late']);
    final watch = _maps(c['watchlist']);
    final trend = _maps(c['trend']);

    Widget pill(String label, int n, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: color.withOpacity(0.10), borderRadius: BorderRadius.circular(999)),
          child: Text('$label $n', style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: color)),
        );

    return _section(
      'Class today · ${c['shortLabel'] ?? c['label'] ?? ''}',
      subtitle: '${c['total'] ?? 0} students',
      trailing: Text(rate == null ? '-' : '$rate%',
          style: AppTheme.display(size: 22, weight: FontWeight.w700, color: _scoreColor(rate))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          pill('Present', _i(counts['present']), AppColors.signalGreen),
          pill('Late', _i(counts['late']), AppColors.signalAmber),
          pill('Half day', _i(counts['halfDay']), AppColors.signalAmber),
          pill('Absent', _i(counts['absent']), AppColors.signalRed),
          pill('On leave', _i(counts['onLeave']), AppColors.signalBlue),
          pill('Not marked', _i(counts['notMarked']), AppColors.ink500),
        ]),
        if (trend.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Last 7 days', style: AppTheme.body(size: 11, color: AppColors.ink500)),
          const SizedBox(height: 6),
          SizedBox(
            height: 64,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final t in trend)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Container(
                        height: ((t['pct'] as num?) ?? 0).clamp(0, 100) * 0.4 + 2,
                        decoration: BoxDecoration(
                          color: t['pct'] == null ? AppColors.ink400.withOpacity(0.4) : _scoreColor(t['pct'] as num?),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text('${t['label'] ?? ''}', style: AppTheme.body(size: 9, color: AppColors.ink400)),
                    ]),
                  ),
                ),
            ]),
          ),
        ],
        if (absentees.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Absent today', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.signalRed)),
          const SizedBox(height: 4),
          Text(absentees.map((a) => '${a['name']} (${a['roll'] ?? '-'})').join(', '), style: AppTheme.body(size: 12, color: AppColors.ink600)),
        ],
        if (late.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Late today', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.signalAmber)),
          const SizedBox(height: 4),
          Text(late.map((a) => '${a['name']} (${a['roll'] ?? '-'})').join(', '), style: AppTheme.body(size: 12, color: AppColors.ink600)),
        ],
        if (watch.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Attendance watch-list (this month)', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
          const SizedBox(height: 4),
          for (final w in watch)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(child: Text('${w['name']} · ${w['roll'] ?? '-'}', style: AppTheme.body(size: 12, color: AppColors.ink600))),
                Text('${w['pct']}%', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.signalRed)),
              ]),
            ),
        ],
      ]),
    );
  }

  // ------------------------------------------------------- performance
  Widget _focus(Map<String, dynamic> perf) {
    if (perf['hasData'] != true) return const SizedBox.shrink();
    final weak = _maps(perf['weakTopics']);
    final risk = _maps(perf['atRisk']);
    final pending = _i(perf['pendingReview']);
    final mal = _i(perf['malpractice']);
    return _section(
      'Needs your focus',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Topics students miss most', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
        const SizedBox(height: 4),
        if (weak.isEmpty)
          _empty('Not enough answers yet to rank topics.')
        else
          for (final t in weak)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text('${t['topic']}', style: AppTheme.body(size: 12.5, color: AppColors.ink600))),
                Text('${t['wrongRate']}% wrong', style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: AppColors.signalRed)),
              ]),
            ),
        const SizedBox(height: 12),
        Text('Students who are stuck', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
        const SizedBox(height: 4),
        if (risk.isEmpty)
          _empty('Nobody is stuck right now.')
        else
          for (final r in risk)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(
                  child: Text('${r['name']} · ${r['roll'] ?? '-'}\n${r['subject']} · ${r['attempts']} attempts',
                      style: AppTheme.body(size: 12, color: AppColors.ink600)),
                ),
                Text('best ${r['best']}%', style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: AppColors.signalAmber)),
              ]),
            ),
        if (pending > 0 || mal > 0) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (pending > 0) AppBadge('$pending attempts awaiting approval', tone: AppColors.signalAmber),
            if (mal > 0) AppBadge('$mal integrity exits (30d)', tone: AppColors.signalRed),
          ]),
        ],
      ]),
    );
  }

  // ------------------------------------------------------- assignments
  Widget _assignments(Map<String, dynamic> a) {
    final items = _maps(a['items']);
    final pending = _i(a['pending']);
    final overdue = _i(a['overdue']);
    Widget mini(String label, int v) => Expanded(
          child: Column(children: [
            Text('$v', style: AppTheme.display(size: 18, weight: FontWeight.w700)),
            Text(label, style: AppTheme.body(size: 10.5, color: AppColors.ink500), textAlign: TextAlign.center),
          ]),
        );
    return _section(
      'Assignment queue',
      subtitle: pending > 0 ? '$pending to review${overdue > 0 ? ' · $overdue waiting over 48h' : ''}' : 'Review queue is clear',
      child: Column(children: [
        Row(children: [
          mini('Pending', pending),
          mini('Approved', _i(a['approved'])),
          mini('Sent back', _i(a['sentBack'])),
          mini('Yet to submit', _i(a['awaitingStudents'])),
        ]),
        const SizedBox(height: 10),
        if (items.isEmpty)
          _empty('Nothing to review. Submitted written copies will land here.')
        else
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${it['studentName']} · ${it['roll'] ?? '-'}', style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
                    Text('${it['subject']} · ${it['pageCount']} pages', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                  ]),
                ),
                if (it['overdue'] == true) const AppBadge('Overdue', tone: AppColors.signalRed),
              ]),
            ),
      ]),
    );
  }

  // --------------------------------------------------------- birthdays
  Widget _birthdays(Map<String, dynamic> ct) {
    final list = _maps(ct['birthdays']);
    return _section(
      'Birthdays',
      subtitle: 'Next 30 days in your class',
      child: list.isEmpty
          ? _empty('No upcoming birthdays.')
          : Column(children: [
              for (final b in list)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    const Icon(Icons.cake_rounded, size: 18, color: AppColors.gold600),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('${b['name']} · ${b['className'] ?? ''}\nTurning ${b['turning']}',
                          style: AppTheme.body(size: 12.5, color: AppColors.ink900)),
                    ),
                    Text(_i(b['daysAway']) == 0 ? 'Today' : _i(b['daysAway']) == 1 ? 'Tomorrow' : 'in ${b['daysAway']} d',
                        style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: _i(b['daysAway']) == 0 ? AppColors.gold600 : AppColors.ink500)),
                  ]),
                ),
            ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    if (s.isEmpty) return const SizedBox.shrink();
    final ct = _map(s['classTeacher']);
    final perf = _map(s['performance']);
    final asg = _map(s['assignments']);
    final isClassTeacher = ct['isClassTeacher'] == true;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (isClassTeacher) _classPulse(ct),
      _assignments(asg),
      _focus(perf),
      if (isClassTeacher) _birthdays(ct),
    ]);
  }
}