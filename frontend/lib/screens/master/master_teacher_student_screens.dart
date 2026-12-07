import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../services/master_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

void _snack(BuildContext context, String m, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(m), backgroundColor: error ? AppColors.signalRed : null),
  );
}

String _s(dynamic v) => v == null ? '' : v.toString();

String _date(dynamic v) {
  final d = DateTime.tryParse(_s(v));
  return d == null ? '' : DateFormat('dd MMM yyyy').format(d.toLocal());
}

Widget _kv(String k, String v) {
  if (v.trim().isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 120, child: Text(k, style: AppTheme.body(size: 12, color: AppColors.ink500))),
      Expanded(child: Text(v, style: AppTheme.body(size: 12.5, color: AppColors.ink900))),
    ]),
  );
}

Widget _card(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTheme.display(size: 14)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );

/// Renders the simple (string / number / bool) entries of a map as rows.
List<Widget> _mapRows(dynamic m) {
  if (m is! Map) return const [];
  return [
    for (final e in m.entries)
      if (e.value is String || e.value is num || e.value is bool)
        _kv(_label('${e.key}'), e.value is bool ? (e.value ? 'Yes' : 'No') : _s(e.value)),
  ];
}

String _label(String key) {
  final spaced = key.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
  return spaced.isEmpty ? key : spaced[0].toUpperCase() + spaced.substring(1);
}

/// Resolves college / branch / department names from GET /api/colleges/:id.
class _Where {
  String college = '';
  String branch = '';
  List<String> departments = [];
}

Future<_Where> _resolveWhere(String? collegeId, String? branchId, List<String> deptIds) async {
  final w = _Where();
  if (collegeId == null || collegeId.isEmpty) return w;
  try {
    final c = await MasterApi.getCollege(collegeId);
    w.college = _s(c['name']);
    for (final b in (c['branches'] as List? ?? const []).whereType<Map>()) {
      if (_s(b['_id']) == branchId) w.branch = _s(b['label']);
      for (final d in (b['departments'] as List? ?? const []).whereType<Map>()) {
        if (deptIds.contains(_s(d['_id']))) w.departments.add(_s(d['name']));
      }
    }
  } catch (_) {}
  return w;
}

// ════════════════════════════════════════════════════════════════
//  TEACHER DETAIL  (GET /api/teachers/:id, PATCH …/status, PATCH …/hod)
// ════════════════════════════════════════════════════════════════
class MasterTeacherDetailScreen extends StatefulWidget {
  final String teacherId;
  const MasterTeacherDetailScreen({super.key, required this.teacherId});

  @override
  State<MasterTeacherDetailScreen> createState() => _MasterTeacherDetailScreenState();
}

class _MasterTeacherDetailScreenState extends State<MasterTeacherDetailScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _t = {};
  _Where _where = _Where();
  bool _busy = false;
  bool _changed = false;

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
      final t = await MasterApi.getTeacher(widget.teacherId);
      final deptIds = ((t['departmentIds'] as List?) ?? const []).map((e) => _s(e)).toList();
      final w = await _resolveWhere(_s(t['collegeId']), _s(t['branchId']), deptIds);
      if (!mounted) return;
      setState(() {
        _t = t;
        _where = w;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _toggleStatus() async {
    final next = _s(_t['status']) == 'Active' ? 'Inactive' : 'Active';
    setState(() => _busy = true);
    try {
      await MasterApi.setTeacherStatus(widget.teacherId, next);
      _changed = true;
      _snack(context, '${_s(_t['name'])} is now $next.');
      await _load();
    } catch (e) {
      _snack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHod(bool v) async {
    setState(() => _busy = true);
    try {
      await MasterApi.setTeacherHod(widget.teacherId, v);
      _changed = true;
      _snack(context, v ? 'Marked as Head of Department.' : 'HOD role removed.');
      await _load();
    } catch (e) {
      _snack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        backgroundColor: AppTheme.adapt(AppColors.surface50),
        appBar: AppBar(title: Text(_loading ? 'Teacher' : _s(_t['name']))),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center),
                      ),
                    )
                  : _body(),
        ),
    );
  }

  Widget _body() {
    final t = _t;
    final active = _s(t['status']) == 'Active';
    final subjects = (t['subjectsTaught'] as List? ?? const [])
        .map((s) => s is Map ? _s(s['name'] ?? s['subject'] ?? s['title']) : _s(s))
        .where((s) => s.isNotEmpty)
        .toList();
    final docs = (t['documents'] as List? ?? const []).whereType<Map>().toList();
    final verification = t['verification'];

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _card('Overview', [
          Row(children: [
            Expanded(
              child: Text(_s(t['name']), style: AppTheme.display(size: 17)),
            ),
            AppBadge(_s(t['status']).isEmpty ? 'Active' : _s(t['status'])),
          ]),
          const SizedBox(height: 6),
          _kv('Employee ID', _s(t['employeeId'])),
          _kv('Designation', _s(t['designation'])),
          _kv('Qualification', _s(t['qualification'])),
          _kv('Email', _s(t['email'])),
          _kv('Phone', _s(t['phone'])),
          _kv('Joined', _date(t['dateOfJoining'])),
          _kv('College', _where.college),
          _kv('Branch', _where.branch),
          _kv('Departments', _where.departments.join(', ')),
        ]),
        _card('Actions', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Head of Department'),
            value: t['isHOD'] == true,
            onChanged: _busy ? null : _toggleHod,
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _toggleStatus,
              icon: Icon(active ? Icons.block_rounded : Icons.check_circle_outline_rounded, size: 18),
              label: Text(active ? 'Deactivate teacher' : 'Activate teacher'),
            ),
          ),
        ]),
        if (subjects.isNotEmpty)
          _card('Subjects taught', [
            Wrap(spacing: 6, runSpacing: 4, children: [for (final s in subjects) Chip(label: Text(s))]),
          ]),
        if (_mapRows(t['employment']).isNotEmpty) _card('Employment', _mapRows(t['employment'])),
        if (_mapRows(t['personal']).isNotEmpty) _card('Personal', _mapRows(t['personal'])),
        if (_mapRows(verification).isNotEmpty) _card('Verification', _mapRows(verification)),
        if (docs.isNotEmpty)
          _card('Documents (${docs.length})', [
            for (final d in docs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      [_s(d['name']), _s(d['category'])].where((x) => x.isNotEmpty).join(' · '),
                      style: AppTheme.body(size: 12.5, color: AppColors.ink900),
                    ),
                  ),
                  if (_s(d['status']).isNotEmpty) AppBadge(_s(d['status'])),
                ]),
              ),
          ]),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  ADD TEACHER  (POST /api/teachers — same required fields as the web form)
// ════════════════════════════════════════════════════════════════
class MasterAddTeacherScreen extends StatefulWidget {
  const MasterAddTeacherScreen({super.key});

  @override
  State<MasterAddTeacherScreen> createState() => _MasterAddTeacherScreenState();
}

class _MasterAddTeacherScreenState extends State<MasterAddTeacherScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _empId = TextEditingController();
  final _designation = TextEditingController();
  final _qualification = TextEditingController();

  List<Map<String, String>> _colleges = [];
  Map<String, dynamic> _collegeDoc = {};
  String? _collegeId;
  String? _branchId;
  final Set<String> _deptIds = {};
  bool _isHod = false;
  DateTime? _joined;

  bool _loading = true;
  bool _loadingCollege = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadColleges();
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _empId, _designation, _qualification]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadColleges() async {
    try {
      final cs = await ApiService.getColleges();
      if (!mounted) return;
      setState(() {
        _colleges = [for (final c in cs) {'id': c.id, 'name': c.name}];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _snack(context, e.toString(), error: true);
    }
  }

  Future<void> _pickCollege(String? id) async {
    setState(() {
      _collegeId = id;
      _branchId = null;
      _deptIds.clear();
      _collegeDoc = {};
      _loadingCollege = id != null;
    });
    if (id == null) return;
    try {
      final doc = await MasterApi.getCollege(id);
      if (!mounted) return;
      setState(() {
        _collegeDoc = doc;
        _loadingCollege = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingCollege = false);
      _snack(context, e.toString(), error: true);
    }
  }

  List<Map<String, dynamic>> get _branches =>
      (_collegeDoc['branches'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  List<Map<String, dynamic>> get _departments {
    final b = _branches.where((b) => _s(b['_id']) == _branchId);
    if (b.isEmpty) return const [];
    return (b.first['departments'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  Map<String, dynamic> _payload({bool link = false}) => {
        'name': _name.text.trim(),
        'email': _email.text.trim(),
        'phone': _phone.text.trim(),
        'collegeId': _collegeId,
        'branchId': _branchId,
        'departmentIds': _deptIds.toList(),
        'employeeId': _empId.text.trim(),
        'designation': _designation.text.trim(),
        'qualification': _qualification.text.trim(),
        'isHOD': _isHod,
        if (_joined != null) 'dateOfJoining': DateFormat('yyyy-MM-dd').format(_joined!),
        if (link) 'linkExistingUser': true,
      };

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_collegeId == null) return _snack(context, 'Select a college.', error: true);
    if (_branchId == null) return _snack(context, 'Select a branch.', error: true);
    if (_deptIds.isEmpty) return _snack(context, 'Select at least one department.', error: true);

    setState(() => _saving = true);
    try {
      await MasterApi.createTeacher(_payload());
      if (!mounted) return;
      _snack(context, '${_name.text.trim()} added as a teacher.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      final code = e.data?['code'];
      if (e.status == 409 && code == 'USER_EXISTS') {
        final link = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Account already exists'),
            content: const Text(
                'A user with this email or phone already exists. Add the Teacher role to the same account?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add role')),
            ],
          ),
        );
        if (link == true && mounted) {
          try {
            await MasterApi.createTeacher(_payload(link: true));
            if (!mounted) return;
            _snack(context, 'Teacher role added to the existing account.');
            Navigator.pop(context, true);
            return;
          } catch (e2) {
            if (mounted) _snack(context, e2.toString(), error: true);
          }
        }
      } else {
        _snack(context, e.message, error: true);
      }
      if (mounted) setState(() => _saving = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(context, e.toString(), error: true);
    }
  }

  Widget _field(TextEditingController c, String label, {TextInputType? type}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: c,
          keyboardType: type,
          validator: (v) => (v == null || v.trim().isEmpty) ? '$label is required' : null,
          decoration: InputDecoration(labelText: '$label *', border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Add Teacher')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _field(_name, 'Full name'),
                    _field(_email, 'Email', type: TextInputType.emailAddress),
                    _field(_phone, 'Phone', type: TextInputType.phone),
                    _field(_empId, 'Employee ID'),
                    _field(_designation, 'Designation'),
                    _field(_qualification, 'Qualification'),
                    InkWell(
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _joined ?? DateTime.now(),
                          firstDate: DateTime(1990),
                          lastDate: DateTime.now().add(const Duration(days: 365)),
                        );
                        if (d != null) setState(() => _joined = d);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'Date of joining', border: OutlineInputBorder()),
                        child: Text(_joined == null ? 'Select date' : DateFormat('dd MMM yyyy').format(_joined!)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _collegeId,
                      isExpanded: true,
                      items: [for (final c in _colleges) DropdownMenuItem(value: c['id'], child: Text(c['name']!))],
                      onChanged: _pickCollege,
                      decoration: const InputDecoration(labelText: 'College *', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    if (_loadingCollege)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else if (_collegeId != null) ...[
                      DropdownButtonFormField<String>(
                        value: _branchId,
                        isExpanded: true,
                        items: [
                          for (final b in _branches)
                            DropdownMenuItem(value: _s(b['_id']), child: Text(_s(b['label']))),
                        ],
                        onChanged: (v) => setState(() {
                          _branchId = v;
                          _deptIds.clear();
                        }),
                        decoration: const InputDecoration(labelText: 'Branch *', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      if (_branchId != null) ...[
                        Text('Departments *', style: AppTheme.body(size: 12, color: AppColors.ink500)),
                        const SizedBox(height: 4),
                        if (_departments.isEmpty)
                          Text('This branch has no departments yet — add one from the college page.',
                              style: AppTheme.body(size: 12, color: AppColors.signalRed))
                        else
                          Wrap(spacing: 8, runSpacing: 4, children: [
                            for (final d in _departments)
                              FilterChip(
                                label: Text(_s(d['name'])),
                                selected: _deptIds.contains(_s(d['_id'])),
                                onSelected: (on) => setState(() {
                                  on ? _deptIds.add(_s(d['_id'])) : _deptIds.remove(_s(d['_id']));
                                }),
                              ),
                          ]),
                      ],
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Head of Department'),
                      value: _isHod,
                      onChanged: (v) => setState(() => _isHod = v),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: _saving ? null : _submit,
                      child: _saving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Add teacher'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  STUDENT DETAIL  (GET /api/students/:id, PATCH …/status)
// ════════════════════════════════════════════════════════════════
class MasterStudentDetailScreen extends StatefulWidget {
  final String studentId;
  const MasterStudentDetailScreen({super.key, required this.studentId});

  @override
  State<MasterStudentDetailScreen> createState() => _MasterStudentDetailScreenState();
}

class _MasterStudentDetailScreenState extends State<MasterStudentDetailScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _s0 = {};
  _Where _where = _Where();
  bool _busy = false;
  bool _changed = false;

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
      final s = await ApiService.getStudentRaw(widget.studentId);
      final dept = _s(s['departmentId']);
      final w = await _resolveWhere(_s(s['collegeId']), _s(s['branchId']), dept.isEmpty ? [] : [dept]);
      if (!mounted) return;
      setState(() {
        _s0 = s;
        _where = w;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _toggleStatus() async {
    final next = _s(_s0['status']) == 'Active' ? 'Inactive' : 'Active';
    setState(() => _busy = true);
    try {
      await MasterApi.setStudentStatus(widget.studentId, next);
      _changed = true;
      _snack(context, '${_s(_s0['name'])} is now $next.');
      await _load();
    } catch (e) {
      _snack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        backgroundColor: AppTheme.adapt(AppColors.surface50),
        appBar: AppBar(title: Text(_loading ? 'Student' : _s(_s0['name']))),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center),
                      ),
                    )
                  : _body(),
        ),
    );
  }

  double _num(dynamic v) => v is num ? v.toDouble() : (double.tryParse(_s(v)) ?? 0);

  Widget _body() {
    final s = _s0;
    final active = _s(s['status']) == 'Active';

    // Fee summary (verified payments only), same rule as the student Fees screen.
    double total = 0, paid = 0;
    for (final sem in (s['fees'] as List? ?? const []).whereType<Map>()) {
      for (final it in (sem['items'] as List? ?? const []).whereType<Map>()) {
        total += _num(it['amount']);
        for (final r in (it['receipts'] as List? ?? const []).whereType<Map>()) {
          if (_s(r['status'] ?? 'Confirmed') == 'Confirmed') paid += _num(r['amount']);
        }
      }
    }
    final docs = (s['documents'] as List? ?? const []).whereType<Map>().toList();
    final fmt = NumberFormat.decimalPattern('en_IN');

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _card('Overview', [
          Row(children: [
            Expanded(child: Text(_s(s['name']), style: AppTheme.display(size: 17))),
            AppBadge(_s(s['status']).isEmpty ? 'Active' : _s(s['status'])),
          ]),
          const SizedBox(height: 6),
          _kv('Roll no.', _s(s['roll'])),
          _kv('Admission no.', _s(s['admissionNumber'])),
          _kv('Email', _s(s['email'])),
          _kv('Phone', _s(s['phone'])),
          _kv('Date of birth', _date(s['dateOfBirth'])),
          _kv('Gender', _s(s['gender'])),
          _kv('Blood group', _s(s['bloodGroup'])),
          _kv('College', _where.college),
          _kv('Branch', _where.branch),
          _kv('Department', _where.departments.join(', ')),
          _kv('Year / Semester',
              [if (s['currentYearNumber'] != null) 'Year ${s['currentYearNumber']}', if (s['currentSemesterNumber'] != null) 'Sem ${s['currentSemesterNumber']}'].join(' · ')),
        ]),
        _card('Actions', [
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _toggleStatus,
              icon: Icon(active ? Icons.block_rounded : Icons.check_circle_outline_rounded, size: 18),
              label: Text(active ? 'Deactivate student' : 'Activate student'),
            ),
          ),
        ]),
        _card('Guardian', [
          _kv('Guardian', _s(s['guardianName'])),
          _kv('Relation', _s(s['guardianRelation'])),
          _kv('Guardian phone', _s(s['guardianPhone'])),
          _kv('Father', _s(s['fatherName'])),
          _kv('Mother', _s(s['motherName'])),
          _kv('Address', _s(s['currentAddress'] ?? s['address'])),
        ]),
        _card('Academic background', [
          _kv('10th', [_s(s['tenthSchool']), if (_s(s['tenthPercentage']).isNotEmpty) '${s['tenthPercentage']}%'].where((x) => x.isNotEmpty).join(' · ')),
          _kv('12th', [_s(s['twelfthSchool']), if (_s(s['twelfthPercentage']).isNotEmpty) '${s['twelfthPercentage']}%'].where((x) => x.isNotEmpty).join(' · ')),
          _kv('Previous institution', _s(s['previousInstitution'])),
        ]),
        _card('Fees', [
          if (total <= 0)
            Text('No fee structure set.', style: AppTheme.body(size: 12.5, color: AppColors.ink500))
          else ...[
            _kv('Total', '₹${fmt.format(total.round())}'),
            _kv('Paid (verified)', '₹${fmt.format(paid.round())}'),
            _kv('Balance', '₹${fmt.format((total - paid).round())}'),
          ],
        ]),
        if (docs.isNotEmpty)
          _card('Documents (${docs.length})', [
            for (final d in docs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      [_s(d['name'] ?? d['type']), _s(d['category'])].where((x) => x.isNotEmpty).join(' · '),
                      style: AppTheme.body(size: 12.5, color: AppColors.ink900),
                    ),
                  ),
                  if (_s(d['status']).isNotEmpty) AppBadge(_s(d['status'])),
                ]),
              ),
          ]),
      ],
    );
  }
}
