import 'dart:async';

import '../shared/notifications_screen.dart';
import 'package:flutter/material.dart';
import '../../data/dummy_data.dart' as dummy;
import '../../services/api_service.dart';
import '../../models/student_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/list_page.dart';
import '../../widgets/row_card.dart';
import '../../widgets/student/flutter__async_screen.dart';
import '../../state/auth_state.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import '../shared/protected_viewers.dart';
export 'student_newsletter_screen.dart' show StudentNewsletter;
export 'student_resume_screen.dart';
export 'student_academics_screens.dart';

// ──────────────────────────────────────────────────────────────
// REAL: StudentSubjects, StudentSubjectUnits, StudentMaterialsScreen
// ──────────────────────────────────────────────────────────────
class StudentSubjects extends StatelessWidget {
  const StudentSubjects({super.key});
  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentCurrentSubjects(studentId),
      builder: (ctx, data, reload) {
        final subjects = (data['subjects'] as List? ?? []).cast<Map<String, dynamic>>();
        final semesterLabel = data['semesterLabel'] as String?;
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Academics',
          title: 'My Subjects',
          description: (data['courseName'] != null)
              ? '${data['courseName']} · ${semesterLabel ?? ''}'
              : 'Semester-wise subjects and unit-wise learning materials.',
          items: subjects,
          searchKey: (s) => s['name'] as String? ?? '',
          emptyIcon: Icons.menu_book_outlined,
          itemBuilder: (ctx2, s) => RowCard(
            title: s['name'] as String? ?? '',
            subtitle: s['code'] as String? ?? '',
            useAvatar: false,
            leadingIcon: Icons.menu_book_outlined,
            trailing: AppBadge('${s['totalUnits'] ?? 0} units', tone: AppColors.gold600),
            onTap: () => Navigator.of(ctx2).push(MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(),
                body: SafeArea(
                  child: StudentSubjectUnits(
                    subjectId: s['_id'] as String? ?? '',
                    subjectName: s['name'] as String? ?? '',
                    subjectCode: s['code'] as String? ?? '',
                  ),
                ),
              ),
            )),
          ),
        );
      },
    );
  }
}

class StudentSubjectUnits extends StatelessWidget {
  final String subjectId;
  final String subjectName;
  final String subjectCode;
  const StudentSubjectUnits({
    super.key,
    required this.subjectId,
    required this.subjectName,
    required this.subjectCode,
  });

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentSubjectDetail(studentId, subjectId),
      builder: (ctx, data, reload) {
        final units = (data['units'] as List? ?? []).cast<Map<String, dynamic>>();
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Academics',
          title: (data['name'] as String?) ?? subjectName,
          description: 'Work through each unit in order. Materials and question banks are inside.',
          items: units,
          searchKey: (u) => u['name'] as String? ?? '',
          emptyIcon: Icons.menu_book_outlined,
          itemBuilder: (ctx2, u) => RowCard(
            title: u['name'] as String? ?? '',
            subtitle: 'Unit',
            useAvatar: false,
            leadingIcon: Icons.folder_open_rounded,
            onTap: () => Navigator.of(ctx2).push(MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(),
                body: SafeArea(
                  child: StudentMaterialsScreen(
                    subjectId: subjectId,
                    unitId: u['_id'] as String? ?? '',
                    unitName: u['name'] as String? ?? '',
                  ),
                ),
              ),
            )),
          ),
        );
      },
    );
  }
}

class StudentMaterialsScreen extends StatelessWidget {
  final String subjectId;
  final String unitId;
  final String unitName;
  const StudentMaterialsScreen({
    super.key,
    required this.subjectId,
    required this.unitId,
    required this.unitName,
  });

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentUnitMaterials(studentId, subjectId, unitId),
      builder: (ctx, data, reload) {
        final materials = (data['materials'] as List? ?? []).cast<Map<String, dynamic>>();
        final questionBank = (data['questionBank'] as List? ?? []).cast<Map<String, dynamic>>();
        final combined = [
          ...materials.map((m) => {...m, '_kind': null}),
          ...questionBank.map((q) => {...q, '_kind': (q['kind'] as String?) ?? 'Question Bank'}),
        ];
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Learning',
          title: (data['name'] as String?) ?? unitName,
          description: 'Opens in the secure in-app viewer — screenshots and recording are blocked.',
          items: combined,
          searchKey: (m) => m['name'] as String? ?? '',
          emptyIcon: Icons.folder_off_outlined,
          itemBuilder: (ctx2, m) {
            final type = m['type'] as String? ?? '';
            final isVideo = type == 'Video';
            final kind = m['_kind'] as String?;
            final subtitle = isVideo
                ? type
                : [type, if (m['size'] != null) m['size'] as String]
                    .where((s) => s.isNotEmpty)
                    .join(' · ');
            return RowCard(
              title: m['name'] as String? ?? '',
              subtitle: kind != null ? '$kind · $subtitle' : subtitle,
              useAvatar: false,
              leadingIcon: isVideo ? Icons.play_circle_outline : Icons.picture_as_pdf_outlined,
              trailing: Icon(Icons.remove_red_eye_outlined, color: AppTheme.adaptText(AppColors.ink400)),
              onTap: () => openProtectedContent(
                ctx2,
                title: m['name'] as String? ?? 'Material',
                isVideo: isVideo,
                url: ApiService.materialStreamUrl(
                  courseId: '${data['courseId'] ?? ''}',
                  unitId: '${data['_id'] ?? unitId}',
                  materialId: '${m['_id']}',
                  questionBank: kind != null,
                ),
                progress: (isVideo && kind == null)
                    ? VideoProgressInfo(
                        courseId: '${data['courseId'] ?? ''}',
                        unitId: '${data['_id'] ?? unitId}',
                        materialId: '${m['_id']}',
                        studentId: studentId,
                      )
                    : null,
              ),
            );
          },
        );
      },
    );
  }
}

// ──────────────────────────────────────────────────────────────
// DUMMY: StudentVideos, StudentAssignmentsScreen (no endpoints)
// ──────────────────────────────────────────────────────────────
class StudentVideos extends StatelessWidget {
  const StudentVideos({super.key});

  static String _mmss(num seconds) {
    final m = seconds ~/ 60, s = (seconds % 60).floor();
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () async {
        final videos = await ApiService.getStudentVideos(studentId);
        final progress = await ApiService.getStudentWatchProgress(
            studentId, videos.map((v) => '${v['_id']}').toList());
        return {'videos': videos, 'progress': progress};
      },
      builder: (ctx, data, reload) {
        final videos = (data['videos'] as List).cast<Map<String, dynamic>>();
        final progress = (data['progress'] as Map).cast<String, dynamic>();
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Learning',
          title: 'Video Tutorials',
          description: 'Streaming only — no download. Progress is tracked automatically.',
          items: videos,
          searchKey: (v) => '${v['name'] ?? ''} ${v['subjectName'] ?? ''}',
          emptyIcon: Icons.video_library_outlined,
          itemBuilder: (ctx2, v) {
            final unlocked = v['unlocked'] == true;
            final p = progress['${v['_id']}'] as Map?;
            final last = (p?['lastPositionSeconds'] as num?) ?? 0;
            final dur = (p?['durationSeconds'] as num?) ?? 0;
            final pct = dur > 0 ? ((last / dur) * 100).clamp(0, 100).round() : 0;
            final base = '${v['subjectName'] ?? ''} · ${v['unitName'] ?? ''}';
            return RowCard(
              title: '${v['name'] ?? 'Video'}',
              subtitle: !unlocked
                  ? '$base · Locked'
                  : last > 0
                      ? '$base · Resume at ${_mmss(last)}'
                      : base,
              useAvatar: false,
              leadingIcon: unlocked ? Icons.play_circle_fill_rounded : Icons.lock_outline_rounded,
              trailing: unlocked && pct > 0 ? AppBadge('$pct%', tone: AppColors.gold600) : null,
              onTap: () {
                if (!unlocked) {
                  toast(ctx2, 'Locked — finish the earlier units to unlock this video');
                  return;
                }
                openProtectedContent(
                  ctx2,
                  title: '${v['name'] ?? 'Video'}',
                  isVideo: true,
                  url: ApiService.materialStreamUrl(
                    courseId: '${v['courseId'] ?? ''}',
                    unitId: '${v['unitId'] ?? ''}',
                    materialId: '${v['_id'] ?? ''}',
                  ),
                  progress: VideoProgressInfo(
                    courseId: '${v['courseId'] ?? ''}',
                    unitId: '${v['unitId'] ?? ''}',
                    materialId: '${v['_id'] ?? ''}',
                    studentId: studentId,
                    resumeSeconds: last.toInt(),
                  ),
                ).then((_) => reload());
              },
            );
          },
        );
      },
    );
  }
}

class StudentAssignmentsScreen extends StatelessWidget {
  const StudentAssignmentsScreen({super.key});

  static const _navy = Color(0xFF12264A);
  static const _editable = ['Not Submitted', 'Rejected', 'Correction Requested'];
  static const _finalStates = ['Approved', 'Published'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String? _fmtDate(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    if (d == null) return null;
    return '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';
  }

  static List _pagesOf(Map<String, dynamic>? a) => (a?['pages'] is List) ? a!['pages'] as List : const [];

  static int _pageCount(Map<String, dynamic>? a) {
    final n = a?['pageCount'] ?? a?['totalPages'];
    if (n is num) return n.toInt();
    return _pagesOf(a).length;
  }

  Future<void> _viewPages(BuildContext ctx, String studentId, String subjectId, String title) async {
    List raw = const [];
    try {
      final data = await ApiService.getStudentAssignment(studentId, subjectId);
      final m = (data['assignment'] is Map) ? (data['assignment'] as Map) : data;
      final p = m['pages'] ?? m['files'] ?? m['images'];
      if (p is List) raw = p;
    } catch (e) {
      if (ctx.mounted) toast(ctx, 'Could not load pages: $e', success: false);
      return;
    }
    final urls = raw
        .map((p) => p is Map ? (p['url'] ?? p['path'] ?? p['fileUrl'] ?? p['filePath'] ?? p['imageUrl'] ?? '') : p)
        .map((p) => '$p')
        .where((p) => p.isNotEmpty)
        .map(ApiService.assignmentPageUrl)
        .toList();
    if (!ctx.mounted) return;
    if (urls.isEmpty) {
      toast(ctx, 'No pages found for this assignment.');
      return;
    }
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.8,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(title, style: AppTheme.display(size: 15)),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: urls.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    urls[i],
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Container(
                      height: 80,
                      alignment: Alignment.center,
                      color: const Color(0xFFF3F3F5),
                      child: Text('Page ${i + 1} could not be loaded',
                          style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentAssignmentsOverview(studentId),
      builder: (ctx, data, reload) {
        final rows = ((data['subjects'] as List?) ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

        String statusOf(Map<String, dynamic> r) {
          final a = r['assignment'] as Map?;
          return r['unlocked'] == true ? (a?['status']?.toString() ?? 'Not Submitted') : 'Locked';
        }

        final ready = rows.where((r) => _editable.contains(statusOf(r))).length;
        final approved = rows.where((r) => _finalStates.contains(statusOf(r))).length;
        final inReview = rows.where((r) {
          final st = statusOf(r);
          return st != 'Locked' && !_editable.contains(st) && !_finalStates.contains(st);
        }).length;

        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageHeader(
                eyebrow: 'Learning',
                title: 'Assignments',
                description: "Each subject's written assignment opens once you pass its final assessment.",
              ),
              _AsgHero(ready: ready, inReview: inReview, approved: approved),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('No subjects found for your semester.',
                      style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                ),
              ...rows.map((r) {
                final unlocked = r['unlocked'] == true;
                final a = (r['assignment'] as Map?)?.cast<String, dynamic>();
                final status = statusOf(r);
                final remarks = (a?['remarks'] ?? '').toString();
                final done = (r['completedUnits'] as num?)?.toInt() ?? 0;
                final total = (r['totalUnits'] as num?)?.toInt() ?? 0;
                final isFinal = _finalStates.contains(status);
                final canUpload = _editable.contains(status);
                final inRev = unlocked && !canUpload && !isFinal;

                final tone = isFinal
                    ? AppColors.signalGreen
                    : inRev
                        ? AppColors.signalAmber
                        : canUpload
                            ? AppColors.gold600
                            : AppColors.ink400;

                final pages = _pageCount(a);
                final date = _fmtDate(a?['submittedAt'] ?? a?['updatedAt'] ?? a?['createdAt']);

                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _AsgCard(
                    tone: tone,
                    code: '${r['code'] ?? ''}',
                    name: r['name']?.toString() ?? 'Subject',
                    status: status,
                    unitsDone: total > 0 && done >= total,
                    unitsLabel: 'Units $done/$total',
                    testDone: unlocked,
                    assignmentState: isFinal ? 2 : (inRev ? 1 : 0),
                    pages: pages,
                    date: date,
                    remarks: remarks,
                    action: !unlocked
                        ? null
                        : canUpload
                            ? _AsgAction(
                                icon: Icons.upload_rounded,
                                label: status == 'Not Submitted' ? 'Upload assignment' : 'Upload corrected copy',
                                onTap: () async {
                                  final ok = await showModalBottomSheet<bool>(
                                    context: ctx,
                                    isScrollControlled: true,
                                    builder: (_) => _AssignmentUploadSheet(
                                      studentId: studentId,
                                      subjectId: r['subjectId']?.toString() ?? '',
                                      subjectName: r['name']?.toString() ?? 'Subject',
                                      isRedo: status != 'Not Submitted',
                                    ),
                                  );
                                  if (ok == true) reload();
                                },
                              )
                            : _AsgAction(
                                icon: Icons.visibility_outlined,
                                label: 'View pages',
                                onTap: () => _viewPages(ctx, studentId, r['subjectId']?.toString() ?? '', r['name']?.toString() ?? 'Assignment'),
                              ),
                    lockedNote: unlocked ? null : 'Pass the final assessment to unlock this assignment.',
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class _AsgHero extends StatelessWidget {
  final int ready, inReview, approved;
  const _AsgHero({required this.ready, required this.inReview, required this.approved});

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String label, int n) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withOpacity(0.14)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, size: 11, color: Colors.white70),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 10, weight: FontWeight.w500, color: Colors.white70)),
                ),
              ]),
              const SizedBox(height: 6),
              Text('$n', style: AppTheme.body(size: 22, weight: FontWeight.w700, color: Colors.white)),
            ]),
          ),
        );

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: StudentAssignmentsScreen._navy,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(children: [
        Positioned(
          right: 0,
          top: 0,
          child: Icon(Icons.description_outlined, size: 54, color: Colors.white.withOpacity(0.10)),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('WRITTEN SUBMISSIONS',
              style: AppTheme.mono(size: 10, color: Colors.white70)),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 40),
            child: Text(
              'Upload your handwritten work. We check every sheet before it reaches your teacher.',
              style: AppTheme.body(size: 16, weight: FontWeight.w700, color: Colors.white),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            tile(Icons.upload_outlined, 'Ready to submit', ready),
            const SizedBox(width: 8),
            tile(Icons.schedule_rounded, 'In review', inReview),
            const SizedBox(width: 8),
            tile(Icons.check_circle_outline_rounded, 'Approved', approved),
          ]),
        ]),
      ]),
    );
  }
}

class _AsgAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _AsgAction({required this.icon, required this.label, required this.onTap});
}

class _AsgCard extends StatelessWidget {
  final Color tone;
  final String code, name, status, unitsLabel;
  final bool unitsDone, testDone;
  final int assignmentState; // 0 pending, 1 in review, 2 done
  final int pages;
  final String? date, lockedNote;
  final String remarks;
  final _AsgAction? action;

  const _AsgCard({
    required this.tone,
    required this.code,
    required this.name,
    required this.status,
    required this.unitsLabel,
    required this.unitsDone,
    required this.testDone,
    required this.assignmentState,
    required this.pages,
    required this.date,
    required this.remarks,
    required this.action,
    required this.lockedNote,
  });

  Widget _step(String label, int state) {
    // state: 0 pending, 1 in progress, 2 done
    final color = state == 2
        ? AppColors.signalGreen
        : state == 1
            ? AppColors.signalAmber
            : AppColors.ink400;
    final icon = state == 2
        ? Icons.check_circle_rounded
        : state == 1
            ? Icons.schedule_rounded
            : Icons.radio_button_unchecked_rounded;
    return SizedBox(
      width: 64,
      child: Column(children: [
        Icon(icon, size: 24, color: color),
        const SizedBox(height: 4),
        Text(label,
            textAlign: TextAlign.center,
            style: AppTheme.body(size: 10, weight: FontWeight.w500, color: AppColors.ink500)),
      ]),
    );
  }

  Widget _line(bool active) => Expanded(
        child: Container(
          height: 2,
          margin: const EdgeInsets.only(bottom: 18),
          color: active ? AppColors.gold400 : const Color(0xFFE6E6EA),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final meta = <Widget>[
      if (pages > 0)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.copy_rounded, size: 12, color: AppColors.gold600),
          const SizedBox(width: 4),
          Text('$pages page${pages == 1 ? '' : 's'}',
              style: AppTheme.body(size: 11, color: AppColors.ink500)),
        ]),
      if (date != null)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.schedule_rounded, size: 12, color: AppColors.gold600),
          const SizedBox(width: 4),
          Text(date!, style: AppTheme.body(size: 11, color: AppColors.ink500)),
        ]),
    ];

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppTheme.adapt(Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE6E6EA)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(height: 4, color: tone),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tone.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  status == 'Locked' ? Icons.lock_outline_rounded : Icons.workspace_premium_outlined,
                  size: 20,
                  color: tone,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (code.isNotEmpty)
                    Text(code, style: AppTheme.mono(size: 10, color: AppColors.ink400)),
                  Text(name,
                      style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900)),
                ]),
              ),
              const SizedBox(width: 8),
              AppBadge(status, tone: tone),
            ]),
            const SizedBox(height: 14),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _step('Units', unitsDone ? 2 : 1),
              _line(unitsDone),
              _step('Final test', testDone ? 2 : 0),
              _line(testDone),
              _step('Assignment', assignmentState),
            ]),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 2),
              Wrap(spacing: 14, runSpacing: 6, children: meta),
            ],
            if (remarks.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Remarks: $remarks', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            ],
            if (lockedNote != null) ...[
              const SizedBox(height: 8),
              Text(lockedNote!, style: AppTheme.body(size: 11.5, color: AppColors.ink400)),
            ],
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: action!.onTap,
                icon: Icon(action!.icon, size: 16),
                label: Text(action!.label),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Timetable — day-tabbed schedule view with live "NOW" period
// ──────────────────────────────────────────────────────────────
class StudentTimetableScreen extends StatefulWidget {
  const StudentTimetableScreen({super.key});
  @override
  State<StudentTimetableScreen> createState() => _StudentTimetableScreenState();
}

class _StudentTimetableScreenState extends State<StudentTimetableScreen> {
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  String? _selectedDay;
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _todayName() => _days[_now.weekday - 1];

  static int? _toMinutes(dynamic t) {
    final s = (t?.toString() ?? '').trim();
    if (s.isEmpty) return null;
    final ampm = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$', caseSensitive: false)
        .firstMatch(s);
    if (ampm != null) {
      var h = int.tryParse(ampm.group(1)!) ?? 0;
      final m = int.tryParse(ampm.group(2)!) ?? 0;
      final isPM = ampm.group(3)!.toUpperCase() == 'PM';
      if (h == 12) {
        h = isPM ? 12 : 0;
      } else if (isPM) {
        h += 12;
      }
      return h * 60 + m;
    }
    final parts = s.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  String _time12(dynamic v) {
    final parts = (v?.toString() ?? '').split(':');
    if (parts.length < 2) return v?.toString() ?? '';
    final h = int.tryParse(parts[0]) ?? 0;
    final m = parts[1].padLeft(2, '0').substring(0, 2);
    return '${h % 12 == 0 ? 12 : h % 12}:$m ${h >= 12 ? 'PM' : 'AM'}';
  }

  bool _isNow(Map<String, dynamic> p) {
    final start = _toMinutes(p['startTime']);
    final end = _toMinutes(p['endTime']);
    if (start == null || end == null) return false;
    final nowMin = _now.hour * 60 + _now.minute;
    return nowMin >= start && nowMin < end;
  }

  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return const UnlinkedAccountNotice();

    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getStudentTimetableFull(studentId),
      builder: (ctx, tt, reload) {
        const header = PageHeader(
          eyebrow: 'Academics',
          title: 'Timetable',
          description: 'Your weekly class schedule.',
        );

        if (tt['available'] != true) {
          return ListView(children: [
            header,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                tt['reason']?.toString() ?? 'Timetable not available yet.',
                style: AppTheme.body(size: 12.5, color: AppColors.ink500),
              ),
            ),
          ]);
        }

        final periods =
            ((tt['periods'] as List?) ?? []).cast<Map<String, dynamic>>();
        final slots =
            ((tt['slots'] as List?) ?? []).cast<Map<String, dynamic>>();
        final teacher = (tt['classTeacher'] as Map?)?['name']?.toString();
        final workStart = tt['workingHoursStart'];
        final workEnd = tt['workingHoursEnd'];

        final activeDays =
            _days.where((d) => slots.any((s) => s['day'] == d)).toList();
        final today = _todayName();

        if (activeDays.isEmpty) {
          return ListView(children: [
            header,
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('No classes scheduled this week.'),
            ),
          ]);
        }

        final initialDay =
            activeDays.contains(today) ? today : activeDays.first;
        final selected =
            (_selectedDay != null && activeDays.contains(_selectedDay))
                ? _selectedDay!
                : initialDay;

        final rows = <Map<String, dynamic>>[];
        for (final p in periods) {
          final slot = slots.firstWhere(
            (s) =>
                s['day'] == selected &&
                s['periodId']?.toString() == p['periodId']?.toString(),
            orElse: () => const <String, dynamic>{},
          );
          rows.add({'period': p, 'slot': slot});
        }

        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              header,

              // Context chips
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (workStart != null && workEnd != null)
                      _TTContextChip(
                        icon: Icons.access_time_rounded,
                        text: '${_time12(workStart)} – ${_time12(workEnd)}',
                      ),
                    if (teacher != null && teacher.isNotEmpty)
                      _TTContextChip(
                        icon: Icons.person_outline_rounded,
                        text: 'Class teacher: $teacher',
                      ),
                  ],
                ),
              ),

              // Day tabs
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: activeDays.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final d = activeDays[i];
                    return _TTDayChip(
                      label: d.substring(0, 3),
                      isToday: d == today,
                      selected: d == selected,
                      onTap: () => setState(() => _selectedDay = d),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),

              // Selected day card
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(selected, style: AppTheme.display(size: 14)),
                        if (selected == today) ...[
                          const SizedBox(width: 8),
                          const AppBadge('Today'),
                        ],
                      ]),
                      const SizedBox(height: 12),
                      for (final row in rows)
                        _TTPeriodRow(
                          period: (row['period'] as Map)
                              .cast<String, dynamic>(),
                          slot:
                              (row['slot'] as Map).cast<String, dynamic>(),
                          isToday: selected == today,
                          isNow: selected == today &&
                              _isNow((row['period'] as Map)
                                  .cast<String, dynamic>()),
                          time12: _time12,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Small private widgets used only by the timetable ──────────
class _TTContextChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _TTContextChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F3F5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 12, color: AppColors.gold600),
        const SizedBox(width: 5),
        Text(
          text,
          style: AppTheme.body(
            size: 11,
            weight: FontWeight.w500,
            color: AppColors.ink600,
          ),
        ),
      ]),
    );
  }
}

class _TTDayChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  const _TTDayChip({
    required this.label,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? AppColors.gold600
        : isToday
            ? AppColors.gold600.withOpacity(0.10)
            : AppTheme.adapt(Colors.white);
    final border = selected
        ? AppColors.gold600
        : isToday
            ? AppColors.gold400
            : const Color(0xFFE6E6EA);
    final fg = selected
        ? Colors.white
        : isToday
            ? AppColors.gold600
            : AppColors.ink600;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(
            label,
            style: AppTheme.body(
              size: 12,
              weight: FontWeight.w600,
              color: fg,
            ),
          ),
          if (isToday && !selected) ...[
            const SizedBox(width: 4),
            Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: AppColors.gold600,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _TTPeriodRow extends StatelessWidget {
  final Map<String, dynamic> period;
  final Map<String, dynamic> slot;
  final bool isToday;
  final bool isNow;
  final String Function(dynamic) time12;

  const _TTPeriodRow({
    required this.period,
    required this.slot,
    required this.isToday,
    required this.isNow,
    required this.time12,
  });

  @override
  Widget build(BuildContext context) {
    final type = period['type']?.toString() ?? '';
    final isBreak = type == 'Break' || type == 'Lunch';
    final range =
        '${time12(period['startTime'])}–${time12(period['endTime'])}';

    if (isBreak) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(
            type == 'Lunch'
                ? Icons.lunch_dining_outlined
                : Icons.coffee_outlined,
            size: 14,
            color: AppTheme.adaptText(AppColors.ink400),
          ),
          const SizedBox(width: 6),
          Text(
            '$type · $range',
            style: AppTheme.body(size: 11, color: AppColors.ink400),
          ),
        ]),
      );
    }

    final subject = slot['subject']?.toString() ?? '';
    final subjectCode = slot['subjectCode']?.toString() ?? '';
    final teacherName = slot['teacherName']?.toString() ?? '';
    final labRoom = slot['labRoom']?.toString() ?? '';
    final isLab = slot['isLab'] == true;
    final hasContent = subject.isNotEmpty || isLab;

    if (!hasContent) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 92,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                period['label']?.toString() ?? '',
                style: AppTheme.body(
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: AppColors.ink400,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                range,
                style: AppTheme.mono(size: 10, color: AppColors.ink400),
              ),
            ]),
          ),
          Container(
            width: 3,
            height: 32,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFE6E6EA),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Free',
                style: AppTheme.body(
                  size: 11.5,
                  weight: FontWeight.w500,
                  color: AppColors.ink400,
                ),
              ),
            ),
          ),
        ]),
      );
    }

    final accentColor = isNow
        ? AppColors.gold600
        : (isLab ? Colors.blue.shade500 : AppColors.gold400);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isNow ? AppColors.gold600.withOpacity(0.08) : AppTheme.adapt(Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isNow ? AppColors.gold400 : const Color(0xFFE6E6EA),
          width: isNow ? 1.4 : 1,
        ),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 92,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              period['label']?.toString() ?? '',
              style: AppTheme.body(
                size: 10.5,
                weight: FontWeight.w700,
                color: isNow ? AppColors.gold600 : AppColors.ink500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              range,
              style: AppTheme.mono(size: 10, color: AppColors.ink400),
            ),
          ]),
        ),
        Container(
          width: 3,
          height: 40,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: accentColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(
                  isLab && labRoom.isNotEmpty ? labRoom : subject,
                  style: AppTheme.body(
                    size: 13,
                    weight: FontWeight.w600,
                    color: AppColors.ink900,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isLab)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'Lab',
                    style: AppTheme.body(
                      size: 9,
                      weight: FontWeight.w700,
                      color: Colors.blue.shade700,
                    ),
                  ),
                ),
              if (isNow)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.gold600,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'NOW',
                    style: AppTheme.body(
                      size: 9,
                      weight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ]),
            if (!isLab && subjectCode.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  subjectCode,
                  style: AppTheme.mono(size: 10, color: AppColors.gold600),
                ),
              ),
            if (isLab && subject.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  subject,
                  style: AppTheme.body(size: 11, color: AppColors.ink500),
                ),
              ),
            if (teacherName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  teacherName,
                  style: AppTheme.body(size: 11, color: AppColors.ink500),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// DUMMY: StudentCertificates, StudentResume, StudentInternships,
//        StudentPlacements, StudentNewsletter (no endpoints)
// ──────────────────────────────────────────────────────────────
class StudentCertificates extends StatelessWidget {
  const StudentCertificates({super.key});
  @override
  Widget build(BuildContext context) {
    final studentId = context.watch<AuthState>().studentId;
    if (studentId == null) return UnlinkedAccountNotice();

    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () => ApiService.getStudentCertificates(studentId),
      builder: (ctx, certs, reload) {
        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageHeader(
                eyebrow: 'Achievements',
                title: 'Certificates',
                description: 'Earned automatically when you score at or above the pass mark.',
              ),
              if (certs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('No certificates yet — pass a unit assessment to earn one.',
                      style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
                ),
              ...certs.map((c) {
                final isUnit = c['unitId'] != null;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: RowCard(
                    title: isUnit
                        ? '${c['unitName'] ?? 'Unit'} — ${c['category']}'
                        : '${c['subjectName'] ?? 'Subject'} — ${c['category']}',
                    subtitle: '${c['subjectName'] ?? ''} · Scored ${c['scorePercentage'] ?? 0}%'
                        '${c['finalized'] == false ? ' · Pending approval' : ''}',
                    useAvatar: false,
                    leadingIcon: Icons.workspace_premium_rounded,
                    trailing: isUnit
                        ? IconButton(
                            icon: Icon(Icons.download_rounded, color: AppTheme.adaptText(AppColors.ink600)),
                            tooltip: 'Download PDF',
                            onPressed: () async {
                              final ok = await launchUrl(
                                Uri.parse(ApiService.certificateUrl(studentId, c)),
                                mode: LaunchMode.externalApplication,
                              );
                              if (!ok && ctx.mounted) toast(ctx, 'Could not open certificate', success: false);
                            },
                          )
                        : null,
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class StudentPlacements extends StatelessWidget {
  const StudentPlacements({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const PageHeader(eyebrow: 'Career', title: 'Placement Details', description: 'Your placement status and offer documents.'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Status', style: AppTheme.body(size: 12.5, color: AppColors.ink500))),
                  const AppBadge('In Process', tone: AppColors.signalAmber),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 10),
              Text('Company', style: AppTheme.body(size: 11, color: AppColors.ink500)),
              Text('Boeing India', style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900)),
              const SizedBox(height: 8),
              Text('Role', style: AppTheme.body(size: 11, color: AppColors.ink500)),
              Text('Structures Engineer', style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900)),
              const SizedBox(height: 8),
              Text('Package', style: AppTheme.body(size: 11, color: AppColors.ink500)),
              Text('₹11.4 LPA', style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900)),
            ],
          ),
        ),
      ],
    );
  }
}

// StudentNewsletter now lives in student_newsletter_screen.dart (real backend data).

// ──────────────────────────────────────────────────────────────
// FIXED: StudentNotifications → real security alerts
// ──────────────────────────────────────────────────────────────
class StudentNotifications extends StatelessWidget {
  const StudentNotifications({super.key});

  @override
  Widget build(BuildContext context) => const UserNotificationsScreen(role: 'student');
}

// ──────────────────────────────────────────────────────────────
// HELPER: toast & UnlinkedAccountNotice
// ──────────────────────────────────────────────────────────────
void toast(BuildContext context, String msg, {bool success = true}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: success ? Colors.green : Colors.red,
      duration: const Duration(seconds: 2),
    ),
  );
}

class UnlinkedAccountNotice extends StatelessWidget {
  const UnlinkedAccountNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.person_off_rounded, size: 48, color: AppTheme.adaptText(AppColors.ink400)),
          const SizedBox(height: 12),
          Text(
            'Student record not linked',
            style: AppTheme.display(size: 16),
          ),
          const SizedBox(height: 6),
          Text(
            'Please contact your college admin.',
            style: AppTheme.body(size: 12, color: AppColors.ink500),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Opens a stream URL (token in query string) in the device viewer.
// ──────────────────────────────────────────────────────────────
Future<void> openStreamUrl(BuildContext context, String url) async {
  bool ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) toast(context, 'Could not open this file', success: false);
}

// ──────────────────────────────────────────────────────────────
// Assignment upload (page photos, same endpoint as the web app)
// ──────────────────────────────────────────────────────────────
class _AssignmentUploadSheet extends StatefulWidget {
  final String studentId;
  final String subjectId;
  final String subjectName;
  final bool isRedo;
  const _AssignmentUploadSheet({
    required this.studentId,
    required this.subjectId,
    required this.subjectName,
    required this.isRedo,
  });

  @override
  State<_AssignmentUploadSheet> createState() => _AssignmentUploadSheetState();
}

class _AssignmentUploadSheetState extends State<_AssignmentUploadSheet> {
  final _picker = ImagePicker();
  final List<XFile> _pages = [];
  bool _busy = false;

  Future<void> _fromGallery() async {
    final picked = await _picker.pickMultiImage(imageQuality: 85);
    if (picked.isNotEmpty) setState(() => _pages.addAll(picked));
  }

  Future<void> _fromCamera() async {
    final shot = await _picker.pickImage(source: ImageSource.camera, imageQuality: 85);
    if (shot != null) setState(() => _pages.add(shot));
  }

  Future<void> _submit() async {
    if (_pages.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await ApiService.uploadStudentAssignment(
        studentId: widget.studentId,
        subjectId: widget.subjectId,
        pages: _pages,
      );
      if (!mounted) return;
      toast(context, 'Assignment uploaded — sent for review.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, e.toString(), success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.isRedo ? 'Upload a corrected copy' : 'Upload assignment',
              style: AppTheme.display(size: 16)),
          const SizedBox(height: 4),
          Text('${widget.subjectName} — add photos of your handwritten pages, in order.',
              style: AppTheme.body(size: 12, color: AppColors.ink500)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _fromCamera,
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Camera'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _fromGallery,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Gallery'),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          if (_pages.isEmpty)
            Text('No pages added yet.', style: AppTheme.body(size: 12, color: AppColors.ink500))
          else
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _pages.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => Chip(
                  label: Text('Page ${i + 1}'),
                  onDeleted: _busy ? null : () => setState(() => _pages.removeAt(i)),
                ),
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: (_pages.isEmpty || _busy) ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text('Submit ${_pages.length} page${_pages.length == 1 ? '' : 's'}'),
            ),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Manuals (student + teacher) — same /api/manuals list as the web app
// ──────────────────────────────────────────────────────────────
class ManualsScreen extends StatelessWidget {
  const ManualsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () => ApiService.getManuals(),
      builder: (ctx, manuals, reload) {
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Learning',
          title: 'Manuals',
          description: 'Reference manuals and guides. Tap to open.',
          items: manuals,
          searchKey: (m) => '${m['name'] ?? ''}',
          emptyIcon: Icons.menu_book_outlined,
          itemBuilder: (ctx2, m) {
            final type = '${m['type'] ?? ''}';
            final desc = '${m['description'] ?? ''}';
            return RowCard(
              title: '${m['name'] ?? 'Manual'}',
              subtitle: [type, desc].where((x) => x.isNotEmpty).join(' · '),
              useAvatar: false,
              leadingIcon: type == 'Video' ? Icons.play_circle_outline : Icons.picture_as_pdf_outlined,
              trailing: Icon(Icons.remove_red_eye_outlined, color: AppTheme.adaptText(AppColors.ink400)),
              onTap: () => openProtectedContent(
                ctx2,
                title: '${m['name'] ?? 'Manual'}',
                isVideo: type == 'Video',
                url: ApiService.manualStreamUrl('${m['_id']}'),
              ),
            );
          },
        );
      },
    );
  }
}