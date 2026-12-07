import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/api_client.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

String _mimeFor(String ext) {
  switch (ext.toLowerCase()) {
    case 'pdf':
      return 'application/pdf';
    case 'doc':
      return 'application/msword';
    case 'docx':
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    default:
      return 'application/octet-stream';
  }
}

Color _statusTone(String s) {
  switch (s) {
    case 'Approved':
      return AppColors.signalGreen;
    case 'Rejected':
      return AppColors.signalRed;
    case 'Correction Requested':
      return AppColors.signalBlue;
    default:
      return AppColors.signalAmber; // Pending
  }
}

/// Upload-only question bank. No editor, no composer: pick subject + unit,
/// attach a PDF/Word file, send. The list shows each submission's review status
/// (Pending / Correction Requested / Approved / Rejected) and the master's note.
class TeacherQuestionBankScreen extends StatefulWidget {
  const TeacherQuestionBankScreen({super.key});

  @override
  State<TeacherQuestionBankScreen> createState() => _TeacherQuestionBankScreenState();
}

class _TeacherQuestionBankScreenState extends State<TeacherQuestionBankScreen> {
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _subs = [];
  bool _loading = true;
  String? _error;
  String _filter = 'All';

  static const _filters = ['All', 'Pending', 'Correction Requested', 'Approved', 'Rejected'];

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
      final r = await Future.wait([
        TeacherApi.getMySubjects(),
        TeacherApi.getMyQbSubmissions(),
      ]);
      if (!mounted) return;
      setState(() {
        _subjects = r[0];
        _subs = r[1];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load your question banks.';
      });
    }
  }

  Future<void> _openForm({Map<String, dynamic>? resubmit}) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.adapt(AppColors.surface0),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
      ),
      builder: (_) => _UploadSheet(subjects: _subjects, resubmit: resubmit),
    );
    if (done == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete submission?'),
        content: Text('"${s['name']}" will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await TeacherApi.deleteQbSubmission('${s['id'] ?? s['_id']}');
      if (!mounted) return;
      toast(context, 'Deleted');
      _load();
    } catch (e) {
      if (!mounted) return;
      toast(context, e is ApiException ? e.message : 'Could not delete.', success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _filter == 'All'
        ? _subs
        : _subs.where((s) => s['status'] == _filter).toList();

    return Stack(children: [
      RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const PageHeader(
              eyebrow: 'TEACHING',
              title: 'Question Bank',
              description: 'Upload question papers for your units and track their review.',
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final f in _filters)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(f == 'All'
                            ? 'All (${_subs.length})'
                            : '$f (${_subs.where((s) => s['status'] == f).length})'),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ),
                ],
              ),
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
            else if (shown.isEmpty)
              const EmptyState(
                icon: Icons.quiz_rounded,
                title: 'Nothing here yet',
                subtitle: 'Tap "Upload" to send your first question bank.',
              )
            else
              for (final s in shown) ...[
                _card(s),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
      Positioned(
        right: 16,
        bottom: 16,
        child: FloatingActionButton.extended(
          backgroundColor: AppColors.navy900,
          foregroundColor: Colors.white,
          onPressed: () => _openForm(),
          icon: const Icon(Icons.upload_file_rounded),
          label: const Text('Upload'),
        ),
      ),
    ]);
  }

  Widget _card(Map<String, dynamic> s) {
    final status = '${s['status'] ?? 'Pending'}';
    final created = DateTime.tryParse('${s['createdAt'] ?? ''}');
    final note = '${s['reviewNote'] ?? ''}'.trim();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('${s['name']}',
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(size: 14.5)),
            ),
            const SizedBox(width: 8),
            AppBadge(status, tone: _statusTone(status)),
          ]),
          const SizedBox(height: 4),
          Text(
            [s['subjectName'], s['unitName']].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
            style: AppTheme.body(size: 12, color: AppColors.ink600),
          ),
          Text(
            [
              s['kind'],
              s['difficulty'],
              if (created != null) DateFormat('d MMM yyyy').format(created.toLocal()),
            ].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
            style: AppTheme.body(size: 11.5, color: AppColors.ink500),
          ),
          if (note.isNotEmpty && status != 'Approved') ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.adapt(AppColors.mist50),
                borderRadius: BorderRadius.circular(kRadiusMd),
              ),
              child: Text('Reviewer: $note', style: AppTheme.body(size: 12.5, color: AppColors.ink800)),
            ),
          ],
          if (status != 'Approved') ...[
            const SizedBox(height: 8),
            Row(children: [
              if (status == 'Correction Requested')
                AppButton(
                  label: 'Fix & resubmit',
                  icon: Icons.replay_rounded,
                  small: true,
                  onPressed: () => _openForm(resubmit: s),
                ),
              const Spacer(),
              TextButton(
                onPressed: () => _delete(s),
                child: Text('Delete', style: TextStyle(color: AppColors.signalRed)),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

// =========================================================================
class _UploadSheet extends StatefulWidget {
  final List<Map<String, dynamic>> subjects;
  final Map<String, dynamic>? resubmit;
  const _UploadSheet({required this.subjects, this.resubmit});

  @override
  State<_UploadSheet> createState() => _UploadSheetState();
}

class _UploadSheetState extends State<_UploadSheet> {
  String? _subjectKey; // index into usable subjects
  String? _unitId;
  String _kind = 'Questions Only';
  String _difficulty = 'Mixed';
  final _name = TextEditingController();
  final _note = TextEditingController();
  PlatformFile? _file;
  String _error = '';
  bool _busy = false;

  bool get _isResubmit => widget.resubmit != null;

  /// Only subjects that matched a curriculum subject can receive uploads.
  List<Map<String, dynamic>> get _usable =>
      widget.subjects.where((s) => s['subjectId'] != null && s['courseId'] != null).toList();

  Map<String, dynamic>? get _subject {
    if (_subjectKey == null) return null;
    for (final s in _usable) {
      if ('${s['key']}' == _subjectKey) return s;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final r = widget.resubmit;
    if (r != null) {
      _name.text = '${r['name'] ?? ''}';
      _note.text = '${r['note'] ?? ''}';
      _kind = '${r['kind'] ?? 'Questions Only'}';
      _difficulty = '${r['difficulty'] ?? 'Mixed'}';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'doc', 'docx'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.single;
    if (f.bytes == null) {
      setState(() => _error = 'Could not read that file. Try another one.');
      return;
    }
    if (f.size > 20 * 1024 * 1024) {
      setState(() => _error = 'File is too large (max 20 MB).');
      return;
    }
    setState(() {
      _file = f;
      _error = '';
      if (_name.text.trim().isEmpty) {
        _name.text = f.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      }
    });
  }

  Future<void> _submit() async {
    if (!_isResubmit) {
      if (_subject == null) return setState(() => _error = 'Choose a subject.');
      if (_unitId == null) return setState(() => _error = 'Choose a unit.');
      if (_file == null) return setState(() => _error = 'Attach the question bank file.');
    }
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Give it a name.');

    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final f = _file;
      if (_isResubmit) {
        await TeacherApi.resubmitQbSubmission(
          id: '${widget.resubmit!['id'] ?? widget.resubmit!['_id']}',
          name: _name.text.trim(),
          kind: _kind,
          difficulty: _difficulty,
          note: _note.text.trim(),
          bytes: f?.bytes,
          filename: f?.name,
          contentType: f == null ? null : _mimeFor(f.extension ?? ''),
        );
      } else {
        final s = _subject!;
        await TeacherApi.createQbSubmission(
          courseId: '${s['courseId']}',
          subjectId: '${s['subjectId']}',
          unitId: _unitId!,
          name: _name.text.trim(),
          kind: _kind,
          difficulty: _difficulty,
          note: _note.text.trim(),
          bytes: f!.bytes!,
          filename: f.name,
          contentType: _mimeFor(f.extension ?? ''),
        );
      }
      if (!mounted) return;
      toast(context, _isResubmit ? 'Resubmitted for review' : 'Sent for review');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException ? e.message : 'Could not send. Please try again.';
      });
    }
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      );

  Widget _chips(List<String> opts, String value, ValueChanged<String> on) => Wrap(
        spacing: 8,
        children: [
          for (final o in opts)
            ChoiceChip(label: Text(o), selected: value == o, onSelected: (_) => on(o)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final units = ((_subject?['units'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_isResubmit ? 'Fix & resubmit' : 'Upload question bank',
                  style: AppTheme.display(size: 17)),
              const SizedBox(height: 14),
              if (!_isResubmit) ...[
                if (_usable.isEmpty)
                  Text(
                    'No subjects are linked to the course curriculum yet, so uploads are not possible.',
                    style: AppTheme.body(size: 13, color: AppColors.signalRed),
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    value: _subjectKey,
                    isExpanded: true,
                    decoration: _dec('Subject'),
                    items: [
                      for (final s in _usable)
                        DropdownMenuItem(
                          value: '${s['key']}',
                          child: Text(
                            [s['code'], s['name'], s['classLabel']]
                                .where((e) => e != null && '$e'.isNotEmpty)
                                .join(' · '),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _subjectKey = v;
                      _unitId = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _unitId,
                    isExpanded: true,
                    decoration: _dec('Unit'),
                    hint: Text(_subject == null ? 'Select a subject first' : 'Select a unit'),
                    items: [
                      for (final u in units)
                        DropdownMenuItem(
                            value: '${u['_id']}',
                            child: Text('${u['name']}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _unitId = v),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
              Text('Type', style: AppTheme.body(size: 12, color: AppColors.ink500)),
              const SizedBox(height: 4),
              _chips(const ['Questions Only', 'With Answers'], _kind, (v) => setState(() => _kind = v)),
              const SizedBox(height: 10),
              Text('Difficulty', style: AppTheme.body(size: 12, color: AppColors.ink500)),
              const SizedBox(height: 4),
              _chips(const ['Easy', 'Medium', 'Hard', 'Mixed'], _difficulty,
                  (v) => setState(() => _difficulty = v)),
              const SizedBox(height: 12),
              TextField(controller: _name, decoration: _dec('Name')),
              const SizedBox(height: 12),
              TextField(controller: _note, maxLines: 2, decoration: _dec('Note for the reviewer (optional)')),
              const SizedBox(height: 12),
              AppButton(
                label: _file == null
                    ? (_isResubmit ? 'Replace file (optional)' : 'Choose PDF / Word file')
                    : _file!.name,
                icon: Icons.attach_file_rounded,
                variant: AppBtnVariant.secondary,
                fullWidth: true,
                onPressed: _busy ? null : _pick,
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(_error, style: AppTheme.body(size: 12.5, color: AppColors.signalRed)),
              ],
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: AppButton(
                    label: 'Cancel',
                    variant: AppBtnVariant.secondary,
                    onPressed: _busy ? null : () => Navigator.pop(context, false),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    label: _busy ? 'Sending…' : 'Send',
                    icon: Icons.send_rounded,
                    onPressed: _busy ? null : _submit,
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
