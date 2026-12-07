import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'; // Required for kIsWeb
import 'package:flutter/material.dart';
import '../shared/protected_viewers.dart';
import '../../services/material_submission_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// A "subject" here is one entry of GET /api/teachers/my-subjects:
//   { key, code, name, courseId, subjectId, classLabel, semesterLabel,
//     students, units: [{ _id, name }] }

const _newUnit = '__new__';

String _fmtSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

IconData _typeIcon(String? t) => switch (t) {
      'Video' => Icons.videocam_rounded,
      'PPT' => Icons.slideshow_rounded,
      'PDF' => Icons.picture_as_pdf_rounded,
      _ => Icons.description_rounded,
    };

Future<void> _open(BuildContext context, String url) =>
    openProtectedContent(context, url: url, title: 'Material');

// =========================================================================
//  UPLOAD MATERIAL (bottom sheet)
// =========================================================================

/// Upload a material for one of the teacher's subjects. Goes to the master
/// for approval first. Returns the success message, or null if cancelled.
Future<String?> showUploadMaterialSheet(
  BuildContext context, {
  required Map<String, dynamic> subject,
  String? presetUnitId,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.adapt(AppColors.surface0),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
    ),
    builder: (_) => _UploadSheet(subject: subject, presetUnitId: presetUnitId),
  );
}

class _UploadSheet extends StatefulWidget {
  final Map<String, dynamic> subject;
  final String? presetUnitId;
  const _UploadSheet({required this.subject, this.presetUnitId});

  @override
  State<_UploadSheet> createState() => _UploadSheetState();
}

class _UploadSheetState extends State<_UploadSheet> {
  late String _unitId;
  final _newUnitName = TextEditingController();
  final _name = TextEditingController();
  final _note = TextEditingController();
  PlatformFile? _file;
  String _type = '';
  bool _sending = false;
  String _error = '';

  List<Map<String, dynamic>> get _units => (widget.subject['units'] as List? ?? [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  @override
  void initState() {
    super.initState();
    // no units yet -> the only option is to propose one (same as web)
    _unitId = widget.presetUnitId ?? (_units.isEmpty ? _newUnit : '');
  }

  @override
  void dispose() {
    _newUnitName.dispose();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: MaterialSubmissionApi.pickerExtensions,
      withData: kIsWeb, // Load bytes into memory on Web
    );
    final f = res?.files.single;
    if (f == null) return;
    setState(() {
      _file = f;
      _name.text = f.name;
      _type = MaterialSubmissionApi.detectType(f.name);
      _error = '';
    });
  }

  Future<void> _submit() async {
    setState(() => _error = '');
    if (_unitId.isEmpty) return setState(() => _error = 'Please choose a unit.');
    if (_unitId == _newUnit && _newUnitName.text.trim().isEmpty) {
      return setState(() => _error = "Please enter the new unit's name.");
    }
    
    final f = _file;
    
    // FIXED: Safely check for file without accessing .path on Web
    if (f == null) {
      return setState(() => _error = 'Please choose a file.');
    }
    if (kIsWeb) {
      if (f.bytes == null) return setState(() => _error = 'Please choose a file.');
    } else {
      if (f.path == null) return setState(() => _error = 'Please choose a file.');
    }
    
    if (_type.isEmpty) {
      return setState(() => _error =
          "This file type isn't supported. Use PDF, PPT, Word/TXT or a video (MP4, MOV, AVI, WEBM).");
    }

    setState(() => _sending = true);
    try {
      await MaterialSubmissionApi.create(
        courseId: widget.subject['courseId'].toString(),
        subjectId: widget.subject['subjectId'].toString(),
        unitId: _unitId == _newUnit ? null : _unitId,
        newUnitName: _unitId == _newUnit ? _newUnitName.text.trim() : null,
        type: _type,
        name: _name.text.trim().isEmpty ? f.name : _name.text.trim(),
        note: _note.text.trim(),
        filePath: kIsWeb ? null : f.path, // FIXED: Never access .path on Web
        fileBytes: f.bytes,               // Pass bytes for Web
        fileName: f.name,
      );
      if (mounted) {
        Navigator.pop(context,
            'Sent for approval — it will appear in the course once the master approves it.');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.toString().isEmpty ? 'Upload failed. Please try again.' : e.toString();
        });
      }
    }
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMd),
          borderSide: BorderSide(color: AppTheme.adapt(AppColors.surface300)),
        ),
      );

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink600)),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.subject;
    final f = _file;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Upload material', style: AppTheme.display(size: 16)),
                      const SizedBox(height: 2),
                      Text(
                        '${(s['code'] ?? '').toString().isNotEmpty ? '${s['code']} · ' : ''}${s['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(size: 12, color: AppColors.ink500),
                      ),
                    ],
                  ),
                ),
                IconButton(
                    onPressed: _sending ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded)),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.gold50,
                      borderRadius: BorderRadius.circular(kRadiusMd),
                      border: Border.all(color: AppColors.gold200),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 15, color: AppColors.gold600),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Your upload goes to the master for approval first. It shows in the course only after it's approved.",
                            style: AppTheme.body(size: 11.5, color: AppColors.ink600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _label('Unit'),
                  DropdownButtonFormField<String>(
                    value: _unitId.isEmpty ? null : _unitId,
                    isExpanded: true,
                    decoration: _dec('Select unit…'),
                    items: [
                      for (var i = 0; i < _units.length; i++)
                        DropdownMenuItem(
                          value: _units[i]['_id'].toString(),
                          child: Text('Unit ${i + 1} — ${_units[i]['name']}', overflow: TextOverflow.ellipsis),
                        ),
                      const DropdownMenuItem(value: _newUnit, child: Text('＋ Propose a new unit')),
                    ],
                    onChanged: _sending ? null : (v) => setState(() => _unitId = v ?? ''),
                  ),
                  if (_unitId == _newUnit) ...[
                    const SizedBox(height: 14),
                    _label('New unit name'),
                    TextField(controller: _newUnitName, decoration: _dec('e.g. Unit-6 Airline Safety')),
                  ],
                  const SizedBox(height: 14),
                  _label('File'),
                  InkWell(
                    onTap: _sending ? null : _pick,
                    borderRadius: BorderRadius.circular(kRadiusLg),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
                      decoration: BoxDecoration(
                        color: f != null ? AppColors.signalGreen.withOpacity(0.05) : AppTheme.adapt(AppColors.surface50),
                        borderRadius: BorderRadius.circular(kRadiusLg),
                        border: Border.all(
                          color: f != null ? AppColors.signalGreen.withOpacity(0.4) : AppTheme.adapt(AppColors.surface300),
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(f != null ? _typeIcon(_type) : Icons.upload_file_rounded,
                              size: 26, color: f != null ? AppColors.signalGreen : AppColors.gold600),
                          const SizedBox(height: 6),
                          Text(f?.name ?? 'Tap to choose a file',
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                          const SizedBox(height: 2),
                          Text(
                            f != null
                                ? '${_type.isEmpty ? 'Unsupported type' : _type} · ${_fmtSize(f.size)} · tap to replace'
                                : 'PDF, PPT, Word/TXT or video (MP4, MOV, AVI, WEBM)',
                            textAlign: TextAlign.center,
                            style: AppTheme.body(size: 11, color: AppColors.ink500),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _label('Display name'),
                  TextField(controller: _name, decoration: _dec('Name shown to students')),
                  const SizedBox(height: 14),
                  _label('Note for the reviewer (optional)'),
                  TextField(controller: _note, decoration: _dec('e.g. Updated for 2026 syllabus')),
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 15, color: AppColors.signalRed),
                        const SizedBox(width: 6),
                        Expanded(child: Text(_error, style: AppTheme.body(size: 12, color: AppColors.signalRed))),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Cancel',
                    variant: AppBtnVariant.secondary,
                    onPressed: _sending ? null : () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: AppButton(
                    label: _sending ? 'Uploading…' : 'Send for approval',
                    icon: Icons.upload_rounded,
                    onPressed: _sending ? null : _submit,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =========================================================================
//  MANAGE UNITS
// =========================================================================

/// Units of one subject, with the materials already live in the course and
/// the teacher's own uploads (and where each one stands in the approval).
class TeacherSubjectUnitsScreen extends StatefulWidget {
  final Map<String, dynamic> subject;
  const TeacherSubjectUnitsScreen({super.key, required this.subject});

  @override
  State<TeacherSubjectUnitsScreen> createState() => _TeacherSubjectUnitsScreenState();
}

class _TeacherSubjectUnitsScreenState extends State<TeacherSubjectUnitsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _subs = [];
  Map<String, List<Map<String, dynamic>>> _live = {};
  String? _busyId;

  String get _courseId => widget.subject['courseId'].toString();
  String get _subjectId => widget.subject['subjectId'].toString();

  List<Map<String, dynamic>> get _units => (widget.subject['units'] as List? ?? [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        MaterialSubmissionApi.getMine(subjectId: _subjectId),
        MaterialSubmissionApi.getLiveMaterials(_courseId, _subjectId),
      ]);
      if (!mounted) return;
      setState(() {
        _subs = results[0] as List<Map<String, dynamic>>;
        _live = results[1] as Map<String, List<Map<String, dynamic>>>;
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

  Future<void> _add({String? unitId}) async {
    final msg = await showUploadMaterialSheet(context, subject: widget.subject, presetUnitId: unitId);
    if (msg == null || !mounted) return;
    toast(context, msg);
    _load(silent: true);
  }

  Future<void> _resubmit(Map<String, dynamic> sub, {bool replaceFile = false}) async {
    PlatformFile? f;
    if (replaceFile) {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: MaterialSubmissionApi.pickerExtensions,
        withData: kIsWeb, // Load bytes into memory on Web
      );
      f = res?.files.single;
      
      // FIXED: Safely check for file without accessing .path on Web
      if (f == null) return;
      if (kIsWeb && f.bytes == null) return;
      if (!kIsWeb && f.path == null) return;
      
      if (MaterialSubmissionApi.detectType(f.name).isEmpty) {
        toast(context, "That file type isn't supported.", success: false);
        return;
      }
    }
    setState(() => _busyId = sub['_id'].toString());
    try {
      await MaterialSubmissionApi.resubmit(
        id: sub['_id'].toString(),
        type: f != null ? MaterialSubmissionApi.detectType(f.name) : null,
        filePath: kIsWeb ? null : f?.path, // FIXED: Never access .path on Web
        fileBytes: f?.bytes,               // Pass bytes for Web
        fileName: f?.name,
      );
      if (!mounted) return;
      toast(context, 'Sent back for review.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _remove(Map<String, dynamic> sub) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this upload?'),
        content: Text('"${sub['name']}" will be withdrawn and deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busyId = sub['_id'].toString());
    try {
      await MaterialSubmissionApi.delete(sub['_id'].toString());
      if (!mounted) return;
      toast(context, 'Upload removed.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final s = widget.subject;
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: Text(s['name'].toString(), overflow: TextOverflow.ellipsis)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(),
        backgroundColor: AppColors.navy900,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.upload_file_rounded),
        label: Text('Upload', style: AppTheme.body(size: 13, weight: FontWeight.w600, color: Colors.white)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: AppTheme.body(size: 13, color: AppColors.signalRed)),
                      ),
                      AppButton(label: 'Retry', small: true, onPressed: _load),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _load(silent: true),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                    children: [
                      Text(
                        [s['courseName'], s['semesterLabel'], s['classLabel']]
                            .where((e) => e != null && e.toString().isNotEmpty)
                            .join(' · '),
                        style: AppTheme.body(size: 12, color: AppColors.ink500),
                      ),
                      const SizedBox(height: 12),
                      if (_units.isEmpty)
                        const EmptyState(
                          icon: Icons.folder_open_rounded,
                          title: 'No units yet',
                          subtitle: 'Upload a material and propose a new unit — the master approves it.',
                        ),
                      for (var i = 0; i < _units.length; i++) _unitCard(i, _units[i]),
                      ..._proposedUnits(),
                    ],
                  ),
                ),
    );
  }

  /// Teacher uploads that are not Approved (approved ones are live in the course).
  List<Map<String, dynamic>> _pendingFor(String? unitId) => _subs
      .where((x) => x['status'] != 'Approved' && (x['unitId']?.toString()) == unitId)
      .toList();

  Widget _unitCard(int i, Map<String, dynamic> u) {
    final id = u['_id'].toString();
    final live = _live[id] ?? [];
    final mine = _pendingFor(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Unit ${i + 1} — ${u['name']}',
                      style: AppTheme.display(size: 14)),
                ),
                AppBadge('${live.length} live', tone: AppColors.signalGreen),
              ],
            ),
            const SizedBox(height: 10),
            if (live.isEmpty && mine.isEmpty)
              Text('No materials yet.', style: AppTheme.body(size: 12, color: AppColors.ink400)),
            for (final m in live) _liveRow(id, m),
            for (final sub in mine) _submissionRow(sub),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                onPressed: () => _add(unitId: id),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text('Add material to this unit',
                    style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.gold700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _proposedUnits() {
    final proposals = _subs.where((x) => x['status'] != 'Approved' && x['unitId'] == null).toList();
    if (proposals.isEmpty) return [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
        child: Text('PROPOSED NEW UNITS',
            style: AppTheme.mono(size: 11, weight: FontWeight.w600, color: AppColors.gold600)),
      ),
      for (final sub in proposals)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sub['newUnitName']?.toString() ?? sub['unitName']?.toString() ?? 'New unit',
                    style: AppTheme.display(size: 14)),
                const SizedBox(height: 8),
                _submissionRow(sub),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _liveRow(String unitId, Map<String, dynamic> m) {
    final mid = m['_id']?.toString();
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(_typeIcon(m['type']?.toString()), color: AppColors.signalGreen),
      title: Text((m['name'] ?? 'Material').toString(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
      subtitle: Text('Live in course${m['size'] != null ? ' · ${m['size']}' : ''}',
          style: AppTheme.body(size: 11, color: AppColors.signalGreen)),
      trailing: Icon(Icons.open_in_new_rounded, size: 16, color: AppTheme.adaptText(AppColors.ink400)),
      onTap: mid == null
          ? null
          : () => _open(context, MaterialSubmissionApi.liveMaterialUrl(_courseId, unitId, mid)),
    );
  }

  Widget _submissionRow(Map<String, dynamic> sub) {
    final id = sub['_id'].toString();
    final status = sub['status']?.toString() ?? 'Pending';
    final (label, tone) = switch (status) {
      'Correction Requested' => ('Needs correction', AppColors.signalBlue),
      'Rejected' => ('Rejected', AppColors.signalRed),
      _ => ('Awaiting approval', AppColors.signalAmber),
    };
    final busy = _busyId == id;
    final note = sub['reviewNote']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface50),
        borderRadius: BorderRadius.circular(kRadiusMd),
        border: Border.all(color: AppTheme.adapt(AppColors.surface200)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_typeIcon(sub['type']?.toString()), size: 18, color: AppTheme.adaptText(AppColors.ink600)),
              const SizedBox(width: 8),
              Expanded(
                child: Text((sub['name'] ?? 'Upload').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
              ),
              if (busy)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge(label, tone: tone),
              if (sub['size'] != null)
                Text(sub['size'].toString(), style: AppTheme.body(size: 11, color: AppColors.ink400)),
            ],
          ),
          if (note.isNotEmpty && status != 'Pending') ...[
            const SizedBox(height: 6),
            Text('Reviewer: $note', style: AppTheme.body(size: 11.5, color: AppColors.ink600)),
          ],
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            children: [
              if (sub['hasFile'] == true)
                TextButton(
                  onPressed: () => _open(context, MaterialSubmissionApi.submissionFileUrl(id)),
                  child: const Text('View'),
                ),
              if (status == 'Correction Requested') ...[
                TextButton(
                    onPressed: busy ? null : () => _resubmit(sub, replaceFile: true),
                    child: const Text('Replace file & resubmit')),
                TextButton(
                    onPressed: busy ? null : () => _resubmit(sub), child: const Text('Resubmit')),
              ],
              TextButton(
                onPressed: busy ? null : () => _remove(sub),
                style: TextButton.styleFrom(foregroundColor: AppColors.signalRed),
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}