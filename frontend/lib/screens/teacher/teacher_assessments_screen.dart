import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/api_client.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Read-only view of your assessments: how many students attempted, what is
/// waiting for your review, and (per class) who has / hasn't submitted.
class TeacherAssessmentsScreen extends StatefulWidget {
  const TeacherAssessmentsScreen({super.key});

  @override
  State<TeacherAssessmentsScreen> createState() => _TeacherAssessmentsScreenState();
}

class _TeacherAssessmentsScreenState extends State<TeacherAssessmentsScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await TeacherApi.getMyAssessments();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load assessments.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          const PageHeader(
            eyebrow: 'TEACHING',
            title: 'Assessments',
            description: 'See who has submitted each assessment and what needs your review.',
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Column(children: [
              Text(_error!, style: AppTheme.body(color: AppColors.signalRed)),
              const SizedBox(height: 8),
              AppButton(label: 'Retry', small: true, onPressed: _load),
            ])
          else if (_rows.isEmpty)
            const EmptyState(
              icon: Icons.assignment_ind_rounded,
              title: 'No published assessments',
              subtitle: 'Assessments for your classes will show up here once published.',
            )
          else
            for (final r in _rows) ...[
              _card(r),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> r) {
    final pending = _int(r['pendingReview']);
    final attempts = _int(r['attempts']);
    final below = _int(r['belowThreshold']);
    final avg = r['avgScore'];
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AssessmentStatusScreen(
          assessmentId: '${r['assessmentId']}',
          classId: '${r['classId']}',
          title: '${r['unitName']}',
        ),
      )),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('${r['unitName']}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(size: 15)),
            ),
            AppBadge('${r['type'] ?? 'Unit'}', tone: AppColors.signalBlue),
          ]),
          const SizedBox(height: 3),
          Text(
            [r['subjectCode'], r['subjectName']].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
            style: AppTheme.body(size: 12.5, color: AppColors.ink700),
          ),
          Text('${r['classLabel'] ?? ''}', style: AppTheme.body(size: 12, color: AppColors.ink500)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _pill(Icons.how_to_reg_rounded, '$attempts attempt${attempts == 1 ? '' : 's'}',
                attempts > 0 ? AppColors.signalGreen : AppColors.ink500),
            if (pending > 0)
              _pill(Icons.hourglass_top_rounded, '$pending to review', AppColors.signalAmber),
            if (below > 0)
              _pill(Icons.trending_down_rounded, '$below below pass mark', AppColors.signalRed),
            if (avg != null) _pill(Icons.percent_rounded, 'Avg $avg%', AppColors.signalBlue),
          ]),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(text, style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: color)),
        ]),
      );
}

// =========================================================================
/// Per-class view: every student with Submitted / In review / Not attempted.
class AssessmentStatusScreen extends StatefulWidget {
  final String assessmentId;
  final String classId;
  final String title;
  const AssessmentStatusScreen({
    super.key,
    required this.assessmentId,
    required this.classId,
    required this.title,
  });

  @override
  State<AssessmentStatusScreen> createState() => _AssessmentStatusScreenState();
}

class _AssessmentStatusScreenState extends State<AssessmentStatusScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;
  String _filter = 'All';

  static const _filters = ['All', 'Submitted', 'In review', 'Not attempted'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await TeacherApi.getAssessmentClassAttempts(widget.assessmentId, widget.classId);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load this assessment.';
      });
    }
  }

  List<Map<String, dynamic>> get _students {
    final raw = _data?['rows'];
    return raw is List
        ? raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
        : <Map<String, dynamic>>[];
  }

  /// 'Not attempted' | 'In review' | 'Submitted'
  String _statusOf(Map<String, dynamic> s) {
    if (_int(s['attemptCount']) == 0) return 'Not attempted';
    if (_int(s['pendingReview']) > 0) return 'In review';
    return 'Submitted';
  }

  Color _tone(String st) {
    switch (st) {
      case 'Submitted':
        return AppColors.signalGreen;
      case 'In review':
        return AppColors.signalAmber;
      default:
        return AppColors.signalRed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = (_data?['assessment'] as Map?)?.cast<String, dynamic>() ?? {};
    final sum = (_data?['summary'] as Map?)?.cast<String, dynamic>() ?? {};
    final students = _students;
    final shown = _filter == 'All' ? students : students.where((s) => _statusOf(s) == _filter).toList();
    final total = _int(sum['totalStudents']);
    final attempted = _int(sum['attempted']);

    return Scaffold(
      backgroundColor: AppColors.surface50,
      appBar: AppBar(title: Text(widget.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: AppTheme.body(color: AppColors.signalRed)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      Text(
                        [a['subjectCode'], a['subjectName'], a['classLabel']]
                            .where((e) => e != null && '$e'.isNotEmpty)
                            .join(' · '),
                        style: AppTheme.body(size: 12.5, color: AppColors.ink600),
                      ),
                      const SizedBox(height: 12),
                      AppCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('$attempted of $total students submitted',
                              style: AppTheme.display(size: 15)),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: total == 0 ? 0 : attempted / total,
                              minHeight: 8,
                              backgroundColor: AppColors.mist100,
                              color: AppColors.signalGreen,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${total - attempted} not attempted · ${_int(sum['pendingReview'])} in review'
                            '${_int(sum['malpractice']) > 0 ? ' · ${_int(sum['malpractice'])} integrity flag(s)' : ''}',
                            style: AppTheme.body(size: 12, color: AppColors.ink500),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 36,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          for (final f in _filters)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(f == 'All'
                                    ? 'All (${students.length})'
                                    : '$f (${students.where((s) => _statusOf(s) == f).length})'),
                                selected: _filter == f,
                                onSelected: (_) => setState(() => _filter = f),
                              ),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      if (shown.isEmpty)
                        const EmptyState(
                          icon: Icons.groups_rounded,
                          title: 'No students',
                          subtitle: 'Nobody matches this filter.',
                        )
                      else
                        for (final s in shown) _studentRow(s),
                    ],
                  ),
                ),
    );
  }

  Widget _studentRow(Map<String, dynamic> s) {
    final st = _statusOf(s);
    final latest = (s['latest'] as Map?)?.cast<String, dynamic>();
    final when = DateTime.tryParse('${latest?['submittedAt'] ?? ''}');
    final best = s['bestScore'];
    final flag = _int(s['malpracticeCount']) > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          AppAvatar('${s['name']}', size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s['name']}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink800)),
              Text(
                [
                  if (s['roll'] != null) '${s['roll']}',
                  if (_int(s['attemptCount']) > 0)
                    '${_int(s['attemptCount'])} attempt${_int(s['attemptCount']) == 1 ? '' : 's'}',
                  if (best != null) 'Best $best%',
                  if (when != null) DateFormat('d MMM, h:mm a').format(when.toLocal()),
                ].join(' · '),
                style: AppTheme.body(size: 11.5, color: AppColors.ink500),
              ),
              if (flag)
                Text('Integrity flag raised',
                    style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: AppColors.signalRed)),
            ]),
          ),
          AppBadge(st, tone: _tone(st)),
        ]),
      ),
    );
  }
}
