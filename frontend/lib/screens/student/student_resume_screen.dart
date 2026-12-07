import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'resume_pdf.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Resume Builder — mirrors the web page: loads GET /students/:id/resume and
/// saves every create / edit / delete straight back with PATCH (partial update).
class StudentResume extends StatefulWidget {
  const StudentResume({super.key});
  @override
  State<StudentResume> createState() => _StudentResumeState();
}

class _StudentResumeState extends State<StudentResume> {
  static const _templates = {
    'minimal-ats': 'Minimal ATS',
    'classic-professional': 'Classic Professional',
    'modern-sidebar': 'Modern Sidebar',
    'technical-focus': 'Technical Focus',
    'executive': 'Executive',
    'two-column': 'Two Column',
    'timeline': 'Timeline',
    'header-band': 'Header Band',
    'elegant-centered': 'Elegant Centered',
    'compact-grid': 'Compact Grid',
  };
  static const _sectionTypes = [
    'experience', 'projects', 'certifications', 'achievements', 'languages', 'custom'
  ];

  Map<String, dynamic>? resume;
  String? error;
  bool loading = true;
  bool saving = false;

  String get _studentId => context.read<AuthState>().studentId ?? '';
  String get _userId {
    final u = context.read<AuthState>().user;
    return (u?['id'] ?? u?['_id'] ?? '').toString();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_studentId.isEmpty) {
      setState(() { loading = false; error = 'Student record not linked'; });
      return;
    }
    try {
      final r = await ApiService.getStudentResume(_studentId);
      setState(() { resume = r; loading = false; error = null; });
    } catch (e) {
      setState(() { loading = false; error = e.toString(); });
    }
  }

  void _msg(String m, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      backgroundColor: ok ? Colors.green : Colors.red,
      duration: const Duration(seconds: 2),
    ));
  }

  /// Saves only the changed fields; the server returns the full updated resume.
  Future<void> _save(Map<String, dynamic> fields) async {
    setState(() => saving = true);
    try {
      final r = await ApiService.updateStudentResume(_studentId, _userId, fields);
      setState(() => resume = r);
      _msg('Saved');
    } catch (e) {
      _msg('Could not save: $e', ok: false);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  List<Map<String, dynamic>> _list(String key) =>
      ((resume?[key] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  /// Generic form dialog. [fields] = key → label. Returns edited map or null.
  Future<Map<String, String>?> _form(String title, Map<String, String> fields,
      Map<String, dynamic> initial, {Set<String> multiline = const {}}) {
    final ctrls = {for (final k in fields.keys) k: TextEditingController(text: (initial[k] ?? '').toString())};
    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in fields.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: ctrls[e.key],
                  maxLines: multiline.contains(e.key) ? 4 : 1,
                  decoration: InputDecoration(labelText: e.value, border: const OutlineInputBorder()),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, {for (final k in fields.keys) k: ctrls[k]!.text.trim()}),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(String what) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete?'),
        content: Text('Remove $what from your resume?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  // ---------------- basic details ----------------
  Future<void> _editDetails() async {
    final r = await _form('Personal details', {
      'fullName': 'Full name', 'email': 'Email', 'phone': 'Phone', 'location': 'Location',
      'linkedin': 'LinkedIn', 'github': 'GitHub', 'portfolio': 'Portfolio',
    }, resume ?? {});
    if (r != null) await _save(r);
  }

  Future<void> _editObjective() async {
    final r = await _form('Career objective', {'objective': 'Objective'}, resume ?? {},
        multiline: {'objective'});
    if (r != null) await _save(r);
  }

  // ---------------- education ----------------
  Future<void> _eduEdit({int? index}) async {
    final list = _list('education');
    final r = await _form(index == null ? 'Add education' : 'Edit education', {
      'label': 'Degree / label', 'institution': 'Institution', 'startYear': 'Start year', 'endYear': 'End year',
    }, index == null ? {} : list[index]);
    if (r == null) return;
    final entry = <String, dynamic>{
      'label': r['label'], 'institution': r['institution'],
      if (int.tryParse(r['startYear'] ?? '') != null) 'startYear': int.parse(r['startYear']!),
      if (int.tryParse(r['endYear'] ?? '') != null) 'endYear': int.parse(r['endYear']!),
    };
    if (index == null) { list.add(entry); } else { list[index] = entry; }
    await _save({'education': list});
  }

  Future<void> _eduDelete(int i) async {
    final list = _list('education');
    if (!await _confirm(list[i]['label']?.toString() ?? 'this entry')) return;
    list.removeAt(i);
    await _save({'education': list});
  }

  // ---------------- skills ----------------
  List<String> get _skills =>
      _list('skills').map((s) => (s['name'] ?? '').toString()).where((s) => s.isNotEmpty).toList();

  Future<void> _skillAdd() async {
    final r = await _form('Add skill', {'name': 'Skill (comma separated for several)'}, {});
    if (r == null || (r['name'] ?? '').isEmpty) return;
    final add = r['name']!.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty);
    await _save({'skills': [..._skills, ...add]});
  }

  Future<void> _skillDelete(String name) async {
    await _save({'skills': _skills.where((s) => s != name).toList()});
  }

  // ---------------- extra sections ----------------
  Future<void> _sectionAdd() async {
    String type = 'projects';
    final title = TextEditingController(text: 'Projects');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Add section'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: type,
              items: [for (final t in _sectionTypes) DropdownMenuItem(value: t, child: Text(t))],
              onChanged: (v) => setS(() {
                type = v ?? type;
                title.text = type[0].toUpperCase() + type.substring(1);
              }),
              decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(controller: title,
                decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder())),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final list = _list('extraSections')..add({'type': type, 'title': title.text.trim(), 'items': []});
    await _save({'extraSections': list});
  }

  Future<void> _sectionRename(int si) async {
    final list = _list('extraSections');
    final r = await _form('Rename section', {'title': 'Title'}, list[si]);
    if (r == null) return;
    list[si]['title'] = r['title'];
    await _save({'extraSections': list});
  }

  Future<void> _sectionDelete(int si) async {
    final list = _list('extraSections');
    if (!await _confirm('the section "${list[si]['title']}"')) return;
    list.removeAt(si);
    await _save({'extraSections': list});
  }

  Future<void> _itemEdit(int si, {int? ii}) async {
    final list = _list('extraSections');
    final items = ((list[si]['items'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final r = await _form(ii == null ? 'Add item' : 'Edit item', {
      'heading': 'Heading (role / project / certificate)',
      'subheading': 'Subheading (company / tech / issuer)',
      'period': 'Period (e.g. Jun 2025 – Aug 2025)',
      'description': 'Description',
    }, ii == null ? {} : items[ii], multiline: {'description'});
    if (r == null) return;
    if (ii == null) { items.add(r); } else { items[ii] = r; }
    list[si]['items'] = items;
    await _save({'extraSections': list});
  }

  Future<void> _itemDelete(int si, int ii) async {
    final list = _list('extraSections');
    final items = ((list[si]['items'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (!await _confirm(items[ii]['heading']?.toString() ?? 'this item')) return;
    items.removeAt(ii);
    list[si]['items'] = items;
    await _save({'extraSections': list});
  }

  // ---------------- template ----------------
  Future<void> _pickTemplate() async {
    final cur = resume?['selectedTemplate']?.toString() ?? 'minimal-ats';
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Resume template'),
        children: [
          for (final e in _templates.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == cur ? const Icon(Icons.check, color: AppColors.signalGreen) : null,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ],
      ),
    );
    if (pick == null || pick == cur) return;
    setState(() => saving = true);
    try {
      final r = await ApiService.updateStudentResumeTemplate(_studentId, _userId, pick);
      setState(() => resume = r);
      _msg('Template saved');
    } catch (e) {
      _msg('Could not save template: $e', ok: false);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  // ---------------- PDF ----------------
  String _p(Object? v) => (v ?? '').toString().replaceAll('—', '-').replaceAll('–', '-').replaceAll('•', '-');

  Future<void> _downloadPdf() async {
    final r = resume ?? {};
    try {
      final bytes = await buildResumePdf(
        templateId: (r['selectedTemplate'] ?? 'minimal-ats').toString(),
        resume: r,
        skills: _skills,
        education: _list('education'),
        extraSections: _list('extraSections'),
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: '${_p(r['fullName']).replaceAll(' ', '_')}_Resume.pdf',
      );
    } catch (e) {
      _msg('Could not create PDF: $e', ok: false);
    }
  }

  // ---------------- UI ----------------
  Widget _sectionCard({
    required String title,
    required List<Widget> children,
    VoidCallback? onAdd,
    String addLabel = 'Add',
    VoidCallback? onEdit,
    VoidCallback? onDelete,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: AppTheme.display(size: 14))),
            if (onEdit != null)
              IconButton(icon: const Icon(Icons.edit_outlined, size: 18), onPressed: onEdit, tooltip: 'Edit'),
            if (onDelete != null)
              IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.signalRed),
                  onPressed: onDelete, tooltip: 'Delete'),
            if (onAdd != null)
              TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add, size: 16), label: Text(addLabel)),
          ]),
          ...children,
        ]),
      ),
    );
  }

  Widget _muted(String t) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(t, style: AppTheme.body(size: 12, color: AppColors.ink500)));

  Widget _row(String t, String sub, VoidCallback onEdit, VoidCallback onDel) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
              if (sub.isNotEmpty) Text(sub, style: AppTheme.body(size: 11, color: AppColors.ink500)),
            ]),
          ),
          IconButton(icon: const Icon(Icons.edit_outlined, size: 18), onPressed: onEdit),
          IconButton(icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.signalRed), onPressed: onDel),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(error!, style: AppTheme.body(size: 12, color: AppColors.ink500)),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () { setState(() { loading = true; error = null; }); _load(); },
            child: const Text('Retry'),
          ),
        ]),
      );
    }
    final r = resume ?? {};
    final edu = _list('education');
    final extra = _list('extraSections');
    final contact = [r['email'], r['phone'], r['location'], r['linkedin'], r['github'], r['portfolio']]
        .where((e) => (e ?? '').toString().isNotEmpty).join('\n');

    return Stack(children: [
      ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const PageHeader(eyebrow: 'Career', title: 'Resume Builder',
              description: 'Create, edit and export your resume. Changes save automatically.'),
          Row(children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _downloadPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Download PDF'),
                style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickTemplate,
                icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
                label: Text(_templates[r['selectedTemplate']] ?? 'Template', overflow: TextOverflow.ellipsis),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Personal details',
            onEdit: _editDetails,
            children: [
              Text((r['fullName'] ?? 'Add your name').toString(),
                  style: AppTheme.body(size: 14, weight: FontWeight.w600, color: AppColors.ink900)),
              if (contact.isNotEmpty) _muted(contact),
            ],
          ),
          _sectionCard(
            title: 'Career objective',
            onEdit: _editObjective,
            children: [_muted((r['objective'] ?? '').toString().isEmpty
                ? 'Tap edit to add an objective.' : r['objective'].toString())],
          ),
          _sectionCard(
            title: 'Education',
            onAdd: () => _eduEdit(),
            children: [
              if (edu.isEmpty) _muted('No education added yet.'),
              for (var i = 0; i < edu.length; i++)
                _row(edu[i]['label']?.toString() ?? '',
                    [edu[i]['institution'],
                      if (edu[i]['startYear'] != null || edu[i]['endYear'] != null)
                        '${edu[i]['startYear'] ?? ''}–${edu[i]['endYear'] ?? ''}']
                        .where((x) => (x ?? '').toString().isNotEmpty).join(' · '),
                    () => _eduEdit(index: i), () => _eduDelete(i)),
            ],
          ),
          _sectionCard(
            title: 'Skills',
            onAdd: _skillAdd,
            children: [
              if (_skills.isEmpty) _muted('No skills added yet.'),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final s in _skills)
                  InputChip(label: Text(s), onDeleted: () => _skillDelete(s)),
              ]),
            ],
          ),
          for (var si = 0; si < extra.length; si++)
            _sectionCard(
              title: (extra[si]['title'] ?? 'Section').toString(),
              onAdd: () => _itemEdit(si),
              addLabel: 'Add item',
              onEdit: () => _sectionRename(si),
              onDelete: () => _sectionDelete(si),
              children: [
                if (((extra[si]['items'] as List?) ?? []).isEmpty) _muted('No items yet.'),
                for (var ii = 0; ii < ((extra[si]['items'] as List?) ?? []).length; ii++)
                  _row(
                    (extra[si]['items'][ii]['heading'] ?? '').toString(),
                    [extra[si]['items'][ii]['subheading'], extra[si]['items'][ii]['period']]
                        .where((x) => (x ?? '').toString().isNotEmpty).join(' · '),
                    () => _itemEdit(si, ii: ii),
                    () => _itemDelete(si, ii),
                  ),
              ],
            ),
          OutlinedButton.icon(
            onPressed: _sectionAdd,
            icon: const Icon(Icons.add),
            label: const Text('Add section (projects, experience, certifications…)'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          ),
        ],
      ),
      if (saving) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}