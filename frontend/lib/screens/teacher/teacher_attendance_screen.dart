import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/api_client.dart';
import '../../services/teacher_api.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// Mobile version of the web "Assignment Evaluation" page
// (pages/teacher/TeacherAssignmentsPage.jsx). Everything on screen comes from
//   GET   /api/student-assignments/review-queue
//   PATCH /api/student-assignments/:id/review
//   POST  /api/student-assignments/:id/analysis/retry
// — nothing is hard-coded.

const _pendingStatuses = ['Submitted', 'Under Evaluation', 'Evaluated'];

const _filters = <(String, String)>[
  ('pending', 'Awaiting review'),
  ('done', 'Approved'),
  ('redo', 'Sent back'),
  ('all', 'All'),
];

num? _n(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}');

Map<String, dynamic> _m(dynamic v) =>
    v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};

List<Map<String, dynamic>> _ml(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : <Map<String, dynamic>>[];

String _nameOf(Map<String, dynamic> a) =>
    _m(_m(a['studentId'])['userId'])['name']?.toString() ?? 'Student';

String _rollOf(Map<String, dynamic> a) => _m(a['studentId'])['roll']?.toString() ?? '';

String _when(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '';
  const mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.day.toString().padLeft(2, '0')} ${mon[d.month - 1]}, '
      '${h12.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} '
      '${d.hour >= 12 ? 'PM' : 'AM'}';
}

(String, Color) _statusMeta(String s) {
  if (_pendingStatuses.contains(s)) return ('Awaiting review', AppColors.signalAmber);
  if (s == 'Approved' || s == 'Published') return ('Approved', AppColors.signalGreen);
  if (s == 'Correction Requested') return ('Correction requested', AppColors.signalRed);
  if (s == 'Rejected') return ('Rejected', AppColors.signalRed);
  return (s, AppColors.ink500);
}

bool _analysisBusy(Map<String, dynamic> a) {
  final st = _m(a['analysis'])['status'];
  return st == 'Pending' || st == 'Running';
}

String _userIdOf(BuildContext context) {
  final u = context.read<AuthState>().user;
  return u?['_id']?.toString() ?? u?['id']?.toString() ?? u?['userId']?.toString() ?? '';
}

String _err(Object e, String fallback) => e is ApiException ? e.message : fallback;

// =========================================================================
//  LIST
// =========================================================================
class TeacherAssignmentsScreen extends StatefulWidget {
  const TeacherAssignmentsScreen({super.key});

  @override
  State<TeacherAssignmentsScreen> createState() => _TeacherAssignmentsScreenState();
}

class _TeacherAssignmentsScreenState extends State<TeacherAssignmentsScreen> {
  List<Map<String, dynamic>> _data = [];
  bool _loading = true;
  String? _error;
  String _filter = 'pending';
  String _query = '';
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final list = await TeacherApi.getAssignmentsForReview();
      if (!mounted) return;
      setState(() {
        _data = list;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (!silent || _data.isEmpty) {
        setState(() {
          _error = _err(e, 'Could not load submissions');
          _loading = false;
        });
      }
    }
    // Same cadence as the web page: quick while an AI check runs, else 1/min.
    _poll?.cancel();
    final busy = _data.any(_analysisBusy);
    _poll = Timer(Duration(seconds: busy ? 5 : 60), () {
      if (mounted) _load(silent: true);
    });
  }

  bool _inFilter(Map<String, dynamic> a, String f) {
    final s = '${a['status']}';
    switch (f) {
      case 'pending':
        return _pendingStatuses.contains(s);
      case 'done':
        return s == 'Approved' || s == 'Published';
      case 'redo':
        return s == 'Correction Requested' || s == 'Rejected';
      default:
        return true;
    }
  }

  Future<void> _open(Map<String, dynamic> a) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _AssignmentDetail(initial: a)),
    );
    if (mounted) _load(silent: true); // the review may have changed the status
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final visible = _data.where((a) {
      if (!_inFilter(a, _filter)) return false;
      if (q.isEmpty) return true;
      return '${_nameOf(a)} ${_rollOf(a)} ${a['subjectName'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return Material(
      color: Colors.transparent,
      child: RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Teaching',
            title: 'Assignment Evaluation',
            description:
                'Written assignments from your students. Review the pages, then approve or send back.',
          ),
          if (_loading)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: AppColors.signalRed, size: 26),
                  const SizedBox(height: 8),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: AppTheme.body(size: 13, color: AppColors.signalRed)),
                  const SizedBox(height: 12),
                  AppButton(label: 'Try again', small: true, onPressed: _load),
                ],
              ),
            )
          else ...[
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _filters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final (key, label) = _filters[i];
                  final on = _filter == key;
                  final count = _data.where((a) => _inFilter(a, key)).length;
                  return InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => setState(() => _filter = key),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on ? AppColors.navy900 : AppTheme.adapt(AppColors.surface0),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: on ? AppColors.navy900 : AppTheme.adapt(AppColors.surface300)),
                      ),
                      child: Row(
                        children: [
                          Text(label,
                              style: AppTheme.body(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: on ? Colors.white : AppColors.ink600)),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: on ? Colors.white.withOpacity(0.2) : AppTheme.adapt(AppColors.surface100),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text('$count',
                                style: AppTheme.body(
                                    size: 10.5,
                                    weight: FontWeight.w700,
                                    color: on ? Colors.white : AppColors.ink600)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Search student, roll or subject',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                ),
              ),
            ),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: EmptyState(
                  icon: Icons.inbox_rounded,
                  title: 'Nothing here',
                  subtitle: 'New submissions appear here and in your notifications.',
                ),
              )
            else
              for (final a in visible) _card(a),
          ],
        ],
      ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> a) {
    final (label, tone) = _statusMeta('${a['status']}');
    final an = _m(a['analysis']);
    final score = _n(_m(an['overall'])['score']);
    final blanks = (a['blankPageNumbers'] as List?)?.length ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(kRadiusLg),
          onTap: () => _open(a),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(_nameOf(a),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                    ),
                    const SizedBox(width: 8),
                    AppBadge(label, tone: tone),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${a['subjectName'] ?? 'Subject'}${_rollOf(a).isNotEmpty ? ' · Roll ${_rollOf(a)}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 12, color: AppColors.ink500),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _meta(Icons.copy_all_rounded, '${a['pageCount'] ?? 0} pages'),
                    _meta(Icons.access_time_rounded, _when(a['submittedAt'])),
                    if (blanks > 0)
                      _meta(Icons.warning_amber_rounded, '$blanks blank', color: AppColors.signalAmber),
                    if (_analysisBusy(a))
                      _meta(Icons.autorenew_rounded, 'AI checking…', color: AppColors.gold600)
                    else if (score != null)
                      _meta(Icons.auto_awesome_rounded, 'AI ${score.round()}%', color: AppColors.gold600),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _meta(IconData icon, String text, {Color? color}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color ?? AppColors.ink500),
          const SizedBox(width: 4),
          Text(text, style: AppTheme.body(size: 11, color: color ?? AppColors.ink500)),
        ],
      );
}

// =========================================================================
//  DETAIL
// =========================================================================
class _AssignmentDetail extends StatefulWidget {
  final Map<String, dynamic> initial;
  const _AssignmentDetail({required this.initial});

  @override
  State<_AssignmentDetail> createState() => _AssignmentDetailState();
}

class _AssignmentDetailState extends State<_AssignmentDetail> {
  late Map<String, dynamic> _a;
  final _remarks = TextEditingController();
  bool _busy = false;
  bool _retrying = false;
  Timer? _poll;

  static const _stages = {
    'ocr': 'Reading the handwriting',
    'similarity': 'Checking for copied work',
    'content': 'Checking the content',
    'finalising': 'Finalising the score',
  };

  @override
  void initState() {
    super.initState();
    _a = Map<String, dynamic>.from(widget.initial);
    _schedule();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _remarks.dispose();
    super.dispose();
  }

  // While the AI check is still running, keep refreshing this submission.
  void _schedule() {
    _poll?.cancel();
    if (!_analysisBusy(_a)) return;
    _poll = Timer(const Duration(seconds: 4), _refresh);
  }

  Future<void> _refresh() async {
    try {
      final list = await TeacherApi.getAssignmentsForReview();
      final fresh = list.where((x) => '${x['_id']}' == '${_a['_id']}');
      if (fresh.isNotEmpty && mounted) setState(() => _a = fresh.first);
    } catch (_) {}
    if (mounted) _schedule();
  }

  Future<void> _retry() async {
    setState(() => _retrying = true);
    try {
      await TeacherApi.retryAssignmentAnalysis('${_a['_id']}');
      if (!mounted) return;
      toast(context, 'Analysis restarted.');
      await _refresh();
    } catch (e) {
      if (mounted) toast(context, _err(e, 'Could not restart the analysis.'), success: false);
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _act(String action) async {
    final remarks = _remarks.text.trim();
    if (action != 'Approved' && remarks.isEmpty) {
      toast(context, 'Add a remark so the student knows what to fix.', success: false);
      return;
    }
    final label = action == 'Approved'
        ? 'Approve this assignment?'
        : action == 'Rejected'
            ? 'Reject this assignment?'
            : 'Send this back for correction?';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: Text('${_nameOf(_a)} will be notified of your decision.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await TeacherApi.reviewAssignment(
        assignmentId: '${_a['_id']}',
        action: action,
        remarks: remarks,
        userId: _userIdOf(context),
      );
      if (!mounted) return;
      toast(context, action == 'Approved' ? 'Assignment approved.' : 'Sent back to the student.');
      setState(() {
        _a['status'] = action;
        _a['remarks'] = remarks;
      });
      _remarks.clear();
    } catch (e) {
      if (mounted) toast(context, _err(e, 'Could not save your review.'), success: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPdf() async {
    final url = TeacherApi.fileUrl('${_a['fileUrl']}');
    if (url == null) return;
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'Could not open the PDF.', success: false);
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final a = _a;
    final (label, tone) = _statusMeta('${a['status']}');
    final blanks = ((a['blankPageNumbers'] as List?) ?? []).map((e) => '$e').toList();
    final pages = _ml(a['pages']);
    final canReview = a['status'] == 'Submitted';
    final hasRemarks = '${a['remarks'] ?? ''}'.isNotEmpty;

    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Assignment')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          AppCard(
            padding: const EdgeInsets.all(16),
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
                          Text(_nameOf(a), style: AppTheme.display(size: 17)),
                          const SizedBox(height: 3),
                          Text(
                            '${_rollOf(a).isNotEmpty ? 'Roll ${_rollOf(a)} · ' : ''}${a['subjectName'] ?? 'Subject'}',
                            style: AppTheme.body(size: 12.5, color: AppColors.ink500),
                          ),
                          const SizedBox(height: 4),
                          Row(children: [
                            const Icon(Icons.access_time_rounded, size: 12, color: AppColors.ink500),
                            const SizedBox(width: 4),
                            Text('Submitted ${_when(a['submittedAt'])}',
                                style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                          ]),
                        ],
                      ),
                    ),
                    AppBadge(label, tone: tone),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip(Icons.copy_all_rounded, '${a['pageCount'] ?? pages.length} pages'),
                    if ('${a['fileUrl'] ?? ''}'.toLowerCase().endsWith('.pdf'))
                      InkWell(
                        onTap: _openPdf,
                        borderRadius: BorderRadius.circular(99),
                        child: _chip(Icons.download_rounded, 'Combined PDF'),
                      ),
                  ],
                ),
                if (blanks.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.signalAmber.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(kRadiusMd),
                      border: Border.all(color: AppColors.signalAmber.withOpacity(0.4)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.signalAmber),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Page${blanks.length > 1 ? 's' : ''} ${blanks.join(', ')} looks blank. '
                            'The student was warned and chose to upload anyway.',
                            style: AppTheme.body(size: 12, color: AppColors.ink700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _aiPanel(),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Submitted pages', style: AppTheme.display(size: 14)),
                const SizedBox(height: 10),
                if (pages.isEmpty)
                  Text('No page images were uploaded.',
                      style: AppTheme.body(size: 12, color: AppColors.ink500))
                else
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.72,
                    children: [
                      for (var i = 0; i < pages.length; i++) _pageTile(pages, i),
                    ],
                  ),
              ],
            ),
          ),
          if (canReview || hasRemarks) ...[
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.rate_review_rounded, size: 16, color: AppColors.gold600),
                    const SizedBox(width: 6),
                    Text('Review', style: AppTheme.display(size: 14)),
                  ]),
                  const SizedBox(height: 10),
                  if (canReview) ...[
                    TextField(
                      controller: _remarks,
                      minLines: 3,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: 'Remarks for the student (required when sending back)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: 'Approve',
                      icon: Icons.check_circle_rounded,
                      fullWidth: true,
                      onPressed: _busy ? null : () => _act('Approved'),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: AppButton(
                            label: 'Request correction',
                            small: true,
                            variant: AppBtnVariant.secondary,
                            onPressed: _busy ? null : () => _act('Correction Requested'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppButton(
                            label: 'Reject',
                            small: true,
                            variant: AppBtnVariant.danger,
                            onPressed: _busy ? null : () => _act('Rejected'),
                          ),
                        ),
                      ],
                    ),
                  ] else
                    Text('${a['remarks']}', style: AppTheme.body(size: 13, color: AppColors.ink700)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: AppTheme.adapt(AppColors.surface100), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: AppColors.gold600),
          const SizedBox(width: 6),
          Text(text,
              style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink700)),
        ]),
      );

  Widget _pageTile(List<Map<String, dynamic>> pages, int i) {
    final p = pages[i];
    final url = TeacherApi.fileUrl('${p['imageUrl']}') ?? '';
    final blank = p['isBlank'] == true;
    return InkWell(
      borderRadius: BorderRadius.circular(kRadiusMd),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _PageViewer(
            urls: [for (final x in pages) TeacherApi.fileUrl('${x['imageUrl']}') ?? ''],
            start: i,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(kRadiusMd),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              color: AppTheme.adapt(AppColors.surface100),
              child: Image.network(
                url,
                fit: BoxFit.cover,
                loadingBuilder: (c, child, prog) => prog == null
                    ? child
                    : const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                errorBuilder: (_, __, ___) =>
                    const Center(child: Icon(Icons.broken_image_outlined, color: AppColors.ink400)),
              ),
            ),
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: blank ? AppColors.signalAmber : AppTheme.adapt(Colors.black).withOpacity(0.6),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(blank ? 'Page ${i + 1} · blank' : 'Page ${i + 1}',
                    style: AppTheme.body(size: 10, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------- AI panel
  Widget _aiPanel() {
    final an = _m(_a['analysis']);
    final status = '${an['status'] ?? 'None'}';
    final overall = _m(an['overall']);

    Widget body;
    if (status == 'Pending' || status == 'Running') {
      final progress = (_n(an['progress']) ?? 0).toDouble();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_stages['${an['stage']}'] ?? 'Waiting to start…',
              style: AppTheme.body(size: 12.5, color: AppColors.ink700)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress > 0 ? progress / 100 : null,
              minHeight: 6,
              backgroundColor: AppTheme.adapt(AppColors.surface200),
              valueColor: const AlwaysStoppedAnimation(AppColors.gold500),
            ),
          ),
        ],
      );
    } else if (status == 'Failed' || status == 'None') {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status == 'Failed'
                ? (an['error']?.toString().isNotEmpty == true
                    ? 'The AI check failed: ${an['error']}'
                    : 'The AI check failed.')
                : 'No AI check has run for this submission yet.',
            style: AppTheme.body(size: 12.5, color: AppColors.ink700),
          ),
          const SizedBox(height: 10),
          AppButton(
            label: _retrying ? 'Starting…' : (status == 'Failed' ? 'Retry analysis' : 'Run AI check'),
            small: true,
            variant: AppBtnVariant.secondary,
            icon: Icons.refresh_rounded,
            onPressed: _retrying ? null : _retry,
          ),
        ],
      );
    } else {
      final score = _n(overall['score']);
      final notes = ((overall['notes'] as List?) ?? []).map((e) => '$e').toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (score != null) ...[
            Row(
              children: [
                _ring(score.toDouble()),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ('${overall['band'] ?? ''}'.isNotEmpty)
                        AppBadge('${overall['band']}',
                            tone: overall['band'] == 'Strong'
                                ? AppColors.signalGreen
                                : overall['band'] == 'Fair'
                                    ? AppColors.signalAmber
                                    : AppColors.signalRed),
                      const SizedBox(height: 4),
                      Text('Preliminary mark — you make the final decision.',
                          style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                    ],
                  ),
                ),
              ],
            ),
            for (final n in notes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 13, color: AppColors.ink500),
                    const SizedBox(width: 6),
                    Expanded(child: Text(n, style: AppTheme.body(size: 11.5, color: AppColors.ink600))),
                  ],
                ),
              ),
            const SizedBox(height: 14),
          ],
          _handwriting(_m(an['authenticity'])),
          const SizedBox(height: 10),
          _originality(_m(an['similarity'])),
          const SizedBox(height: 10),
          _content(_m(an['content'])),
        ],
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.auto_awesome_rounded, size: 15, color: AppColors.gold600),
            const SizedBox(width: 6),
            Text('AI Preliminary Evaluation', style: AppTheme.display(size: 14)),
          ]),
          const SizedBox(height: 12),
          body,
        ],
      ),
    );
  }

  Widget _ring(double v) {
    final color = v >= 70 ? AppColors.signalGreen : v >= 45 ? AppColors.gold500 : AppColors.signalRed;
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 64,
            height: 64,
            child: CircularProgressIndicator(
              value: math.min(1.0, math.max(0.0, v / 100)),
              strokeWidth: 6,
              backgroundColor: AppTheme.adapt(AppColors.surface200),
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          Text('${v.round()}', style: AppTheme.display(size: 17)),
        ],
      ),
    );
  }

  Widget _scoreBox(IconData icon, String title, num? value, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface100),
        borderRadius: BorderRadius.circular(kRadiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 14, color: AppColors.gold600),
            const SizedBox(width: 6),
            Expanded(
                child: Text(title,
                    style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink800))),
            Text(value == null ? '—' : '${value.round()}%',
                style: AppTheme.display(size: 14)),
          ]),
          if (value != null) ...[
            const SizedBox(height: 8),
            AppProgressBar(value: math.min(100.0, math.max(0.0, value.toDouble()))),
          ],
          ...children,
        ],
      ),
    );
  }

  Widget _line(String text, {Color? color}) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: AppTheme.body(size: 11.5, color: color ?? AppColors.ink600)),
      );

  Widget _handwriting(Map<String, dynamic> au) {
    final flags = ((au['flags'] as List?) ?? []).map((e) => '$e').toList();
    return _scoreBox(Icons.draw_rounded, 'Handwriting', _n(au['score']), [
      if ('${au['verdict'] ?? ''}'.isNotEmpty) _line('${au['verdict']}'),
      for (final f in flags) _line('• $f', color: AppColors.signalAmber),
    ]);
  }

  Widget _originality(Map<String, dynamic> sim) {
    final matches = _ml(sim['matches']);
    final max = _n(sim['maxSimilarity']);
    return _scoreBox(Icons.copy_rounded, 'Originality', _n(sim['originality']), [
      if ((_n(sim['comparedWith']) ?? 0) > 0)
        _line('Compared with ${_n(sim['comparedWith'])!.round()} other submission(s)'
            '${max != null ? ' · highest match ${max.round()}%' : ''}'),
      for (final m in matches)
        _line(
          '${m['studentName'] ?? 'Another student'}'
          '${'${m['roll'] ?? ''}'.isNotEmpty ? ' (${m['roll']})' : ''}'
          ' — ${_n(m['similarity'])?.round() ?? 0}% ${m['kind'] == 'image' ? 'image' : 'text'} match',
          color: (_n(m['similarity']) ?? 0) >= 60 ? AppColors.signalRed : AppColors.ink600,
        ),
    ]);
  }

  Widget _content(Map<String, dynamic> c) {
    final strengths = ((c['strengths'] as List?) ?? []).map((e) => '$e').toList();
    final gaps = ((c['gaps'] as List?) ?? []).map((e) => '$e').toList();
    String part(String k, String label) =>
        _n(c[k]) == null ? '' : '$label ${_n(c[k])!.round()}%';
    final parts = [part('relevance', 'Relevance'), part('accuracy', 'Accuracy'), part('coverage', 'Coverage')]
        .where((e) => e.isNotEmpty)
        .join(' · ');
    return _scoreBox(Icons.menu_book_rounded, 'Content', _n(c['score']), [
      if (parts.isNotEmpty) _line(parts),
      if (c['offTopic'] == true)
        _line('This submission looks off-topic for the subject.', color: AppColors.signalRed),
      if (c['injectionAttempt'] == true)
        _line('The page text tried to instruct the AI grader. Treat this score with caution.',
            color: AppColors.signalRed),
      if ('${c['reasoning'] ?? ''}'.isNotEmpty) _line('${c['reasoning']}'),
      for (final s in strengths) _line('+ $s', color: AppColors.signalGreen),
      for (final g in gaps) _line('– $g', color: AppColors.signalAmber),
    ]);
  }
}

// =========================================================================
//  Full-screen page viewer (swipe between pages, pinch to zoom)
// =========================================================================
class _PageViewer extends StatefulWidget {
  final List<String> urls;
  final int start;
  const _PageViewer({required this.urls, required this.start});

  @override
  State<_PageViewer> createState() => _PageViewerState();
}

class _PageViewerState extends State<_PageViewer> {
  late final PageController _ctrl = PageController(initialPage: widget.start);
  late int _i = widget.start;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('Page ${_i + 1} of ${widget.urls.length}'),
      ),
      body: PageView.builder(
        controller: _ctrl,
        itemCount: widget.urls.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (_, i) => InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Center(
            child: Image.network(
              widget.urls[i],
              fit: BoxFit.contain,
              loadingBuilder: (c, child, prog) => prog == null
                  ? child
                  : const Center(child: CircularProgressIndicator()),
              errorBuilder: (_, __, ___) =>
                  const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
            ),
          ),
        ),
      ),
    );
  }
}
