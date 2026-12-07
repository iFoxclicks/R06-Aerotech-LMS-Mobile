import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'teacher_ctx.dart';

List<Map<String, dynamic>> _maps(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : <Map<String, dynamic>>[];

num _num(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;

/// A teacher's own leave: live balances, apply for leave, ask for a short
/// permission, and follow each request's approval status.
class TeacherLeaveScreen extends StatefulWidget {
  const TeacherLeaveScreen({super.key});

  @override
  State<TeacherLeaveScreen> createState() => _TeacherLeaveScreenState();
}

class _TeacherLeaveScreenState extends State<TeacherLeaveScreen> {
  String? _teacherId;
  Map<String, dynamic> _record = {};
  Map<String, String> _typeNames = {};
  List<Map<String, dynamic>> _types = [];
  bool _loading = true;
  String? _error;
  String _tab = 'Leave';

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final id = await resolveTeacherId(context);
      if (id == null) throw ApiException(message: 'Teacher profile not found.');
      _teacherId = id;
      final raw = await ApiService.getTeacherRaw(id);
      final collegeId = raw?['collegeId']?.toString();
      final r = await Future.wait([
        TeacherApi.getLeaveRecord(id),
        collegeId == null
            ? Future.value(<Map<String, dynamic>>[])
            : TeacherApi.getLeaveTypes(collegeId),
      ]);
      if (!mounted) return;
      final types = r[1] as List<Map<String, dynamic>>;
      setState(() {
        _record = r[0] as Map<String, dynamic>;
        _types = types;
        _typeNames = {for (final t in types) '${t['_id']}': '${t['name']}'};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load your leave.';
      });
    }
  }

  String _typeName(dynamic id) => _typeNames['$id'] ?? 'Leave';

  String _fmtDate(dynamic iso) {
    final d = DateTime.tryParse('$iso');
    return d == null ? '' : DateFormat('d MMM yyyy').format(d.toLocal());
  }

  Future<void> _apply() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.adapt(AppColors.surface0),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
      ),
      builder: (_) => _LeaveSheet(teacherId: _teacherId!, types: _types),
    );
    if (ok == true) {
      toast(context, 'Leave request sent');
      _boot();
    }
  }

  Future<void> _permission() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.adapt(AppColors.surface0),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
      ),
      builder: (_) => _PermissionSheet(teacherId: _teacherId!),
    );
    if (ok == true) {
      toast(context, 'Permission request sent');
      _boot();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, style: AppTheme.body(color: AppColors.signalRed)),
          const SizedBox(height: 8),
          AppButton(label: 'Retry', small: true, onPressed: _boot),
        ]),
      );
    }

    final balances = _maps(_record['balances']);
    final policies = _maps(_record['policies']);
    final leaves = _maps(_record['leaveRequests']).reversed.toList();
    final perms = _maps(_record['permissionRequests']).reversed.toList();
    final list = _tab == 'Leave' ? leaves : perms;

    return RefreshIndicator(
      onRefresh: _boot,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          const PageHeader(
            eyebrow: 'SELF',
            title: 'My Leave',
            description: 'Balances, requests and their approval status.',
          ),
          const SizedBox(height: 12),
          if (balances.isNotEmpty)
            SizedBox(
              height: 92,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final b in balances)
                    Container(
                      width: 140,
                      margin: const EdgeInsets.only(right: 10),
                      child: AppCard(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(_typeName(b['leaveTypeId']),
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: AppTheme.body(size: 12, color: AppColors.ink600)),
                            const SizedBox(height: 2),
                            Text('${_num(b['current'])}',
                                style: AppTheme.display(size: 22)),
                            Text(
                              'taken ${_num(b['taken'])}'
                              '${_allowedFor(policies, b['leaveTypeId']) != null ? ' of ${_allowedFor(policies, b['leaveTypeId'])}' : ''}',
                              style: AppTheme.body(size: 11, color: AppColors.ink500),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: AppButton(
                label: 'Apply leave',
                icon: Icons.event_available_rounded,
                onPressed: _types.isEmpty ? null : _apply,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                label: 'Permission',
                icon: Icons.schedule_rounded,
                variant: AppBtnVariant.secondary,
                onPressed: _permission,
              ),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            for (final t in const ['Leave', 'Permission'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('$t (${t == 'Leave' ? leaves.length : perms.length})'),
                  selected: _tab == t,
                  onSelected: (_) => setState(() => _tab = t),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          if (list.isEmpty)
            EmptyState(
              icon: Icons.event_note_rounded,
              title: 'No ${_tab.toLowerCase()} requests',
              subtitle: 'Requests you make will appear here.',
            )
          else
            for (final r in list) ...[
              _tab == 'Leave' ? _leaveCard(r) : _permCard(r),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  num? _allowedFor(List<Map<String, dynamic>> policies, dynamic typeId) {
    for (final p in policies) {
      if ('${p['leaveTypeId']}' == '$typeId') return _num(p['allowedLeaves']);
    }
    return null;
  }

  Widget _leaveCard(Map<String, dynamic> r) {
    final from = _fmtDate(r['fromDate']);
    final to = _fmtDate(r['toDate']);
    final status = '${r['status'] ?? 'pending'}';
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(_typeName(r['leaveTypeId']), style: AppTheme.display(size: 14.5)),
          ),
          AppBadge(status[0].toUpperCase() + status.substring(1), tone: AppColors.statusTone(status)),
        ]),
        const SizedBox(height: 4),
        Text(
          '${from == to ? from : '$from → $to'}${r['isHalfDay'] == true ? ' · Half day' : ''}',
          style: AppTheme.body(size: 12.5, color: AppColors.ink700),
        ),
        const SizedBox(height: 4),
        Text('${r['reason']}', style: AppTheme.body(size: 12.5, color: AppColors.ink600)),
      ]),
    );
  }

  Widget _permCard(Map<String, dynamic> r) {
    final status = '${r['status'] ?? 'pending'}';
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(_fmtDate(r['date']), style: AppTheme.display(size: 14.5)),
          ),
          AppBadge(status[0].toUpperCase() + status.substring(1), tone: AppColors.statusTone(status)),
        ]),
        const SizedBox(height: 4),
        Text('${r['fromTime']} – ${r['toTime']} · ${_num(r['durationMinutes'])} min',
            style: AppTheme.body(size: 12.5, color: AppColors.ink700)),
        const SizedBox(height: 4),
        Text('${r['reason']}', style: AppTheme.body(size: 12.5, color: AppColors.ink600)),
      ]),
    );
  }
}

// =========================================================================
InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );

class _LeaveSheet extends StatefulWidget {
  final String teacherId;
  final List<Map<String, dynamic>> types;
  const _LeaveSheet({required this.teacherId, required this.types});

  @override
  State<_LeaveSheet> createState() => _LeaveSheetState();
}

class _LeaveSheetState extends State<_LeaveSheet> {
  String? _typeId;
  DateTime? _from;
  DateTime? _to;
  bool _half = false;
  final _reason = TextEditingController();
  String _error = '';
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _from : _to) ?? now,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d == null) return;
    setState(() {
      if (from) {
        _from = d;
        if (_to == null || _to!.isBefore(d)) _to = d;
      } else {
        _to = d;
      }
      if (_from != null && _to != null && _from != _to) _half = false;
    });
  }

  String _fmt(DateTime? d) => d == null ? 'Select' : DateFormat('d MMM yyyy').format(d);

  Future<void> _submit() async {
    if (_typeId == null) return setState(() => _error = 'Choose a leave type.');
    if (_from == null || _to == null) return setState(() => _error = 'Choose the dates.');
    if (_reason.text.trim().isEmpty) return setState(() => _error = 'Add a reason.');
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await TeacherApi.requestLeave(
        teacherId: widget.teacherId,
        leaveTypeId: _typeId!,
        fromDate: _from!,
        toDate: _to!,
        reason: _reason.text,
        isHalfDay: _half,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException ? e.message : 'Could not send the request.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final single = _from != null && _to != null && _from == _to;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Apply for leave', style: AppTheme.display(size: 17)),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: _typeId,
                isExpanded: true,
                decoration: _dec('Leave type'),
                items: [
                  for (final t in widget.types)
                    DropdownMenuItem(value: '${t['_id']}', child: Text('${t['name']}')),
                ],
                onChanged: (v) => setState(() => _typeId = v),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickDate(true),
                    child: Text('From: ${_fmt(_from)}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickDate(false),
                    child: Text('To: ${_fmt(_to)}'),
                  ),
                ),
              ]),
              if (single)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _half,
                  onChanged: (v) => setState(() => _half = v),
                  title: Text('Half day', style: AppTheme.body(size: 14)),
                ),
              const SizedBox(height: 8),
              TextField(controller: _reason, maxLines: 3, decoration: _dec('Reason')),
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

class _PermissionSheet extends StatefulWidget {
  final String teacherId;
  const _PermissionSheet({required this.teacherId});

  @override
  State<_PermissionSheet> createState() => _PermissionSheetState();
}

class _PermissionSheetState extends State<_PermissionSheet> {
  DateTime _date = DateTime.now();
  TimeOfDay? _from;
  TimeOfDay? _to;
  final _reason = TextEditingController();
  String _error = '';
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime(bool from) async {
    final t = await showTimePicker(
      context: context,
      initialTime: (from ? _from : _to) ?? TimeOfDay.now(),
    );
    if (t == null) return;
    setState(() => from ? _from = t : _to = t);
  }

  Future<void> _submit() async {
    if (_from == null || _to == null) return setState(() => _error = 'Choose the start and end time.');
    if (_to!.hour * 60 + _to!.minute <= _from!.hour * 60 + _from!.minute) {
      return setState(() => _error = 'End time must be after the start time.');
    }
    if (_reason.text.trim().isEmpty) return setState(() => _error = 'Add a reason.');
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await TeacherApi.requestPermission(
        teacherId: widget.teacherId,
        date: _date,
        fromTime: _hhmm(_from!),
        toTime: _hhmm(_to!),
        reason: _reason.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException ? e.message : 'Could not send the request.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Request permission', style: AppTheme.display(size: 17)),
              const SizedBox(height: 4),
              Text('A short absence within the day.',
                  style: AppTheme.body(size: 12, color: AppColors.ink500)),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: now.subtract(const Duration(days: 7)),
                    lastDate: now.add(const Duration(days: 60)),
                  );
                  if (d != null) setState(() => _date = d);
                },
                child: Text('Date: ${DateFormat('d MMM yyyy').format(_date)}'),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(true),
                    child: Text('From: ${_from == null ? 'Select' : _from!.format(context)}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(false),
                    child: Text('To: ${_to == null ? 'Select' : _to!.format(context)}'),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextField(controller: _reason, maxLines: 2, decoration: _dec('Reason')),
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
