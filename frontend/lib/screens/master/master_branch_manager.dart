import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../services/master_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Branch + department management for one branch of a college — the mobile
/// version of the web CollegeDetail actions (branch status / delete, and
/// add / edit / status / delete department).
/// Returns true from the sheet when anything changed so the caller can refresh.
Future<bool> showBranchManager(
  BuildContext context, {
  required String collegeId,
  required String branchId,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _BranchManager(collegeId: collegeId, branchId: branchId),
  );
  return changed == true;
}

class _BranchManager extends StatefulWidget {
  final String collegeId;
  final String branchId;
  const _BranchManager({required this.collegeId, required this.branchId});

  @override
  State<_BranchManager> createState() => _BranchManagerState();
}

class _BranchManagerState extends State<_BranchManager> {
  Map<String, dynamic> _branch = {};
  List<Map<String, String>> _courses = [];
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _s(dynamic v) => v == null ? '' : v.toString();

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(m), backgroundColor: error ? AppColors.signalRed : null),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Future.wait([
        MasterApi.getCollege(widget.collegeId),
        ApiService.getCourses(),
      ]);
      final college = res[0] as Map<String, dynamic>;
      final branches = (college['branches'] as List? ?? const []).whereType<Map>();
      final match = branches.where((b) => _s(b['_id']) == widget.branchId);
      final courses = (res[1] as List)
          .whereType<Map>()
          .map<Map<String, String>>((c) => {'id': _s(c['_id'] ?? c['id']), 'name': _s(c['name'] ?? c['title'])})
          .toList();
      if (!mounted) return;
      setState(() {
        _branch = match.isEmpty ? {} : match.first.cast<String, dynamic>();
        _courses = courses;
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

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<void> Function() job, String done, {bool reload = true}) async {
    setState(() => _busy = true);
    try {
      await job();
      _changed = true;
      _snack(done);
      if (reload) await _load();
    } catch (e) {
      _snack(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleBranch() async {
    final next = _s(_branch['status']) == 'Inactive' ? 'Active' : 'Inactive';
    if (!await _confirm('${next == 'Inactive' ? 'Deactivate' : 'Activate'} this branch?', _s(_branch['label']),
        next == 'Inactive' ? 'Deactivate' : 'Activate')) {
      return;
    }
    await _run(() => MasterApi.setBranchStatus(widget.collegeId, widget.branchId, next), 'Branch is now $next.');
  }

  Future<void> _deleteBranch() async {
    if (!await _confirm('Delete branch?', 'This permanently removes ${_s(_branch['label'])} and its departments.',
        'Delete')) {
      return;
    }
    setState(() => _busy = true);
    try {
      await MasterApi.deleteBranch(widget.collegeId, widget.branchId);
      _snack('Branch deleted.');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _snack(e.toString(), error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDepartment({Map<String, dynamic>? dept}) async {
    final name = TextEditingController(text: dept == null ? '' : _s(dept['name']));
    String? courseId;
    if (dept != null) {
      final c = dept['courseId'];
      courseId = c is Map ? _s(c['_id']) : _s(c);
      if (courseId.isEmpty) courseId = null;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(dept == null ? 'Add department' : 'Edit department'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Department name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: courseId,
                isExpanded: true,
                items: [for (final c in _courses) DropdownMenuItem(value: c['id'], child: Text(c['name'] ?? ''))],
                onChanged: (v) => setD(() => courseId = v),
                decoration: const InputDecoration(labelText: 'Course', border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                if (name.text.trim().isEmpty || courseId == null) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    name.dispose();
    if (saved != true || courseId == null) return;
    final cid = courseId!;
    if (dept == null) {
      await _run(() => MasterApi.addDepartment(widget.collegeId, widget.branchId, name: n, courseId: cid),
          'Department added.');
    } else {
      await _run(
        () => MasterApi.updateDepartment(widget.collegeId, widget.branchId, _s(dept['_id']), name: n, courseId: cid),
        'Department updated.',
      );
    }
  }

  Future<void> _toggleDepartment(Map<String, dynamic> d) async {
    final next = _s(d['status']) == 'Inactive' ? 'Active' : 'Inactive';
    await _run(
      () => MasterApi.setDepartmentStatus(widget.collegeId, widget.branchId, _s(d['_id']), next),
      '${_s(d['name'])} is now $next.',
    );
  }

  Future<void> _deleteDepartment(Map<String, dynamic> d) async {
    if (!await _confirm('Delete ${_s(d['name'])}?', 'This removes the department and its batches.', 'Delete')) return;
    await _run(
      () => MasterApi.deleteDepartment(widget.collegeId, widget.branchId, _s(d['_id'])),
      'Department deleted.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: _loading
          ? const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
          : _error != null
              ? SizedBox(height: 200, child: Center(child: Text(_error!, textAlign: TextAlign.center)))
              : _content(),
    );
  }

  Widget _content() {
    final depts = (_branch['departments'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final inactive = _s(_branch['status']) == 'Inactive';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(_s(_branch['label']), style: AppTheme.display(size: 17))),
          AppBadge(inactive ? 'Inactive' : 'Active'),
          IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context, _changed),
          ),
        ]),
        Text(
          [_s(_branch['address']), _s(_branch['city']), _s(_branch['state']), _s(_branch['pincode'])]
              .where((x) => x.isNotEmpty)
              .join(', '),
          style: AppTheme.body(size: 12, color: AppColors.ink500),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          OutlinedButton(
            onPressed: _busy ? null : _toggleBranch,
            child: Text(inactive ? 'Activate branch' : 'Deactivate branch'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : _deleteBranch,
            child: const Text('Delete branch', style: TextStyle(color: AppColors.signalRed)),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text('Departments (${depts.length})', style: AppTheme.display(size: 14))),
          TextButton.icon(
            onPressed: _busy ? null : () => _editDepartment(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add'),
          ),
        ]),
        Flexible(
          child: depts.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('No departments yet.', style: AppTheme.body(size: 13, color: AppColors.ink500)),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in depts)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_s(d['name'])),
                        subtitle: Text(
                          [
                            (d['courseId'] is Map) ? _s((d['courseId'] as Map)['name']) : '',
                            '${(d['batches'] as List?)?.length ?? 0} batches',
                          ].where((x) => x.isNotEmpty).join(' · '),
                        ),
                        leading: AppBadge(_s(d['status']).isEmpty ? 'Active' : _s(d['status'])),
                        trailing: PopupMenuButton<String>(
                          enabled: !_busy,
                          onSelected: (v) {
                            if (v == 'edit') _editDepartment(dept: d);
                            if (v == 'status') _toggleDepartment(d);
                            if (v == 'delete') _deleteDepartment(d);
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(
                              value: 'status',
                              child: Text(_s(d['status']) == 'Inactive' ? 'Activate' : 'Deactivate'),
                            ),
                            const PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
