import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Mobile version of the web AddCollegeModal. Posts to POST /api/colleges with
/// the same payload, and enforces the same required fields as the backend:
/// name, type, affiliation, head-office address/city/state/pincode,
/// a director and at least one course.
class AddCollegeScreen extends StatefulWidget {
  const AddCollegeScreen({super.key});

  @override
  State<AddCollegeScreen> createState() => _AddCollegeScreenState();
}

class _AddCollegeScreenState extends State<AddCollegeScreen> {
  static const _types = ['Arts College', 'Engineering College', 'University Campus', 'Polytechnic'];
  static const _affiliations = [
    'AICTE', 'UGC', 'DGCA', 'State University', 'Autonomous', 'Deemed University', 'NCTE', 'Other'
  ];
  static const _months = ['April', 'May', 'June', 'July', 'August', 'September'];

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _legal = TextEditingController();
  final _approval = TextEditingController();
  final _gstin = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _pincode = TextEditingController();
  final _adminName = TextEditingController();
  final _adminEmail = TextEditingController();
  final _adminPhone = TextEditingController();
  final _strength = TextEditingController();
  final _billName = TextEditingController();
  final _billEmail = TextEditingController();

  String _type = _types.first;
  String _affiliation = _affiliations.first;
  String _month = 'June';
  bool _headOfficeIsBranch = true;
  String? _directorId;
  final Set<String> _courseIds = {};

  List<Map<String, String>> _directors = [];
  List<Map<String, String>> _courses = [];
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    for (final c in [
      _name, _legal, _approval, _gstin, _address, _city, _state, _pincode,
      _adminName, _adminEmail, _adminPhone, _strength, _billName, _billEmail,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final res = await Future.wait([ApiService.getDirectors(), ApiService.getCourses()]);
      if (!mounted) return;
      final directors = (res[0] as List)
          .map<Map<String, String>>((d) => {'id': '${d.id}', 'name': '${d.name}'})
          .toList();
      final courses = (res[1] as List)
          .whereType<Map>()
          .map<Map<String, String>>((c) => {
                'id': '${c['_id'] ?? c['id']}',
                'name': '${c['name'] ?? c['title'] ?? 'Course'}',
              })
          .toList();
      setState(() {
        _directors = directors;
        _courses = courses;
        if (courses.length == 1) _courseIds.add(courses.first['id']!);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  String? _required(String? v, String label) =>
      (v == null || v.trim().isEmpty) ? '$label is required' : null;

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_directorId == null) {
      _snack('Select a director for this college.');
      return;
    }
    if (_courseIds.isEmpty) {
      _snack('Select at least one course.');
      return;
    }
    final auth = context.read<AuthState>();
    final userId = (auth.user?['id'] ?? auth.user?['_id'] ?? '').toString();

    setState(() => _saving = true);
    try {
      final created = await ApiService.createCollege({
        'name': _name.text.trim(),
        'legalName': _legal.text.trim(),
        'type': _type,
        'affiliation': _affiliation,
        'approvalNumber': _approval.text.trim(),
        'gstin': _gstin.text.trim(),
        'headOfficeAddress': _address.text.trim(),
        'city': _city.text.trim(),
        'state': _state.text.trim(),
        'pincode': _pincode.text.trim(),
        'headOfficeIsBranch': _headOfficeIsBranch,
        'directorId': _directorId,
        'adminName': _adminName.text.trim(),
        'adminEmail': _adminEmail.text.trim(),
        'adminPhone': _adminPhone.text.trim(),
        'courseIds': _courseIds.toList(),
        'studentStrength': _strength.text.trim(),
        'academicStartMonth': _month,
        'billingContactName': _billName.text.trim(),
        'billingEmail': _billEmail.text.trim(),
        'userId': userId,
      });
      if (!mounted) return;
      _snack('${created.name} added successfully.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(e.toString(), error: true);
    }
  }

  void _snack(String m, {bool error = false}) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(m), backgroundColor: error ? AppColors.signalRed : null),
      );

  Widget _field(TextEditingController c, String label,
      {bool required = false, TextInputType? type, int? maxLength}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        maxLength: maxLength,
        validator: required ? (v) => _required(v, label) : null,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          border: const OutlineInputBorder(),
          counterText: '',
        ),
      ),
    );
  }

  Widget _drop(String label, String value, List<String> items, ValueChanged<String> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        items: [for (final i in items) DropdownMenuItem(value: i, child: Text(i))],
        onChanged: (v) => onChanged(v ?? value),
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }

  Widget _heading(String t) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 10),
        child: Text(t, style: AppTheme.display(size: 15)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Add College')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_loadError!, textAlign: TextAlign.center),
                    ),
                  )
                : Form(
                    key: _form,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _heading('Institution'),
                        _field(_name, 'College name', required: true),
                        _field(_legal, 'Legal name'),
                        _drop('Institution type', _type, _types, (v) => setState(() => _type = v)),
                        _drop('Affiliation', _affiliation, _affiliations, (v) => setState(() => _affiliation = v)),
                        _field(_approval, 'Approval number'),
                        _field(_gstin, 'GSTIN'),
                        _heading('Head office'),
                        _field(_address, 'Address', required: true),
                        _field(_city, 'City', required: true),
                        _field(_state, 'State', required: true),
                        _field(_pincode, 'Pincode', required: true, type: TextInputType.number, maxLength: 6),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Head office is also a branch'),
                          value: _headOfficeIsBranch,
                          onChanged: (v) => setState(() => _headOfficeIsBranch = v),
                        ),
                        _heading('Director'),
                        DropdownButtonFormField<String>(
                          value: _directorId,
                          isExpanded: true,
                          items: [
                            for (final d in _directors)
                              DropdownMenuItem(value: d['id'], child: Text(d['name'] ?? '')),
                          ],
                          onChanged: (v) => setState(() => _directorId = v),
                          decoration: const InputDecoration(
                              labelText: 'Assign director *', border: OutlineInputBorder()),
                        ),
                        if (_directors.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('No directors yet — create a director first.',
                                style: AppTheme.body(size: 11.5, color: AppColors.signalRed)),
                          ),
                        const SizedBox(height: 12),
                        _heading('College admin contact'),
                        _field(_adminName, 'Admin name'),
                        _field(_adminEmail, 'Admin email', type: TextInputType.emailAddress),
                        _field(_adminPhone, 'Admin phone', type: TextInputType.phone),
                        _heading('Courses *'),
                        if (_courses.isEmpty)
                          Text('No courses available. Create one in Course Builder (web) first.',
                              style: AppTheme.body(size: 12, color: AppColors.signalRed))
                        else
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final c in _courses)
                                FilterChip(
                                  label: Text(c['name']!),
                                  selected: _courseIds.contains(c['id']),
                                  onSelected: (on) => setState(() {
                                    on ? _courseIds.add(c['id']!) : _courseIds.remove(c['id']);
                                  }),
                                ),
                            ],
                          ),
                        const SizedBox(height: 12),
                        _field(_strength, 'Student strength', type: TextInputType.number),
                        _drop('Academic year starts', _month, _months, (v) => setState(() => _month = v)),
                        _heading('Billing'),
                        _field(_billName, 'Billing contact name'),
                        _field(_billEmail, 'Billing email', type: TextInputType.emailAddress),
                        const SizedBox(height: 8),
                        ElevatedButton(
                          onPressed: _saving ? null : _submit,
                          child: _saving
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Text('Add college'),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}
