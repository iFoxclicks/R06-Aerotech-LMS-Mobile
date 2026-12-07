import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../../services/api_client.dart';
import '../../services/api_constants.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/row_card.dart';
import '../../widgets/student/flutter__async_screen.dart';

// =========================================================================
// MASTER – CURRICULUM: Course Builder + Question Bank & Assessments
// Mirrors the web pages /master/course-builder and
// /master/question-bank-assessments. The acting user is resolved by the
// backend from the login token (requireUser), so no userId is sent.
// =========================================================================

final ApiClient _api = ApiClient();

Map<String, dynamic> _m(dynamic v) => v is Map ? v.map((k, val) => MapEntry(k.toString(), val)) : <String, dynamic>{};
List<Map<String, dynamic>> _l(dynamic v) => (v is List ? v : const []).whereType<Map>().map(_m).toList();
String _s(dynamic v) => v == null ? '' : v.toString();

Future<bool> _confirm(BuildContext context, String title, String message, {String action = 'Delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action, style: const TextStyle(color: AppColors.signalRed)),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Shows a dialog with one text field per label; returns the trimmed values or null if cancelled.
Future<List<String>?> _askFields(BuildContext context, String title, List<String> labels) async {
  final ctrls = labels.map((_) => TextEditingController()).toList();
  final res = await showDialog<List<String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            TextField(
              controller: ctrls[i],
              autofocus: i == 0,
              decoration: InputDecoration(labelText: labels[i]),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, ctrls.map((c) => c.text.trim()).toList()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  return res;
}

// =========================================================================
// COURSE BUILDER
// =========================================================================
const _degreeTypes = [
  'B.Sc', 'B.A', 'B.Com', 'B.E / B.Tech', 'BBA', 'BCA', 'M.Sc', 'M.A', 'MBA', 'M.E / M.Tech', 'Other',
];

class MasterCourseBuilderScreen extends StatelessWidget {
  const MasterCourseBuilderScreen({super.key});

  Future<void> _addCourse(BuildContext context, VoidCallback reload) async {
    final nameCtrl = TextEditingController();
    String degree = _degreeTypes.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('New course'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, autofocus: true, decoration: const InputDecoration(labelText: 'Course name')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: degree,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Degree type'),
                items: _degreeTypes.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                onChanged: (v) => setS(() => degree = v ?? degree),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    try {
      await _api.post('/api/courses', body: {'name': nameCtrl.text.trim(), 'degreeType': degree});
      if (context.mounted) toast(context, 'Course created');
      reload();
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () async => _l(await _api.get('/api/courses')),
      errorMessage: 'Could not load courses right now. Pull down to retry.',
      builder: (ctx, courses, reload) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PageHeader(
              eyebrow: 'Curriculum',
              title: 'Course Builder',
              description: 'Courses, years, semesters, subjects and units.',
              action: AppButton(
                label: 'New Course',
                small: true,
                icon: Icons.add_rounded,
                onPressed: () => _addCourse(ctx, reload),
              ),
            ),
            if (courses.isEmpty)
              const EmptyState(
                icon: Icons.menu_book_outlined,
                title: 'No courses yet',
                subtitle: 'Create a course to start building its curriculum.',
              ),
            ...courses.map((c) {
              final years = _l(c['years']);
              final subjects = years
                  .expand((y) => _l(y['semesters']))
                  .fold<int>(0, (n, s) => n + _l(s['subjects']).length);
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: RowCard(
                  title: _s(c['name']),
                  subtitle: '${_s(c['degreeType'])} · ${years.length} yr · $subjects subjects',
                  useAvatar: false,
                  leadingIcon: Icons.menu_book_rounded,
                  trailing: Icon(Icons.chevron_right_rounded, color: AppTheme.adaptText(AppColors.ink400)),
                  onTap: () async {
                    await Navigator.of(ctx).push(MaterialPageRoute(
                      builder: (_) => _CourseDetailScreen(courseId: _s(c['_id'])),
                    ));
                    reload();
                  },
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class _CourseDetailScreen extends StatelessWidget {
  final String courseId;
  const _CourseDetailScreen({required this.courseId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Course')),
      body: SafeArea(
        child: AsyncScreen<Map<String, dynamic>>(
          loader: () async => _m(await _api.get('/api/courses/$courseId')),
          errorMessage: 'Could not load this course right now. Pull down to retry.',
          builder: (ctx, course, reload) => _CourseDetailBody(course: course, reload: reload),
        ),
      ),
    );
  }
}

class _CourseDetailBody extends StatelessWidget {
  final Map<String, dynamic> course;
  final VoidCallback reload;
  const _CourseDetailBody({required this.course, required this.reload});

  Future<void> _run(BuildContext context, Future<dynamic> Function() op, String done) async {
    try {
      await op();
      if (context.mounted) toast(context, done);
      reload();
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cid = _s(course['_id']);
    final years = _l(course['years']);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PageHeader(
          eyebrow: _s(course['degreeType']),
          title: _s(course['name']),
          description: '${years.length} of ${_s(course['totalYears'])} years configured',
          action: AppButton(
            label: 'Add Year',
            small: true,
            icon: Icons.add_rounded,
            onPressed: () => _run(context, () => _api.post('/api/courses/$cid/years', body: {}), 'Year added'),
          ),
        ),
        ...years.map((y) {
          final yid = _s(y['_id']);
          return Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: ExpansionTile(
              title: Text(_s(y['label']), style: AppTheme.display(size: 14)),
              subtitle: Text('${_l(y['semesters']).length} semesters'),
              trailing: PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                onSelected: (_) async {
                  if (await _confirm(context, 'Delete ${_s(y['label'])}?', 'This removes the year with all its subjects and units.')) {
                    if (context.mounted) {
                      _run(context, () => _api.delete('/api/courses/$cid/years/$yid'), 'Year deleted');
                    }
                  }
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 'del', child: Text('Delete year'))],
              ),
              children: _l(y['semesters']).map((sem) => _semesterBlock(context, cid, sem)).toList(),
            ),
          );
        }),
      ],
    );
  }

  Widget _semesterBlock(BuildContext context, String cid, Map<String, dynamic> sem) {
    final semId = _s(sem['_id']);
    final subjects = _l(sem['subjects']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(_s(sem['label']), style: AppTheme.body(size: 13, weight: FontWeight.w700))),
              TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Subject'),
                onPressed: () async {
                  final v = await _askFields(context, 'Add subject', ['Subject code', 'Subject name']);
                  if (v == null || v[0].isEmpty || v[1].isEmpty || !context.mounted) return;
                  _run(context, () => _api.post('/api/courses/$cid/semesters/$semId/subjects', body: {'code': v[0], 'name': v[1]}),
                      'Subject added');
                },
              ),
            ],
          ),
          if (subjects.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('No subjects yet.', style: AppTheme.body(size: 12, color: AppColors.ink500)),
            ),
          ...subjects.map((sub) => _subjectTile(context, cid, semId, sub)),
        ],
      ),
    );
  }

  Widget _subjectTile(BuildContext context, String cid, String semId, Map<String, dynamic> sub) {
    final sid = _s(sub['_id']);
    final units = _l(sub['units']);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.ink500.withOpacity(0.15)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        title: Text('${_s(sub['code'])} · ${_s(sub['name'])}', style: AppTheme.body(size: 13, weight: FontWeight.w600)),
        subtitle: Text('${units.length} units'),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, size: 20),
          onSelected: (v) async {
            if (v == 'edit') {
              final r = await _askFields(context, 'Edit subject', ['Subject code', 'Subject name']);
              if (r == null || r[0].isEmpty || r[1].isEmpty || !context.mounted) return;
              _run(context, () => _api.patch('/api/courses/$cid/semesters/$semId/subjects/$sid', body: {'code': r[0], 'name': r[1]}),
                  'Subject updated');
            } else if (await _confirm(context, 'Delete subject?', 'This removes ${_s(sub['name'])} and all its units.')) {
              if (context.mounted) {
                _run(context, () => _api.delete('/api/courses/$cid/semesters/$semId/subjects/$sid'), 'Subject deleted');
              }
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit subject')),
            PopupMenuItem(value: 'del', child: Text('Delete subject')),
          ],
        ),
        children: [
          ...units.map((u) {
            final uid = _s(u['_id']);
            final mats = _l(u['materials']).length;
            final qb = _l(u['questionBank']).length;
            return ListTile(
              dense: true,
              leading: const Icon(Icons.layers_rounded, size: 18),
              title: Text(_s(u['name'])),
              subtitle: Text('$mats materials · $qb question-bank files'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.signalRed),
                onPressed: () async {
                  if (await _confirm(context, 'Delete unit?', 'This removes ${_s(u['name'])} with its materials and question bank.')) {
                    if (context.mounted) {
                      _run(context, () => _api.delete('/api/courses/$cid/subjects/$sid/units/$uid'), 'Unit deleted');
                    }
                  }
                },
              ),
            );
          }),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add unit'),
              onPressed: () async {
                final v = await _askFields(context, 'Add unit', ['Unit name']);
                if (v == null || v[0].isEmpty || !context.mounted) return;
                _run(context, () => _api.post('/api/courses/$cid/subjects/$sid/units', body: {'name': v[0], 'materials': []}), 'Unit added');
              },
            ),
          ),
        ],
      ),
    );
  }
}

// =========================================================================
// QUESTION BANK & ASSESSMENTS  (master only — acting user from auth token)
// =========================================================================
const _finalId = '__final__';

const _levelMeta = {
  'course': 'Course',
  'year': 'Year',
  'sem': 'Semester',
  'subject': 'Subject',
  'unit': 'Unit',
};

String _formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _Selection {
  final String? courseId, yearId, semId, subjectId, unitId;
  const _Selection({
    this.courseId,
    this.yearId,
    this.semId,
    this.subjectId,
    this.unitId,
  });
  bool get isFinal => unitId == _finalId;
}

class _Crumb {
  final String key;
  final String label;
  const _Crumb(this.key, this.label);
}

class _PickedFile {
  final String path;
  final String name;
  final int size;
  final String type; // 'PDF' | 'Document'
  final String kind; // 'With Answers' | 'Questions Only'
  const _PickedFile({
    required this.path,
    required this.name,
    required this.size,
    required this.type,
    required this.kind,
  });
  _PickedFile renamed(String newName) =>
      _PickedFile(path: path, name: newName, size: size, type: type, kind: kind);
}

// =========================================================================

class MasterQuestionBankScreen extends StatelessWidget {
  const MasterQuestionBankScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () async => _l(await _api.get('/api/courses')),
      errorMessage: 'Could not load courses right now. Pull down to retry.',
      builder: (ctx, courses, reload) =>
          _QuestionBankBody(courses: courses, reload: reload),
    );
  }
}

class _QuestionBankBody extends StatefulWidget {
  final List<Map<String, dynamic>> courses;
  final VoidCallback reload;
  const _QuestionBankBody({required this.courses, required this.reload});

  @override
  State<_QuestionBankBody> createState() => _QuestionBankBodyState();
}

class _QuestionBankBodyState extends State<_QuestionBankBody> {
  _Selection _sel = const _Selection();
  List<Map<String, dynamic>> _assessments = [];
  bool _loadingAssessments = false;

  Map<String, dynamic>? _find(List<Map<String, dynamic>> items, String? id) {
    for (final i in items) {
      if (_s(i['_id']) == id) return i;
    }
    return null;
  }

  Map<String, dynamic>? get _course => _find(widget.courses, _sel.courseId);
  List<Map<String, dynamic>> get _years => _l(_course?['years']);
  Map<String, dynamic>? get _year => _find(_years, _sel.yearId);
  List<Map<String, dynamic>> get _sems => _l(_year?['semesters']);
  Map<String, dynamic>? get _sem => _find(_sems, _sel.semId);
  List<Map<String, dynamic>> get _subjects => _l(_sem?['subjects']);
  Map<String, dynamic>? get _subject => _find(_subjects, _sel.subjectId);
  List<Map<String, dynamic>> get _units => _l(_subject?['units']);
  Map<String, dynamic>? get _unit =>
      _sel.unitId == _finalId ? null : _find(_units, _sel.unitId);

  Map<String, dynamic>? get _existingAssessment =>
      _assessments.isNotEmpty ? _assessments.first : null;

  void _onSelectionChanged(_Selection s) {
    setState(() {
      _sel = s;
      _assessments = [];
    });
    _loadAssessments();
  }

  Future<void> _loadAssessments() async {
    if (_sel.subjectId == null || _sel.unitId == null) {
      if (mounted) setState(() => _loadingAssessments = false);
      return;
    }
    final isFinal = _sel.unitId == _finalId;
    setState(() => _loadingAssessments = true);
    try {
      final data = _l(await _api.get('/api/assessments', queryParams: {
        'subjectId': _sel.subjectId!,
        if (!isFinal) 'unitId': _sel.unitId!,
        'type': isFinal ? 'Final' : 'Unit',
      }));
      if (mounted) {
        setState(() {
          _assessments = data;
          _loadingAssessments = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingAssessments = false);
    }
  }

  // ── Question bank: add / delete / view ────────────────────────────────

  Future<void> _addQuestionBankFiles(List<_PickedFile> files) async {
    if (_sel.courseId == null || _sel.unitId == null || files.isEmpty) return;
    try {
      // Multipart with parallel arrays:
      //   items = [{type, kind, name, size}, ...]  (JSON, same order as files)
      //   files = [<raw file 0>, <raw file 1>, ...]
      final uri = Uri.parse(
        '${ApiConstants.baseUrl}/api/courses/${_sel.courseId}/units/${_sel.unitId}/question-bank',
      );
      final req = http.MultipartRequest('POST', uri);
      final token = _api.token;
      if (token != null) req.headers['Authorization'] = 'Bearer $token';

      req.fields['items'] = jsonEncode(files
          .map((f) => {
                'type': f.type,
                'kind': f.kind,
                'name': f.name,
                'size': _formatFileSize(f.size),
              })
          .toList());

      for (final f in files) {
        req.files.add(await http.MultipartFile.fromPath('files', f.path,
            filename: f.name));
      }
      final streamed = await req.send().timeout(const Duration(minutes: 5));
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw 'Upload failed (${res.statusCode})';
      }
      if (mounted) {
        toast(context,
            'Added ${files.length} file${files.length == 1 ? '' : 's'}');
      }
      widget.reload();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  Future<void> _deleteQuestionBank(String itemId, String name) async {
    if (_sel.courseId == null || _sel.unitId == null) return;
    final ok = await _confirm(
      context,
      'Delete $name?',
      'This will permanently remove this question bank file. This cannot be undone.',
    );
    if (!ok || !mounted) return;
    try {
      await _api.delete(
        '/api/courses/${_sel.courseId}/units/${_sel.unitId}/question-bank/$itemId',
      );
      if (mounted) toast(context, 'Deleted');
      widget.reload();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  Future<void> _viewQuestionBank(String itemId) async {
    if (_sel.courseId == null || _sel.unitId == null) return;
    final token = _api.token;
    if (token == null) {
      if (mounted) toast(context, 'Not signed in', success: false);
      return;
    }
    final url = Uri.parse(
      '${ApiConstants.baseUrl}/api/courses/${_sel.courseId}/units/${_sel.unitId}/question-bank/$itemId/stream?token=${Uri.encodeComponent(token)}',
    );
    final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      toast(context, 'Could not open file', success: false);
    }
  }

  // ── Generate questions / answers ──────────────────────────────────────

  Future<void> _generateQuestionsFromFile(
      Map<String, dynamic> item, Map<String, dynamic> assessment) async {
    final existing = ((assessment['questions'] as List?) ?? const []).length;
    if (existing > 0) {
      final ok = await _confirm(
        context,
        'Replace existing questions?',
        'This assessment already has $existing question${existing == 1 ? '' : 's'}. Generating from the file will replace them.',
        action: 'Replace',
      );
      if (!ok || !mounted) return;
    }
    try {
      await _api.post(
        '/api/assessments/${_s(assessment['_id'])}/generate-from-file',
        body: {
          'courseId': _sel.courseId,
          'unitId': _sel.unitId,
          'itemId': _s(item['_id']),
        },
      );
      if (mounted) toast(context, 'Questions generated');
      _loadAssessments();
      widget.reload();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  Future<void> _generateAnswers(Map<String, dynamic> assessment) async {
    final qs = _l(assessment['questions'])
        .where((q) => _s(q['type']) == 'Written' || _s(q['type']) == 'OpenBook')
        .toList();
    if (qs.isEmpty) {
      if (mounted) toast(context, 'No written questions to fill answers for');
      return;
    }
    final ok = await _confirm(
      context,
      'Generate answers?',
      'Model answers will be generated for ${qs.length} written question${qs.length == 1 ? '' : 's'} using this unit\'s materials.',
      action: 'Generate',
    );
    if (!ok || !mounted) return;
    try {
      await _api.post(
        '/api/assessments/${_s(assessment['_id'])}/generate-answers',
        body: {'questionIds': qs.map((q) => _s(q['_id'])).toList()},
      );
      if (mounted) toast(context, 'Answers generated');
      _loadAssessments();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  // ── Assessment: create / publish / overrides / paper ──────────────────

  Future<void> _setupAssessment({bool isFinal = false}) async {
    final course = _course;
    final year = _year;
    final sem = _sem;
    final subject = _subject;
    final unit = _unit;
    if (course == null ||
        year == null ||
        sem == null ||
        subject == null ||
        (!isFinal && unit == null)) {
      return;
    }
    final ok = await _confirm(
      context,
      isFinal ? 'Set up final assessment?' : 'Set up this assessment?',
      isFinal
          ? 'A subject-wide final assessment will be created with the default settings: 80% to pass, unlimited attempts. You can override these later per college or batch.'
          : 'It will be created with the default settings: 80% to pass, unlimited attempts, no time limit. You can override these later per college or batch.',
      action: 'Set Up',
    );
    if (!ok || !mounted) return;

    final yearNumber = _years.indexWhere((y) => _s(y['_id']) == _sel.yearId) + 1;
    final semesterNumber =
        _sems.indexWhere((s) => _s(s['_id']) == _sel.semId) + 1;
    try {
      await _api.post('/api/assessments', body: {
        'type': isFinal ? 'Final' : 'Unit',
        'courseId': _s(course['_id']),
        'yearNumber': yearNumber,
        'semesterNumber': semesterNumber,
        'subjectId': _s(subject['_id']),
        if (!isFinal) 'unitId': _s(unit!['_id']),
        'title': isFinal
            ? '${_s(subject['name'])} — Final Assessment'
            : '${_s(subject['name'])} — Unit Assessment',
        'passPercentage': 80,
        'maxAttempts': null,
      });
      if (mounted) {
        toast(context,
            isFinal ? 'Final assessment created' : 'Assessment created');
      }
      _loadAssessments();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
      _loadAssessments();
    }
  }

  Future<void> _publish(Map<String, dynamic> assessment) async {
    try {
      await _api.patch(
        '/api/assessments/${_s(assessment['_id'])}',
        body: {'status': 'Published'},
      );
      if (mounted) toast(context, 'Published — students can now attempt it.');
      _loadAssessments();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  void _openOverrides(Map<String, dynamic> a) {
    toast(
      context,
      'Overrides: use the web portal → /master/question-bank-assessments/assessments/${_s(a['_id'])}/overrides',
    );
  }

  void _openQuestionPaper(Map<String, dynamic> a) {
    toast(context, 'Question paper builder is available on the web portal.');
  }

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final course = _course;
    final subject = _subject;
    final unit = _unit;
    final finalSelected = _sel.isFinal && subject != null;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageHeader(
          eyebrow: 'Curriculum',
          title: 'Question Bank & Assessments',
          description:
              'Attach question bank files, set up unit assessments, and configure the subject\'s final assessment.',
        ),
        _CurriculumPicker(
          courses: widget.courses,
          selection: _sel,
          onChange: _onSelectionChanged,
        ),
        if (finalSelected)
          _finalAssessmentSection(subject)
        else if (unit == null)
          _emptyHint()
        else
          _unitSection(course!, unit),
      ],
    );
  }

  Widget _emptyHint() {
    final msg = widget.courses.isEmpty
        ? 'Create a course in Course Builder first.'
        : 'Select a course, year, semester, subject and unit above to continue.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.layers_outlined, size: 22, color: AppColors.ink400),
              const SizedBox(height: 8),
              Text(msg,
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 12, color: AppColors.ink500)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _unitSection(Map<String, dynamic> course, Map<String, dynamic> unit) {
    final files = _l(unit['questionBank']);
    final assessment = _existingAssessment;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.iconNavy,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.menu_book_rounded,
                        size: 16, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _trailLabel(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(size: 11, color: AppColors.ink400),
                        ),
                        Text(_s(unit['name']),
                            style: AppTheme.display(size: 16)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _questionBankBlock(files, assessment),
              const SizedBox(height: 12),
              _assessmentPanel(assessment, isFinal: false),
            ],
          ),
        ),
      ),
    );
  }

  String _trailLabel() {
    final parts = <String>[];
    if (_course != null) {
      parts.add('${_s(_course!['degreeType'])} — ${_s(_course!['name'])}');
    }
    if (_year != null) parts.add(_s(_year!['label']));
    if (_sem != null) parts.add(_s(_sem!['label']));
    if (_subject != null) parts.add(_s(_subject!['name']));
    if (_unit != null) parts.add(_s(_unit!['name']));
    return parts.join(' / ');
  }

  Widget _questionBankBlock(
    List<Map<String, dynamic>> files,
    Map<String, dynamic>? assessment,
  ) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.ink500.withOpacity(0.12)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Colors.purple.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(Icons.help_outline_rounded,
                    size: 13, color: Colors.purple.shade600),
              ),
              const SizedBox(width: 8),
              Text('Question Bank',
                  style: AppTheme.body(size: 13, weight: FontWeight.w600)),
              if (files.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text('(${files.length})',
                      style: AppTheme.body(
                          size: 11, color: AppColors.ink400)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (files.isNotEmpty)
            ...files.map((f) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _QuestionBankFileTile(
                        item: f,
                        onView: () => _viewQuestionBank(_s(f['_id'])),
                        onDelete: () =>
                            _deleteQuestionBank(_s(f['_id']), _s(f['name'])),
                      ),
                      if (assessment != null &&
                          (_s(f['type']) == 'PDF' ||
                              _s(f['type']) == 'Document'))
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  _generateQuestionsFromFile(f, assessment),
                              icon: const Icon(Icons.auto_awesome_rounded,
                                  size: 14),
                              label: const Text(
                                  'Generate questions from this file'),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                textStyle: AppTheme.body(
                                    size: 11, weight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                )),
          if (assessment != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton.icon(
                onPressed: () => _generateAnswers(assessment),
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('Generate answers from materials'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  textStyle: AppTheme.body(size: 11, weight: FontWeight.w600),
                ),
              ),
            ),
          _AddQuestionBankPanel(onUpload: _addQuestionBankFiles),
        ],
      ),
    );
  }

  Widget _assessmentPanel(Map<String, dynamic>? assessment,
      {required bool isFinal}) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.ink500.withOpacity(0.12)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(Icons.assignment_turned_in_rounded,
                    size: 13, color: Colors.green.shade600),
              ),
              const SizedBox(width: 8),
              Text(isFinal ? 'Final Assessment' : 'Unit Assessment',
                  style: AppTheme.body(size: 13, weight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 10),
          if (_loadingAssessments)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Center(
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else if (assessment == null)
            Row(
              children: [
                Expanded(
                  child: Text('No assessment set up yet',
                      style: AppTheme.body(
                          size: 12, color: AppColors.ink500)),
                ),
                AppButton(
                  label: 'Set Up Assessment',
                  small: true,
                  icon: Icons.add_rounded,
                  onPressed: () => _setupAssessment(isFinal: isFinal),
                ),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Assessment configured — using default settings (${_s(assessment['passPercentage'])}% to pass)',
                  style: AppTheme.body(size: 12, color: AppColors.ink500),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_s(assessment['status']) == 'Draft')
                      AppButton(
                        label: 'Publish Assessment',
                        small: true,
                        onPressed: () => _publish(assessment),
                      ),
                    OutlinedButton(
                      onPressed: () => _openQuestionPaper(assessment),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        textStyle: AppTheme.body(
                            size: 12, weight: FontWeight.w600),
                      ),
                      child: const Text('Question Paper'),
                    ),
                    OutlinedButton(
                      onPressed: () => _openOverrides(assessment),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        textStyle: AppTheme.body(
                            size: 12, weight: FontWeight.w600),
                      ),
                      child: const Text('Manage Overrides'),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _finalAssessmentSection(Map<String, dynamic> subject) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.emoji_events_rounded,
                      size: 18, color: Colors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Final Assessment — ${_s(subject['name'])}',
                      style: AppTheme.display(size: 14),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _assessmentPanel(_existingAssessment, isFinal: true),
            ],
          ),
        ),
      ),
    );
  }
}

// =========================================================================
// Picker
// =========================================================================

class _CurriculumPicker extends StatefulWidget {
  final List<Map<String, dynamic>> courses;
  final _Selection selection;
  final ValueChanged<_Selection> onChange;
  const _CurriculumPicker({
    required this.courses,
    required this.selection,
    required this.onChange,
  });

  @override
  State<_CurriculumPicker> createState() => _CurriculumPickerState();
}

class _CurriculumPickerState extends State<_CurriculumPicker> {
  String? _openOverride;

  Map<String, dynamic>? _find(List<Map<String, dynamic>> items, String? id) {
    for (final i in items) {
      if (_s(i['_id']) == id) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final sel = widget.selection;
    final course = _find(widget.courses, sel.courseId);
    final years = _l(course?['years']);
    final year = _find(years, sel.yearId);
    final sems = _l(year?['semesters']);
    final sem = _find(sems, sel.semId);
    final subjects = _l(sem?['subjects']);
    final subject = _find(subjects, sel.subjectId);
    final units = _l(subject?['units']);
    final unit = sel.unitId == _finalId ? null : _find(units, sel.unitId);
    final finalSelected = sel.unitId == _finalId && subject != null;

    final naturalOpen = course == null
        ? 'course'
        : year == null
            ? 'year'
            : sem == null
                ? 'sem'
                : subject == null
                    ? 'subject'
                    : 'unit';
    final openLevel = _openOverride ?? naturalOpen;

    final crumbs = <_Crumb>[];
    if (course != null) {
      crumbs.add(_Crumb(
          'course', '${_s(course['degreeType'])} — ${_s(course['name'])}'));
    }
    if (year != null) crumbs.add(_Crumb('year', _s(year['label'])));
    if (sem != null) crumbs.add(_Crumb('sem', _s(sem['label'])));
    if (subject != null) {
      crumbs.add(_Crumb(
          'subject', '${_s(subject['code'])} — ${_s(subject['name'])}'));
    }
    if (finalSelected) {
      crumbs.add(const _Crumb('unit', 'Final Assessment'));
    } else if (unit != null) {
      crumbs.add(_Crumb('unit', _s(unit['name'])));
    }

    List<Map<String, dynamic>> items;
    String? activeId;
    String emptyLabel;
    ValueChanged<String> onSelect;

    switch (openLevel) {
      case 'course':
        items = widget.courses;
        activeId = sel.courseId;
        emptyLabel = 'No courses yet. Add one in Course Builder.';
        onSelect = (id) {
          final c = _find(widget.courses, id);
          final ys = _l(c?['years']);
          final y = ys.isNotEmpty ? ys.first : null;
          final ss = _l(y?['semesters']);
          final s = ss.isNotEmpty ? ss.first : null;
          widget.onChange(_Selection(
            courseId: id,
            yearId: y == null ? null : _s(y['_id']),
            semId: s == null ? null : _s(s['_id']),
          ));
          setState(() => _openOverride = null);
        };
        break;
      case 'year':
        items = years;
        activeId = sel.yearId;
        emptyLabel = 'No years yet for this course.';
        onSelect = (id) {
          final y = _find(years, id);
          final ss = _l(y?['semesters']);
          final s = ss.isNotEmpty ? ss.first : null;
          widget.onChange(_Selection(
            courseId: sel.courseId,
            yearId: id,
            semId: s == null ? null : _s(s['_id']),
          ));
          setState(() => _openOverride = null);
        };
        break;
      case 'sem':
        items = sems;
        activeId = sel.semId;
        emptyLabel = 'No semesters yet for this year.';
        onSelect = (id) {
          widget.onChange(_Selection(
            courseId: sel.courseId,
            yearId: sel.yearId,
            semId: id,
          ));
          setState(() => _openOverride = null);
        };
        break;
      case 'subject':
        items = subjects;
        activeId = sel.subjectId;
        emptyLabel = 'No subjects yet in this semester.';
        onSelect = (id) {
          final s = _find(subjects, id);
          final us = _l(s?['units']);
          widget.onChange(_Selection(
            courseId: sel.courseId,
            yearId: sel.yearId,
            semId: sel.semId,
            subjectId: id,
            unitId: us.isEmpty ? null : _s(us.first['_id']),
          ));
          setState(() => _openOverride = null);
        };
        break;
      default:
        items = [
          ...units,
          if (subject != null) {'_id': _finalId, 'name': 'Final Assessment'},
        ];
        activeId = sel.unitId;
        emptyLabel = 'No units yet in this subject.';
        onSelect = (id) {
          widget.onChange(_Selection(
            courseId: sel.courseId,
            yearId: sel.yearId,
            semId: sel.semId,
            subjectId: sel.subjectId,
            unitId: id,
          ));
          setState(() => _openOverride = null);
        };
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (crumbs.isNotEmpty) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < crumbs.length; i++) ...[
                        if (i > 0)
                          Icon(Icons.chevron_right_rounded,
                              size: 14, color: AppColors.ink400),
                        _TrailCrumb(
                          label: crumbs[i].label,
                          isLast: crumbs[i].key == openLevel,
                          onTap: () => setState(
                              () => _openOverride = crumbs[i].key),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Choose ${_levelMeta[openLevel]}',
                style: AppTheme.body(
                    size: 11,
                    weight: FontWeight.w600,
                    color: AppColors.ink500),
              ),
              const SizedBox(height: 8),
              if (items.isEmpty)
                Text(emptyLabel,
                    style: AppTheme.body(size: 12, color: AppColors.ink500))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: items.map((e) {
                    final id = _s(e['_id']);
                    final isFinal = id == _finalId;
                    final isActive = id == activeId;
                    final label = isFinal ? 'Final Assessment' : _s(e['name']);
                    return _ChoiceChip(
                      label: label,
                      isFinal: isFinal,
                      active: isActive,
                      onTap: () => onSelect(id),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrailCrumb extends StatelessWidget {
  final String label;
  final bool isLast;
  final VoidCallback onTap;
  const _TrailCrumb({
    required this.label,
    required this.isLast,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.body(
            size: 12,
            weight: FontWeight.w500,
            color: isLast ? AppColors.ink900 : AppColors.ink500,
          ),
        ),
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool isFinal;
  final bool active;
  final VoidCallback onTap;
  const _ChoiceChip({
    required this.label,
    required this.isFinal,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? AppColors.iconNavy
        : isFinal
            ? const Color(0xFFFFF8E1)
            : Colors.white;
    final fg = active
        ? Colors.white
        : isFinal
            ? const Color(0xFFB45309)
            : AppColors.ink700;
    final border = active
        ? AppColors.iconNavy
        : isFinal
            ? const Color(0xFFFBBF24)
            : AppColors.ink500.withOpacity(0.2);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isFinal) ...[
              Icon(Icons.emoji_events_rounded,
                  size: 13,
                  color: active ? Colors.white : const Color(0xFFB45309)),
              const SizedBox(width: 4),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(
                    size: 12, weight: FontWeight.w500, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// Question bank file tile
// =========================================================================

class _QuestionBankFileTile extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onView;
  final VoidCallback onDelete;
  const _QuestionBankFileTile({
    required this.item,
    required this.onView,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final withAnswers = _s(item['kind']) == 'With Answers';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onView,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.ink500.withOpacity(0.15)),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.purple.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  _s(item['type']) == 'PDF'
                      ? Icons.picture_as_pdf_rounded
                      : Icons.description_rounded,
                  size: 20,
                  color: Colors.purple.shade600,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _s(item['name']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 12, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: withAnswers
                                ? Colors.green.shade50
                                : Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                withAnswers
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.help_outline_rounded,
                                size: 10,
                                color: withAnswers
                                    ? Colors.green.shade700
                                    : Colors.amber.shade800,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                _s(item['kind']),
                                style: AppTheme.body(
                                  size: 9,
                                  weight: FontWeight.w500,
                                  color: withAnswers
                                      ? Colors.green.shade700
                                      : Colors.amber.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_s(item['size']).isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(_s(item['size']),
                              style: AppTheme.body(
                                  size: 10, color: AppColors.ink400)),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded,
                    size: 20, color: AppColors.signalRed),
                tooltip: 'Delete',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =========================================================================
// Add question bank files panel
// =========================================================================

class _AddQuestionBankPanel extends StatefulWidget {
  final Future<void> Function(List<_PickedFile>) onUpload;
  const _AddQuestionBankPanel({required this.onUpload});

  @override
  State<_AddQuestionBankPanel> createState() => _AddQuestionBankPanelState();
}

class _AddQuestionBankPanelState extends State<_AddQuestionBankPanel> {
  bool _expanded = false;
  String _type = 'PDF';
  String _kind = 'With Answers';
  final List<_PickedFile> _pending = [];
  bool _uploading = false;

  Future<void> _pickFiles() async {
    final exts = _type == 'PDF' ? ['pdf'] : ['doc', 'docx', 'txt', 'rtf'];
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: exts,
      withData: false,
    );
    if (result == null) return;
    for (final f in result.files) {
      if (f.path == null) continue;
      setState(() {
        _pending.add(_PickedFile(
          path: f.path!,
          name: f.name,
          size: f.size,
          type: _type,
          kind: _kind,
        ));
      });
    }
  }

  Future<void> _rename(int index) async {
    final ctrl = TextEditingController(text: _pending[index].name);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename file'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Display name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (res != null && res.isNotEmpty) {
      setState(() => _pending[index] = _pending[index].renamed(res));
    }
  }

  Future<void> _submit() async {
    if (_pending.isEmpty) return;
    setState(() => _uploading = true);
    try {
      await widget.onUpload(List.of(_pending));
      if (!mounted) return;
      setState(() {
        _pending.clear();
        _expanded = false;
      });
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return OutlinedButton.icon(
        onPressed: () => setState(() => _expanded = true),
        icon: const Icon(Icons.add_rounded, size: 16),
        label: const Text('Add question bank files'),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          textStyle: AppTheme.body(size: 12, weight: FontWeight.w600),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: Colors.purple.shade50.withOpacity(0.4),
        border: Border.all(color: Colors.purple.shade200),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Add question bank files',
                    style: AppTheme.body(size: 12, weight: FontWeight.w600)),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _expanded = false;
                  _pending.clear();
                }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _type,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'File type',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'PDF', child: Text('PDF')),
                    DropdownMenuItem(
                        value: 'Document', child: Text('Document')),
                  ],
                  onChanged: (v) => setState(() => _type = v ?? 'PDF'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _kind,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Answer kind',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'With Answers', child: Text('With Answers')),
                    DropdownMenuItem(
                        value: 'Questions Only', child: Text('Questions Only')),
                  ],
                  onChanged: (v) =>
                      setState(() => _kind = v ?? 'With Answers'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _pickFiles,
            icon: const Icon(Icons.upload_file_rounded, size: 16),
            label: Text(_type == 'PDF'
                ? 'Choose PDF file(s)'
                : 'Choose doc / docx / txt'),
          ),
          if (_pending.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...List.generate(_pending.length, (i) {
              final pf = _pending[i];
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border:
                      Border.all(color: AppColors.ink500.withOpacity(0.15)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _rename(i),
                        child: Text(
                          pf.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(
                              size: 12, weight: FontWeight.w500),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(_formatFileSize(pf.size),
                        style: AppTheme.body(
                            size: 11, color: AppColors.ink400)),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _pending.removeAt(i)),
                      icon: const Icon(Icons.close_rounded, size: 16),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 8),
            AppButton(
              label: _uploading ? 'Uploading…' : 'Upload (${_pending.length})',
              small: true,
              icon: Icons.upload_rounded,
              onPressed: _uploading ? null : _submit,
            ),
          ],
        ],
      ),
    );
  }
}