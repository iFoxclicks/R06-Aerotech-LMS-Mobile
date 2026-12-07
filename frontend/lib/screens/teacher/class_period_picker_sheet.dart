import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import '../../core/time_utils.dart';
import '../../services/api_client.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class PickerResult {
  final String? periodId;
  final String message;
  PickerResult(this.periodId, this.message);
}

/// Lets a teacher pick subject + class for a period at the last minute
/// (timetables change daily) — the same picker the web attendance page has.
///
/// [addMode] true  -> add a class that isn't on today's timetable (also pick the period)
/// [addMode] false -> change subject/class of an existing [period]
Future<PickerResult?> showClassPeriodPicker(
  BuildContext context, {
  required String teacherId,
  required bool addMode,
  Map<String, dynamic>? period,
  required int nowMin,
  List<String> takenSlotKeys = const [],
}) {
  return showModalBottomSheet<PickerResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.adapt(AppColors.surface0),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
    ),
    builder: (_) => _PickerSheet(
      teacherId: teacherId,
      addMode: addMode,
      period: period,
      nowMin: nowMin,
      takenSlotKeys: takenSlotKeys,
    ),
  );
}

class _PickerSheet extends StatefulWidget {
  final String teacherId;
  final bool addMode;
  final Map<String, dynamic>? period;
  final int nowMin;
  final List<String> takenSlotKeys;
  const _PickerSheet({
    required this.teacherId,
    required this.addMode,
    required this.period,
    required this.nowMin,
    required this.takenSlotKeys,
  });

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  Map<String, dynamic>? _options;
  bool _loading = true;
  String? _loadError;

  String? _slotKey; // "shiftId|periodDefId"
  String? _departmentId;
  String? _classId;
  String _subject = '';
  bool _customSubject = false;
  bool _isSubstitute = false;
  final _noteCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  String _error = '';
  bool _busy = false;

  List<Map<String, dynamic>> _maps(dynamic v) => v is List
      ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
      : <Map<String, dynamic>>[];

  List<Map<String, dynamic>> get _departments => _maps(_options?['departments']);
  List<Map<String, dynamic>> get _shifts => _maps(_options?['shifts']);
  List<String> get _subjectsTaught =>
      ((_options?['subjectsTaught'] as List?) ?? []).map((e) => '$e').toList();

  Map<String, dynamic>? get _dept {
    for (final d in _departments) {
      if ('${d['_id']}' == _departmentId) return d;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _subjectCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = await TeacherApi.getClassOptions(widget.teacherId);
      if (!mounted) return;
      _options = o;
      // Shows in the debug console — tells us whether the server sent any
      // departments/classes for this teacher (vs. the form failing to draw them).
      debugPrint('class-options: departments=${_departments.length} '
          'classes=${_departments.map((d) => _maps(d['classes']).length).toList()} '
          'shifts=${_shifts.length} subjectsTaught=${_subjectsTaught.length}');
      final p = widget.period;
      if (!widget.addMode && p != null) {
        final dId = '${p['departmentId'] ?? ''}';
        final d = _departments.where((x) => '${x['_id']}' == dId).toList();
        if (d.isNotEmpty) {
          _departmentId = dId;
          final cId = '${p['classId'] ?? ''}';
          if (_maps(d.first['classes']).any((c) => '${c['_id']}' == cId)) {
            _classId = cId;
          }
        }
        final subj = '${p['subject'] ?? ''}';
        if (subj.isNotEmpty) {
          _subject = subj;
          final known = [
            ..._subjectsTaught,
            ...((d.isNotEmpty ? d.first['subjects'] : []) as List? ?? [])
                .map((e) => '$e'),
          ].contains(subj);
          if (!known) {
            _customSubject = true;
            _subjectCtrl.text = subj;
          }
        }
        _isSubstitute = p['isSubstitute'] == true;
        _noteCtrl.text = '${p['specialClassNote'] ?? ''}';
      } else if (_departments.length == 1) {
        _departmentId = '${_departments.first['_id']}';
      }
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e is ApiException ? e.message : 'Could not load your classes.';
      });
    }
  }

  List<String> _subjectChoices() {
    final mine = _subjectsTaught;
    final others = ((_dept?['subjects'] as List?) ?? [])
        .map((e) => '$e')
        .where((s) => !mine.contains(s));
    return [...mine, ...others];
  }

  List<Map<String, String>> _slotOptions() {
    final list = <Map<String, dynamic>>[];
    for (final sh in _shifts) {
      for (final pd in _maps(sh['periods'])) {
        final key = '${sh['_id']}|${pd['_id']}';
        final end = minsOf(pd['endTime']?.toString());
        final ended = end != null && widget.nowMin >= end;
        final taken = widget.takenSlotKeys.contains(key);
        list.add({
          'start': minsOf(pd['startTime']?.toString()) ?? 0,
          'value': key,
          'label':
              '${pd['label']} · ${to12h(pd['startTime']?.toString())} – ${to12h(pd['endTime']?.toString())}${_shifts.length > 1 ? ' (${sh['name']})' : ''}',
          'disabled': ended || taken,
          'hint': taken ? 'already in your day' : (ended ? 'ended' : ''),
        });
      }
    }
    list.sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
    return list
        .map((e) => {
              'value': e['value'] as String,
              'label':
                  '${e['label']}${(e['hint'] as String).isNotEmpty ? ' — ${e['hint']}' : ''}',
              'disabled': (e['disabled'] as bool) ? '1' : '',
            })
        .toList();
  }

  Future<void> _save() async {
    final subject = (_customSubject ? _subjectCtrl.text : _subject).trim();
    if (widget.addMode && (_slotKey == null || _slotKey!.isEmpty)) {
      return setState(() => _error = 'Please choose the period.');
    }
    if (_departmentId == null) {
      return setState(() => _error = 'Please choose the department.');
    }
    if (subject.isEmpty) {
      return setState(() => _error = 'Please choose the subject.');
    }
    if (_classId == null) {
      return setState(() => _error = 'Please choose the class.');
    }

    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (widget.addMode) {
        final parts = _slotKey!.split('|');
        final res = await TeacherApi.addAdhocPeriod(
          teacherId: widget.teacherId,
          shiftId: parts[0],
          periodDefId: parts[1],
          departmentId: _departmentId!,
          classId: _classId!,
          subject: subject,
          isSubstitute: _isSubstitute,
          note: _noteCtrl.text,
        );
        final id = (res['period'] is Map) ? '${res['period']['_id']}' : null;
        if (mounted) Navigator.pop(context, PickerResult(id, 'Class added to your periods'));
      } else {
        final pid = '${widget.period!['_id']}';
        await TeacherApi.setPeriodClass(
          teacherId: widget.teacherId,
          periodId: pid,
          departmentId: _departmentId!,
          classId: _classId!,
          subject: subject,
          isSubstitute: _isSubstitute,
          note: _noteCtrl.text,
        );
        if (mounted) Navigator.pop(context, PickerResult(pid, 'Subject & class updated'));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException ? e.message : 'Could not save. Please try again.';
      });
    }
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: SafeArea(
        top: false,
        child: _loading
            ? const SizedBox(
                height: 220, child: Center(child: CircularProgressIndicator()))
            : _loadError != null
                ? SizedBox(
                    height: 160,
                    child: Center(
                        child: Text(_loadError!,
                            style: AppTheme.body(color: AppColors.signalRed))))
                : SingleChildScrollView(child: _form()),
      ),
    );
  }

  Widget _form() {
    final seenClassIds = <String>{};
    final classes = [
      for (final c in _maps(_dept?['classes']))
        if (c['_id'] != null && seenClassIds.add('${c['_id']}')) c
    ];
    final rawClassCount = _maps(_dept?['classes']).length;
    final subjects = _subjectChoices();
    final slotOpts = widget.addMode ? _slotOptions() : const <Map<String, String>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.addMode ? 'Add class' : 'Change class / subject',
            style: AppTheme.display(size: 17)),
        const SizedBox(height: 4),
        Text(
          widget.addMode
              ? "Taking a class that isn't on your timetable today? Pick the period, class and subject."
              : 'Allowed until you save student attendance for this period.',
          style: AppTheme.body(size: 12, color: AppColors.ink500),
        ),
        const SizedBox(height: 14),
        if (_departments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                'No classes are set up for your campus yet.\n'
                'Ask the master to add classes to your branch.',
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 13, color: AppColors.ink500),
              ),
            ),
          )
        else ...[
        if (widget.addMode) ...[
          DropdownButtonFormField<String>(
            value: _slotKey,
            isExpanded: true,
            decoration: _dec('Period'),
            items: [
              for (final o in slotOpts)
                DropdownMenuItem(
                  value: o['value'],
                  enabled: o['disabled'] != '1',
                  child: Text(o['label']!,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(
                          size: 13,
                          color: o['disabled'] == '1'
                              ? AppColors.ink400
                              : AppColors.ink800)),
                ),
            ],
            onChanged: (v) => setState(() => _slotKey = v),
          ),
          const SizedBox(height: 12),
        ],
        CheckboxListTile(
          value: _isSubstitute,
          onChanged: (v) => setState(() => _isSubstitute = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          title: Text("This is a substitute (covering another teacher's class)",
              style: AppTheme.body(size: 13)),
        ),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          value: _departmentId,
          isExpanded: true,
          decoration: _dec('Department'),
          items: [
            for (final d in _departments)
              DropdownMenuItem(
                  value: '${d['_id']}',
                  child: Text('${d['name']}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            _departmentId = v;
            _classId = null;
            if (!_customSubject && !_subjectChoices().contains(_subject)) {
              _subject = '';
            }
          }),
        ),
        const SizedBox(height: 12),
        if (!_customSubject)
          DropdownButtonFormField<String>(
            value: subjects.contains(_subject) ? _subject : null,
            isExpanded: true,
            decoration: _dec('Subject'),
            hint: Text(_departmentId == null && _subjectsTaught.isEmpty
                ? 'Select department first'
                : 'Select a subject'),
            items: [
              for (final s in subjects)
                DropdownMenuItem(
                    value: s, child: Text(s, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _subject = v ?? ''),
          )
        else
          TextField(
            controller: _subjectCtrl,
            decoration: _dec('Subject name'),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _customSubject = !_customSubject),
            child: Text(_customSubject
                ? 'Pick from the list instead'
                : "Can't find it? Type a different subject"),
          ),
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('class-$_departmentId-${classes.length}'),
          value: classes.any((c) => '${c['_id']}' == _classId) ? _classId : null,
          isExpanded: true,
          decoration: _dec('Class'),
          hint: Text(_departmentId == null
              ? 'Select department first'
              : classes.isEmpty
                  ? 'No classes in this department'
                  : 'Select a class'),
          items: [
            for (final c in classes)
              DropdownMenuItem(
                  value: '${c['_id']}',
                  child: Text('${c['display']}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _classId = v),
        ),
        if (_departmentId != null && classes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              rawClassCount == 0
                  ? 'The server sent no classes for this department.'
                  : 'The classes for this department have no IDs, so they cannot be picked.',
              style: AppTheme.body(size: 11.5, color: AppColors.signalRed),
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _noteCtrl,
          decoration: _dec('Note (optional)'),
        ),
        ], // end of: else (departments available)
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_error, style: AppTheme.body(size: 12.5, color: AppColors.signalRed)),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: 'Cancel',
                variant: AppBtnVariant.secondary,
                onPressed: _busy ? null : () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton(
                label: _busy ? 'Saving…' : 'Save',
                icon: Icons.check_rounded,
                onPressed: _busy ? null : _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
