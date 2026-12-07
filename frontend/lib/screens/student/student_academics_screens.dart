// lib/screens/student/student_academics_screens.dart
//
// Mobile equivalents of the web student pages:
//   • StudentAssessmentsScreen  – per-unit score trend, attempts, areas to improve
//   • StudentProgress           – Marks & Progress with per-unit breakdown
//   • StudentInternships        – real add / edit / delete (was hard-coded dummy data)
//
// Drop-in: delete the three old classes from student_pages.dart and add
//   export 'student_academics_screens.dart';
// (same pattern student_pages.dart already uses for student_resume_screen.dart).

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/student/flutter__async_screen.dart';

// ───────────────────────── helpers ─────────────────────────

Map<String, dynamic> _m(dynamic v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> _ml(dynamic v) =>
    v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : <Map<String, dynamic>>[];
int? _i(dynamic v) => v is num ? v.round() : null;

Color _scoreTone(int pct) =>
    pct >= 80 ? AppColors.signalGreen : (pct >= 50 ? AppColors.signalAmber : AppColors.signalRed);

Color _outcomeTone(String? o) => o == 'passed'
    ? AppColors.signalGreen
    : (o == 'pending' ? AppColors.signalAmber : AppColors.signalRed);

String _fmtDateTime(dynamic d) {
  final dt = DateTime.tryParse('${d ?? ''}')?.toLocal();
  return dt == null ? '—' : DateFormat('d MMM, hh:mm a').format(dt);
}

String _fmtDate(dynamic d) {
  final dt = DateTime.tryParse('${d ?? ''}')?.toLocal();
  return dt == null ? '' : DateFormat('dd MMM yyyy').format(dt);
}

// ═════════════════════════════════════════════════════════════
// 1. ASSESSMENTS
// ═════════════════════════════════════════════════════════════

class StudentAssessmentsScreen extends StatelessWidget {
  const StudentAssessmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentAssessmentOverview(studentId),
      builder: (ctx, data, reload) {
        final subjects = _ml(data['subjects']);
        final units = subjects.expand((s) => _ml(s['units'])).toList();
        final attempted = units.where((u) => (_i(u['attemptCount']) ?? 0) > 0).length;
        final passed = units.where((u) => u['completed'] == true || _m(u['lastAttempt'])['passed'] == true).length;

        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageHeader(
                eyebrow: 'Learning',
                title: 'Assessments',
                description: 'Every unit assessment you can attempt, and how you did.',
              ),
              if (subjects.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('No unlocked units yet — assessments appear here once a unit is unlocked.',
                      style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(children: [
                    _SummaryTile('Unlocked', '${units.length}'),
                    const SizedBox(width: 8),
                    _SummaryTile('Attempted', '$attempted'),
                    const SizedBox(width: 8),
                    _SummaryTile('Passed', '$passed'),
                  ]),
                ),
                for (final s in subjects) _SubjectGroup(subject: s),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final String label, value;
  const _SummaryTile(this.label, this.value);
  @override
  Widget build(BuildContext context) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(children: [
            Text(value, style: AppTheme.display(size: 20)),
            const SizedBox(height: 2),
            Text(label, style: AppTheme.body(size: 11, color: AppColors.ink500)),
          ]),
        ),
      );
}

class _SubjectGroup extends StatelessWidget {
  final Map<String, dynamic> subject;
  const _SubjectGroup({required this.subject});
  @override
  Widget build(BuildContext context) {
    final units = _ml(subject['units']);
    final passed = units.where((u) => u['completed'] == true || _m(u['lastAttempt'])['passed'] == true).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${subject['name'] ?? 'Subject'}', style: AppTheme.display(size: 14)),
        const SizedBox(height: 2),
        Text('$passed of ${units.length} unit${units.length == 1 ? '' : 's'} passed',
            style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
        const SizedBox(height: 8),
        for (final u in units) _UnitCard(unit: u),
      ]),
    );
  }
}

class _UnitCard extends StatefulWidget {
  final Map<String, dynamic> unit;
  const _UnitCard({required this.unit});
  @override
  State<_UnitCard> createState() => _UnitCardState();
}

class _UnitCardState extends State<_UnitCard> {
  bool _open = false;
  bool _showAll = false;

  ({String label, Color tone}) _status(Map<String, dynamic> u) {
    final last = _m(u['lastAttempt']);
    if ((_i(u['attemptCount']) ?? 0) == 0) return (label: 'Not attempted', tone: AppColors.ink400);
    if (u['completed'] == true || last['passed'] == true) return (label: 'Passed', tone: AppColors.signalGreen);
    if (last['status'] == 'PendingApproval') return (label: 'Awaiting review', tone: AppColors.gold600);
    return (label: 'Not passed', tone: AppColors.signalRed);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final attempts = _ml(u['attempts']); // newest first
    final scored = attempts.where((a) => a['scorePercentage'] != null).toList();
    final hasAttempt = (_i(u['attemptCount']) ?? 0) > 0;
    final st = _status(u);
    final best = scored.isEmpty ? 0 : scored.map((a) => _i(a['scorePercentage']) ?? 0).reduce((a, b) => a > b ? a : b);
    final bestId = scored.isEmpty
        ? null
        : scored.firstWhere((a) => (_i(a['scorePercentage']) ?? 0) == best)['attemptId'];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          InkWell(
            borderRadius: BorderRadius.circular(kRadiusLg),
            onTap: hasAttempt ? () => setState(() => _open = !_open) : null,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                _ScoreRing(pct: scored.isEmpty ? null : _i(scored.first['scorePercentage'])),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${u['name'] ?? 'Unit'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      AppBadge(st.label, tone: st.tone),
                      if (hasAttempt)
                        Text(
                          '${u['attemptCount']} attempt${(_i(u['attemptCount']) ?? 0) == 1 ? '' : 's'}'
                          '${scored.isNotEmpty ? ' · best $best%' : ''}',
                          style: AppTheme.body(size: 11, color: AppColors.ink500),
                        ),
                    ]),
                  ]),
                ),
                if (hasAttempt) Icon(_open ? Icons.expand_less : Icons.expand_more, color: AppColors.ink400),
              ]),
            ),
          ),
          if (_open && hasAttempt)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Divider(height: 1),
                const SizedBox(height: 12),
                _TrendStrip(attempts: scored),
                _ImprovementPanel(areas: _ml(u['improvementAreas'])),
                const SizedBox(height: 14),
                Text('Attempts (${attempts.length})',
                    style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink900)),
                const SizedBox(height: 8),
                for (final a in (_showAll ? attempts : attempts.take(4)))
                  _AttemptTile(attempt: a, isBest: attempts.length > 1 && a['attemptId'] == bestId),
                if (attempts.length > 4)
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() => _showAll = !_showAll),
                      child: Text(_showAll ? 'Show fewer' : 'Show ${attempts.length - 4} older'),
                    ),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _ScoreRing extends StatelessWidget {
  final int? pct; // null = awaiting review
  const _ScoreRing({required this.pct});
  @override
  Widget build(BuildContext context) {
    if (pct == null) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: AppColors.signalAmber.withOpacity(0.12), shape: BoxShape.circle),
        child: const Icon(Icons.hourglass_bottom_rounded, size: 18, color: AppColors.signalAmber),
      );
    }
    final v = pct!.clamp(0, 100);
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(alignment: Alignment.center, children: [
        CircularProgressIndicator(
          value: v / 100,
          strokeWidth: 4,
          backgroundColor: AppTheme.adapt(AppColors.surface200),
          valueColor: AlwaysStoppedAnimation(_scoreTone(v)),
        ),
        Text('$v%', style: AppTheme.body(size: 10, weight: FontWeight.w700, color: AppColors.ink900)),
      ]),
    );
  }
}

class _TrendStrip extends StatelessWidget {
  final List<Map<String, dynamic>> attempts; // newest first, scored only
  const _TrendStrip({required this.attempts});
  @override
  Widget build(BuildContext context) {
    if (attempts.length < 2) return const SizedBox.shrink();
    final ordered = attempts.reversed.toList();
    final first = _i(ordered.first['scorePercentage']) ?? 0;
    final last = _i(ordered.last['scorePercentage']) ?? 0;
    final diff = last - first;
    final pass = (_i(ordered.last['passPercentage']) ?? 80).clamp(0, 100);
    const h = 64.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface200).withOpacity(0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Score trend', style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink900)),
          Text('${diff >= 0 ? '+' : ''}$diff pts since attempt #${ordered.first['attemptNumber']}',
              style: AppTheme.body(
                  size: 11,
                  weight: FontWeight.w600,
                  color: diff >= 0 ? AppColors.signalGreen : AppColors.signalRed)),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: h,
          child: Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: h * pass / 100,
              child: Container(height: 1, color: AppColors.ink400.withOpacity(0.6)),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final a in ordered)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FractionallySizedBox(
                      heightFactor: ((_i(a['scorePercentage']) ?? 0).clamp(4, 100)) / 100,
                      child: Container(
                        decoration: BoxDecoration(
                          color: _outcomeTone(a['outcome'] as String?),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: 6),
        Text('Line = pass mark ($pass%)', style: AppTheme.body(size: 10, color: AppColors.ink500)),
      ]),
    );
  }
}

class _ImprovementPanel extends StatelessWidget {
  final List<Map<String, dynamic>> areas;
  const _ImprovementPanel({required this.areas});
  @override
  Widget build(BuildContext context) {
    if (areas.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.signalAmber.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.signalAmber.withOpacity(0.3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.lightbulb_outline_rounded, size: 16, color: AppColors.signalAmber),
          const SizedBox(width: 6),
          Text('Areas to improve',
              style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink900)),
        ]),
        const SizedBox(height: 10),
        for (final a in areas) ...[
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Expanded(
                child: Text('${a['topic']}',
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 11.5, weight: FontWeight.w500, color: AppColors.ink900))),
            Text('${a['errorRate']}% missed', style: AppTheme.body(size: 11, color: AppColors.ink500)),
          ]),
          const SizedBox(height: 4),
          AppProgressBar(value: ((a['errorRate'] as num?) ?? 0).toDouble(), tone: AppColors.signalRed),
          const SizedBox(height: 8),
        ],
      ]),
    );
  }
}

class _AttemptTile extends StatefulWidget {
  final Map<String, dynamic> attempt;
  final bool isBest;
  const _AttemptTile({required this.attempt, required this.isBest});
  @override
  State<_AttemptTile> createState() => _AttemptTileState();
}

class _AttemptTileState extends State<_AttemptTile> {
  bool _open = false;

  String _why(Map<String, dynamic> a) {
    final outcome = a['outcome'];
    if (outcome == 'passed') return 'You scored ${a['scorePercentage']}% — above the ${a['passPercentage']}% pass mark.';
    if (outcome == 'pending') {
      return 'Your written answers are being verified by your teacher. Your score will appear here once the review is complete.';
    }
    final short = _i(a['shortByMarks']) ?? 0;
    return 'You scored ${a['scorePercentage']}% — $short mark${short == 1 ? '' : 's'} short of the ${a['passPercentage']}% pass mark.';
  }

  String _end(String? r) => r == 'auto_submitted'
      ? 'Auto-submitted (time up / integrity limit)'
      : (r == 'abandoned' ? 'Left without submitting' : 'Submitted by you');

  @override
  Widget build(BuildContext context) {
    final a = widget.attempt;
    final pending = a['outcome'] == 'pending';
    final pct = pending ? 0 : (_i(a['scorePercentage']) ?? 0);
    final tone = _outcomeTone(a['outcome'] as String?);
    final pass = (_i(a['passPercentage']) ?? 80).clamp(0, 100);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border.all(color: AppTheme.adapt(AppColors.surface200)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Container(width: 4, height: 34, decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(4))),
              const SizedBox(width: 10),
              Text('#${a['attemptNumber']}', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  LayoutBuilder(builder: (_, c) {
                    return SizedBox(
                      height: 8,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Container(decoration: BoxDecoration(color: AppTheme.adapt(AppColors.surface200), borderRadius: BorderRadius.circular(8))),
                        Container(
                          width: c.maxWidth * pct / 100,
                          decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(8)),
                        ),
                        if (!pending)
                          Positioned(left: c.maxWidth * pass / 100, top: -2, bottom: -2, child: Container(width: 2, color: AppColors.ink600)),
                      ]),
                    );
                  }),
                  const SizedBox(height: 4),
                  Text(
                    '${_fmtDateTime(a['submittedAt'])}${pending ? '' : ' · ${a['earnedMarks']}/${a['totalMarks']} marks'}',
                    style: AppTheme.body(size: 10, color: AppColors.ink500),
                  ),
                ]),
              ),
              const SizedBox(width: 8),
              pending
                  ? Text('In review', style: AppTheme.body(size: 11, weight: FontWeight.w600, color: AppColors.signalAmber))
                  : Text('$pct%', style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
              if (widget.isBest) ...[
                const SizedBox(width: 6),
                const Icon(Icons.emoji_events_rounded, size: 15, color: AppColors.gold600),
              ],
              Icon(_open ? Icons.expand_less : Icons.expand_more, size: 18, color: AppColors.ink400),
            ]),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_why(a), style: AppTheme.body(size: 12, color: AppColors.ink600)),
                const SizedBox(height: 6),
                Text(_end(a['endReason'] as String?), style: AppTheme.body(size: 11, color: AppColors.ink500)),
                if (a['outcome'] != 'passed')
                  for (final t in _ml(a['weakTopics']))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('• ${t['topic']} · ${t['wrong']}/${t['total']} missed',
                          style: AppTheme.body(size: 11, color: AppColors.signalRed)),
                    ),
              ]),
            ),
          ),
      ]),
    );
  }
}

// ═════════════════════════════════════════════════════════════
// 2. MARKS & PROGRESS
// ═════════════════════════════════════════════════════════════

class StudentProgress extends StatelessWidget {
  const StudentProgress({super.key});

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentMarksProgress(studentId),
      builder: (ctx, data, reload) {
        final subjects = _ml(data['subjects']);
        final unlocked = subjects.where((s) => s['locked'] != true).toList();
        final withScores = unlocked.where((s) => s['avgScore'] != null).toList();
        final overall = withScores.isEmpty
            ? null
            : (withScores.map((s) => (_i(s['avgScore']) ?? 0)).reduce((a, b) => a + b) / withScores.length).round();

        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              PageHeader(
                eyebrow: 'Progress',
                title: 'Marks & Progress',
                description: '${data['semesterLabel'] ?? 'This semester'} — subject-wise scores, based on units unlocked so far.',
              ),
              if (overall != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: AppCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('OVERALL AVERAGE', style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
                          const SizedBox(height: 4),
                          Text('$overall%', style: AppTheme.display(size: 28)),
                          const SizedBox(height: 2),
                          Text('Across ${withScores.length} subject${withScores.length == 1 ? '' : 's'} with scores',
                              style: AppTheme.body(size: 11, color: AppColors.ink500)),
                        ]),
                      ),
                      _ScoreRing(pct: overall),
                    ]),
                  ),
                ),
              if (subjects.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('No subjects found for your current semester.',
                      style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                ),
              for (final s in subjects) _ProgressSubjectCard(subject: s),
            ],
          ),
        );
      },
    );
  }
}

class _ProgressSubjectCard extends StatelessWidget {
  final Map<String, dynamic> subject;
  const _ProgressSubjectCard({required this.subject});
  @override
  Widget build(BuildContext context) {
    final s = subject;
    final locked = s['locked'] == true;
    final avg = _i(s['avgScore']);
    final units = _ml(s['units']); // present once backend marks-progress patch is applied
    final attempted = _i(s['attemptedUnitsCount']);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Opacity(
        opacity: locked ? 0.7 : 1,
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${s['code'] ?? ''}', style: AppTheme.body(size: 11, color: AppColors.gold600)),
                  const SizedBox(height: 2),
                  Text('${s['name'] ?? 'Subject'}',
                      style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900)),
                ]),
              ),
              locked
                  ? const AppBadge('Locked', tone: AppColors.ink400)
                  : AppBadge(avg != null ? '$avg% avg' : 'No scores yet', tone: AppColors.gold600),
            ]),
            const SizedBox(height: 10),
            if (locked)
              Text('Not started by your instructor yet.', style: AppTheme.body(size: 11.5, color: AppColors.ink400))
            else ...[
              AppProgressBar(value: (avg ?? 0).toDouble()),
              const SizedBox(height: 6),
              Text(
                attempted != null
                    ? '$attempted of ${s['unlockedUnitsCount']} unlocked units attempted · ${s['totalUnits']} total'
                    : 'Based on ${s['unlockedUnitsCount']} of ${s['totalUnits']} units unlocked',
                style: AppTheme.body(size: 11, color: AppColors.ink500),
              ),
              if (units.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Divider(height: 1),
                for (final u in units)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${u['name'] ?? 'Unit ${u['unitOrder']}'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(size: 12, color: AppColors.ink900)),
                          const SizedBox(height: 4),
                          AppProgressBar(value: ((u['bestScorePercentage'] as num?) ?? 0).toDouble()),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 78,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text((_i(u['attemptCount']) ?? 0) == 0 ? '—' : '${_i(u['bestScorePercentage']) ?? 0}%',
                              style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppColors.ink900)),
                          Text(
                            u['completed'] == true
                                ? 'Passed'
                                : ((_i(u['attemptCount']) ?? 0) == 0 ? 'Not attempted' : '${u['attemptCount']} attempt(s)'),
                            style: AppTheme.body(
                                size: 10,
                                color: u['completed'] == true ? AppColors.signalGreen : AppColors.ink500),
                          ),
                        ]),
                      ),
                    ]),
                  ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════
// 3. INTERNSHIPS (real data; add / edit / delete)
// ═════════════════════════════════════════════════════════════

const _internStatuses = ['Ongoing', 'Completed', 'Upcoming'];

Color _internTone(String? s) =>
    s == 'Completed' ? AppColors.signalGreen : (s == 'Upcoming' ? AppColors.gold600 : AppColors.signalAmber);

class StudentInternships extends StatelessWidget {
  const StudentInternships({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final studentId = auth.studentId;
    if (studentId == null) return UnlinkedAccountNotice();
    final userId = '${auth.user?['id'] ?? ''}';

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentRaw(studentId),
      builder: (ctx, student, reload) {
        final items = _ml(student['internships'])
          ..sort((a, b) => (_i(b['semesterNumber']) ?? 0).compareTo(_i(a['semesterNumber']) ?? 0));
        final yr = _i(student['currentYearNumber']);
        // currentSemesterNumber is 1 or 2 *within* the year -> absolute semester.
        // Keep in sync with maxInternshipSemester() on the backend.
        final maxSem = ((yr ?? 1) - 1) * 2 + (_i(student['currentSemesterNumber']) ?? 1);

        Future<void> openForm([Map<String, dynamic>? existing]) async {
          final saved = await showModalBottomSheet<bool>(
            context: ctx,
            isScrollControlled: true,
            useSafeArea: true,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
            builder: (_) => _InternshipSheet(
              studentId: studentId,
              userId: userId,
              maxSemester: maxSem,
              existing: existing,
            ),
          );
          if (saved == true) reload();
        }

        Future<void> remove(Map<String, dynamic> it) async {
          final ok = await showDialog<bool>(
            context: ctx,
            builder: (d) => AlertDialog(
              title: const Text('Delete internship?'),
              content: Text('${it['companyName']} (Semester ${it['semesterNumber']}) will be removed.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
              ],
            ),
          );
          if (ok != true) return;
          try {
            await ApiService.deleteStudentInternship(studentId, '${it['_id']}', userId);
            if (ctx.mounted) toast(ctx, 'Internship removed');
            reload();
          } catch (e) {
            if (ctx.mounted) toast(ctx, 'Could not delete internship', success: false);
          }
        }

        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageHeader(
                eyebrow: 'Career',
                title: 'Internships',
                description: 'Add your internships semester-wise. Your class teacher and admin are notified.',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: AppButton(label: 'Add internship', icon: Icons.add_rounded, fullWidth: true, onPressed: () => openForm()),
              ),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('No internships added yet.', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                ),
              for (final it in items) _InternshipCard(item: it, onEdit: () => openForm(it), onDelete: () => remove(it)),
            ],
          ),
        );
      },
    );
  }
}

class _InternshipCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onEdit, onDelete;
  const _InternshipCard({required this.item, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final status = '${item['status'] ?? 'Ongoing'}';
    final start = _fmtDate(item['startDate']);
    final end = _fmtDate(item['endDate']);
    final dates = (start.isEmpty && end.isEmpty) ? 'Dates not added' : '${start.isEmpty ? '—' : start} – ${end.isEmpty ? 'Present' : end}';
    final cert = _m(item['certificate']);
    final certUrl = '${cert['fileUrl'] ?? ''}';
    final stipend = '${item['stipend'] ?? ''}'.trim();
    final stipendTxt = RegExp(r'^\d+(\.\d+)?$').hasMatch(stipend)
        ? '₹${NumberFormat.decimalPattern('en_IN').format(num.parse(stipend))}/mo'
        : stipend;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${item['companyName'] ?? ''}',
                    style: AppTheme.body(size: 14, weight: FontWeight.w600, color: AppColors.ink900)),
                const SizedBox(height: 2),
                Text('${item['role'] ?? ''}', style: AppTheme.body(size: 12.5, color: AppColors.ink600)),
              ]),
            ),
            PopupMenuButton<String>(
              onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            AppBadge(status, tone: _internTone(status)),
            AppBadge('Semester ${item['semesterNumber']}', tone: AppColors.ink500),
          ]),
          const SizedBox(height: 8),
          Text(dates, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
          if (stipendTxt.isNotEmpty)
            Text('Stipend: $stipendTxt', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
          if ('${item['description'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${item['description']}', style: AppTheme.body(size: 12.5, color: AppColors.ink600)),
          ],
          if (certUrl.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () => launchUrl(Uri.parse(ApiService.uploadUrl(certUrl)), mode: LaunchMode.externalApplication),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.attach_file_rounded, size: 15, color: AppColors.gold600),
                const SizedBox(width: 4),
                Flexible(
                  child: Text('${cert['fileName'] ?? 'Internship certificate'}',
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 12, weight: FontWeight.w500, color: AppColors.gold600)),
                ),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

class _InternshipSheet extends StatefulWidget {
  final String studentId, userId;
  final int maxSemester;
  final Map<String, dynamic>? existing;
  const _InternshipSheet({required this.studentId, required this.userId, required this.maxSemester, this.existing});
  @override
  State<_InternshipSheet> createState() => _InternshipSheetState();
}

class _InternshipSheetState extends State<_InternshipSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _company, _role, _stipend, _desc;
  late int _sem;
  late String _status;
  DateTime? _start, _end;
  XFile? _file;
  String _certUrl = '', _certName = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _company = TextEditingController(text: '${e?['companyName'] ?? ''}');
    _role = TextEditingController(text: '${e?['role'] ?? ''}');
    _stipend = TextEditingController(text: '${e?['stipend'] ?? ''}');
    _desc = TextEditingController(text: '${e?['description'] ?? ''}');
    _sem = (_i(e?['semesterNumber']) ?? widget.maxSemester).clamp(1, widget.maxSemester);
    _status = _internStatuses.contains(e?['status']) ? '${e!['status']}' : 'Ongoing';
    _start = DateTime.tryParse('${e?['startDate'] ?? ''}')?.toLocal();
    _end = DateTime.tryParse('${e?['endDate'] ?? ''}')?.toLocal();
    final c = _m(e?['certificate']);
    _certUrl = '${c['fileUrl'] ?? ''}';
    _certName = '${c['fileName'] ?? ''}';
  }

  @override
  void dispose() {
    _company.dispose();
    _role.dispose();
    _stipend.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isStart) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (isStart ? _start : _end) ?? now,
      firstDate: DateTime(now.year - 6),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null) setState(() => isStart ? _start = picked : _end = picked);
  }

  Future<void> _pickFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
    );
    final f = res?.files.single;
    if (f == null || f.path == null) return;
    if (f.size > 5 * 1024 * 1024) {
      if (mounted) toast(context, 'File must be under 5MB.', success: false);
      return;
    }
    setState(() {
      _file = XFile(f.path!, name: f.name);
      _certName = f.name;
    });
  }

  String? _d(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_start != null && _end != null && _end!.isBefore(_start!)) {
      toast(context, "End date can't be before start date", success: false);
      return;
    }
    setState(() => _saving = true);
    try {
      var cert = {'fileUrl': _certUrl, 'fileName': _certName};
      if (_file != null) {
        final up = await ApiService.uploadStudentFile(studentId: widget.studentId, file: _file!, userId: widget.userId);
        cert = {'fileUrl': '${up['fileUrl'] ?? ''}', 'fileName': '${up['fileName'] ?? _certName}'};
      }
      final body = {
        'semesterNumber': _sem,
        'companyName': _company.text.trim(),
        'role': _role.text.trim(),
        'startDate': _d(_start),
        'endDate': _d(_end),
        'status': _status,
        'stipend': _stipend.text.trim(),
        'description': _desc.text.trim(),
        'certificate': cert,
      };
      if (widget.existing == null) {
        await ApiService.addStudentInternship(widget.studentId, widget.userId, body);
      } else {
        await ApiService.editStudentInternship(widget.studentId, '${widget.existing!['_id']}', widget.userId, body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, 'Could not save internship. Check semester and dates, then try again.', success: false);
      }
    }
  }

  Widget _dateTile(String label, DateTime? d, bool isStart) => Expanded(
        child: OutlinedButton.icon(
          onPressed: _saving ? null : () => _pickDate(isStart),
          icon: const Icon(Icons.calendar_today_rounded, size: 15),
          label: Text(d == null ? label : DateFormat('dd MMM yyyy').format(d)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(isEdit ? 'Edit internship' : 'Add internship', style: AppTheme.display(size: 17)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _sem,
                  decoration: const InputDecoration(labelText: 'Semester *'),
                  items: [for (var s = 1; s <= widget.maxSemester; s++) DropdownMenuItem(value: s, child: Text('Semester $s'))],
                  onChanged: _saving ? null : (v) => setState(() => _sem = v ?? _sem),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _status,
                  decoration: const InputDecoration(labelText: 'Status *'),
                  items: [for (final s in _internStatuses) DropdownMenuItem(value: s, child: Text(s))],
                  onChanged: _saving ? null : (v) => setState(() => _status = v ?? _status),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextFormField(
              controller: _company,
              decoration: const InputDecoration(labelText: 'Company name *'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Company name is required' : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _role,
              decoration: const InputDecoration(labelText: 'Role *'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Role is required' : null,
            ),
            const SizedBox(height: 10),
            Row(children: [_dateTile('Start date', _start, true), const SizedBox(width: 10), _dateTile('End date', _end, false)]),
            const SizedBox(height: 10),
            TextFormField(controller: _stipend, decoration: const InputDecoration(labelText: 'Stipend (optional) e.g. 22000 or Unpaid')),
            const SizedBox(height: 10),
            TextFormField(
              controller: _desc,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'What did you work on? (optional)'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickFile,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(_certName.isEmpty ? 'Attach certificate (PDF/JPG/PNG, max 5MB)' : _certName, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(height: 16),
            AppButton(
              label: _saving ? 'Saving…' : (isEdit ? 'Save changes' : 'Add internship'),
              fullWidth: true,
              onPressed: _saving ? null : _save,
            ),
          ]),
        ),
      ),
    );
  }
}