import 'package:flutter/material.dart';

import '../../models/college_model.dart';
import '../../services/api_service.dart';
import '../../services/master_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'master_people_screens.dart';

// ════════════════════════════════════════════════════════════════
//  STUDENTS & BATCHES — mobile port of the web MasterBatches page.
//  Batches are grouped by department name across every college; batches
//  sharing a label (e.g. "Batch 2026-2029") are merged into one card.
// ════════════════════════════════════════════════════════════════

const _deptColors = [
  Color(0xFF3FAE6A),
  Color(0xFFC9973A),
  Color(0xFF5B7FD6),
  Color(0xFFD17A9C),
  Color(0xFF4FB3A8),
  Color(0xFFA879D6),
];

String _s(dynamic v) => v == null ? '' : v.toString();

List<Map<String, dynamic>> _maps(dynamic v) =>
    (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

/// One concrete college/branch/dept/batch a merged card stands for.
class _BatchSource {
  final String collegeId, branchId, departmentId, batchId;
  final String collegeName, branchLabel;
  const _BatchSource({
    required this.collegeId,
    required this.branchId,
    required this.departmentId,
    required this.batchId,
    required this.collegeName,
    required this.branchLabel,
  });
}

class _BatchEntry {
  final String id, label;
  final int startYear;
  int studentCount = 0;
  final List<_BatchSource> sources = [];
  _BatchEntry({required this.id, required this.label, required this.startYear});
}

class _DeptGroup {
  final String deptName;
  final List<_BatchEntry> batches;
  _DeptGroup(this.deptName, this.batches);
}

/// Port of the web groupedByDept memo: dept name -> batch label -> merged entry.
List<_DeptGroup> _groupBatches(List<College> colleges) {
  final deptGroups = <String, Map<String, _BatchEntry>>{};

  for (final college in colleges) {
    for (final b in _maps(college.branches)) {
      for (final dept in _maps(b['departments'])) {
        for (final batch in _maps(dept['batches'])) {
          var studentCount = 0;
          for (final sec in _maps(batch['sections'])) {
            for (final cls in _maps(sec['classes'])) {
              final st = cls['students'];
              studentCount += st is num ? st.toInt() : (st is List ? st.length : 0);
            }
          }

          final deptName = _s(dept['name']);
          if (deptName.isEmpty) continue;
          final batchMap = deptGroups.putIfAbsent(deptName, () => {});
          final key = _s(batch['label']);

          final merged = batchMap.putIfAbsent(
            key,
            () => _BatchEntry(
              id: '$deptName-$key',
              label: key,
              startYear: (batch['startYear'] as num?)?.toInt() ?? 0,
            ),
          );
          merged.studentCount += studentCount;
          merged.sources.add(_BatchSource(
            collegeId: _s(college.id),
            branchId: _s(b['_id']),
            departmentId: _s(dept['_id']),
            batchId: _s(batch['_id']),
            collegeName: college.name,
            branchLabel: _s(b['label']),
          ));
        }
      }
    }
  }

  final groups = deptGroups.entries.map((e) {
    final batches = e.value.values.toList()
      ..sort((a, b) => b.startYear.compareTo(a.startYear));
    return _DeptGroup(e.key, batches);
  }).toList();
  groups.sort((a, b) => a.deptName.compareTo(b.deptName));
  return groups;
}

class MasterBatchesScreen extends StatefulWidget {
  const MasterBatchesScreen({super.key});

  @override
  State<MasterBatchesScreen> createState() => _MasterBatchesScreenState();
}

class _MasterBatchesScreenState extends State<MasterBatchesScreen> {
  List<College> _colleges = [];
  bool _loading = true;
  bool _addingAll = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final colleges = await ApiService.getColleges();
      if (!mounted) return;
      setState(() {
        _colleges = colleges;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  List<_DeptGroup> get _groups => _groupBatches(_colleges);

  int get _totalBatches =>
      _groups.fold(0, (sum, g) => sum + g.batches.fold(0, (s, b) => s + b.sources.length));
  int get _totalStudents =>
      _groups.fold(0, (sum, g) => sum + g.batches.fold(0, (s, b) => s + b.studentCount));

  // ── Add Batch ─────────────────────────────────────────────────

  Future<void> _createBatch(_BatchSource src, int startYear, int durationYears) async {
    try {
      await MasterApi.addBatch(
        src.collegeId,
        src.branchId,
        src.departmentId,
        startYear: startYear,
        durationYears: durationYears,
      );
      if (!mounted) return;
      toast(context, 'Batch $startYear–${startYear + durationYears} created.');
      await _load();
    } catch (e) {
      if (!mounted) return;
      toast(context, e.toString(), success: false);
    }
  }

  /// Web "Add This Year for All Depts": posts a 3-year batch for the current
  /// admission year into every department of every college/branch. The
  /// backend no-ops on duplicates, so re-running is safe.
  Future<void> _addCurrentYearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add batch for all departments?'),
        content: Text(
          'Creates a ${DateTime.now().year}–${DateTime.now().year + 3} batch '
          '(3 years) in every department of every college and branch. '
          'Departments that already have this batch are skipped.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _addingAll = true);
    final year = DateTime.now().year;
    var attempted = 0;
    var failed = 0;
    for (final college in _colleges) {
      for (final b in _maps(college.branches)) {
        for (final dept in _maps(b['departments'])) {
          final cid = _s(college.id), bid = _s(b['_id']), did = _s(dept['_id']);
          if (cid.isEmpty || bid.isEmpty || did.isEmpty) continue;
          attempted++;
          try {
            await MasterApi.addBatch(cid, bid, did,
                startYear: year, durationYears: 3, autoCreated: true);
          } catch (_) {
            failed++;
          }
        }
      }
    }
    if (!mounted) return;
    setState(() => _addingAll = false);
    toast(
      context,
      failed == 0
          ? 'Done — processed $attempted departments.'
          : 'Done — $attempted departments processed, $failed failed.',
      success: failed == 0,
    );
    await _load();
  }

  // ── Navigation ────────────────────────────────────────────────

  void _openBatch(_BatchEntry batch) {
    if (batch.sources.length == 1) {
      _openSource(batch.sources.first, batch.label);
      return;
    }
    // Merged batch spanning several colleges — let the user pick one.
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text('${batch.label} — ${batch.sources.length} colleges',
                  style: AppTheme.display(size: 15)),
            ),
            for (final src in batch.sources)
              ListTile(
                leading: const Icon(Icons.apartment_rounded),
                title: Text(src.collegeName),
                subtitle: Text(src.branchLabel),
                onTap: () {
                  Navigator.pop(ctx);
                  _openSource(src, batch.label);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _openSource(_BatchSource src, String label) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: MasterBatchStudentsScreen(
            collegeId: src.collegeId,
            branchId: src.branchId,
            departmentId: src.departmentId,
            batchId: src.batchId,
            batchLabel: label,
          ),
        ),
      ),
    ));
  }

  // ── Build ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final groups = _groups;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PageHeader(
            eyebrow: 'Academics',
            title: 'Students & Batches',
            description:
                'Batch-wise view of students, grouped by department across every college.',
            action: _buildAddMenu(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Batches',
                    value: '$_totalBatches',
                    icon: Icons.layers_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    label: 'Students',
                    value: '$_totalStudents',
                    icon: Icons.groups_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    label: 'Departments',
                    value: '${groups.length}',
                    icon: Icons.account_tree_rounded,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (groups.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('No batches found yet.'),
            )
          else
            for (var gi = 0; gi < groups.length; gi++) _buildDeptSection(groups[gi], gi),
        ],
      ),
    );
  }

  Widget _buildDeptSection(_DeptGroup group, int index) {
    final color = _deptColors[index % _deptColors.length];
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(group.deptName, style: AppTheme.display(size: 15)),
          ),
          const SizedBox(height: 10),
          for (final batch in group.batches)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: _BatchCard(
                batch: batch,
                color: color,
                onTap: () => _openBatch(batch),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAddMenu() {
    return PopupMenuButton<String>(
      enabled: !_addingAll,
      onSelected: (v) {
        if (v == 'one') {
          _addOneBatchFlow();
        } else if (v == 'allyear') {
          _addCurrentYearAll();
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'one',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.event_available_rounded, size: 18),
            title: Text('Add One Batch'),
          ),
        ),
        PopupMenuItem(
          value: 'allyear',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.layers_rounded, size: 18),
            title: Text('Add This Year for All Depts'),
          ),
        ),
      ],
      child: AppButton(
        label: _addingAll ? 'Adding…' : 'Add Batch',
        small: true,
        icon: Icons.add_rounded,
        onPressed: null, // PopupMenuButton handles the tap via its child
      ),
    );
  }

  /// Two-step flow matching the web: pick college → branch → department,
  /// then choose admission year + duration and create.
  Future<void> _addOneBatchFlow() async {
    final src = await showDialog<_BatchSource>(
      context: context,
      builder: (_) => _PickDeptDialog(colleges: _colleges),
    );
    if (src == null || !mounted) return;

    final result = await showDialog<List<int>>(
      context: context,
      builder: (_) => _AddBatchDialog(
        collegeName: src.collegeName,
        branchLabel: src.branchLabel,
        departmentName: _deptNameFor(src),
      ),
    );
    if (result == null || !mounted) return;
    await _createBatch(src, result[0], result[1]);
  }

  String _deptNameFor(_BatchSource src) {
    for (final college in _colleges) {
      if (_s(college.id) != src.collegeId) continue;
      for (final b in _maps(college.branches)) {
        if (_s(b['_id']) != src.branchId) continue;
        for (final d in _maps(b['departments'])) {
          if (_s(d['_id']) == src.departmentId) return _s(d['name']);
        }
      }
    }
    return '';
  }
}

// ── Batch card ──────────────────────────────────────────────────

class _BatchCard extends StatelessWidget {
  final _BatchEntry batch;
  final Color color;
  final VoidCallback onTap;
  const _BatchCard({required this.batch, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.school_rounded, size: 19, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(batch.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.display(size: 14)),
                    const SizedBox(height: 2),
                    Text(
                      batch.sources.length > 1
                          ? '${batch.sources.length} colleges'
                          : '${batch.sources.first.collegeName} · ${batch.sources.first.branchLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 20, color: AppTheme.adaptText(AppColors.ink400)),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.ink500.withOpacity(0.08))),
            ),
            child: Row(
              children: [
                Icon(Icons.groups_rounded,
                    size: 14, color: AppTheme.adaptText(AppColors.ink500)),
                const SizedBox(width: 5),
                Text('${batch.studentCount} students',
                    style: AppTheme.body(size: 12, color: AppColors.ink600)),
                const Spacer(),
                AppBadge('${batch.startYear}'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Pick college → branch → department ──────────────────────────

class _PickDeptDialog extends StatefulWidget {
  final List<College> colleges;
  const _PickDeptDialog({required this.colleges});

  @override
  State<_PickDeptDialog> createState() => _PickDeptDialogState();
}

class _PickDeptDialogState extends State<_PickDeptDialog> {
  String? _collegeId;
  String? _branchId;
  String? _deptId;

  College? get _college =>
      widget.colleges.where((c) => c.id == _collegeId).firstOrNull;
  Map<String, dynamic>? get _branch => _maps(_college?.branches)
      .where((b) => _s(b['_id']) == _branchId)
      .firstOrNull;
  Map<String, dynamic>? get _dept => _maps(_branch?['departments'])
      .where((d) => _s(d['_id']) == _deptId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    _collegeId = widget.colleges.isEmpty ? null : widget.colleges.first.id;
    _resetBranch();
  }

  void _resetBranch() {
    final branches = _maps(_college?.branches);
    _branchId = branches.isEmpty ? null : _s(branches.first['_id']);
    _resetDept();
  }

  void _resetDept() {
    final depts = _maps(_branch?['departments']);
    _deptId = depts.isEmpty ? null : _s(depts.first['_id']);
  }

  @override
  Widget build(BuildContext context) {
    final branches = _maps(_college?.branches);
    final depts = _maps(_branch?['departments']);
    final college = _college;
    final branch = _branch;
    final dept = _dept;

    return AlertDialog(
      title: const Text('Add Batch'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _collegeId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'College'),
              items: [
                for (final c in widget.colleges)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) {
                setState(() {
                  _collegeId = v;
                  _resetBranch();
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _branchId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Branch'),
              items: [
                for (final b in branches)
                  DropdownMenuItem(value: _s(b['_id']), child: Text(_s(b['label']))),
              ],
              onChanged: (v) {
                setState(() {
                  _branchId = v;
                  _resetDept();
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _deptId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Department'),
              items: [
                for (final d in depts)
                  DropdownMenuItem(value: _s(d['_id']), child: Text(_s(d['name']))),
              ],
              onChanged: (v) => setState(() => _deptId = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: (college == null || branch == null || dept == null)
              ? null
              : () => Navigator.pop(
                    context,
                    _BatchSource(
                      collegeId: college.id,
                      branchId: _s(branch['_id']),
                      departmentId: _s(dept['_id']),
                      batchId: '',
                      collegeName: college.name,
                      branchLabel: _s(branch['label']),
                    ),
                  ),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

// ── Admission year + duration ──────────────────────────────────

class _AddBatchDialog extends StatefulWidget {
  final String collegeName;
  final String branchLabel;
  final String departmentName;
  const _AddBatchDialog({
    required this.collegeName,
    required this.branchLabel,
    required this.departmentName,
  });

  @override
  State<_AddBatchDialog> createState() => _AddBatchDialogState();
}

class _AddBatchDialogState extends State<_AddBatchDialog> {
  late final TextEditingController _year =
      TextEditingController(text: '${DateTime.now().year}');
  int _duration = 3;

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final year = int.tryParse(_year.text) ?? DateTime.now().year;
    return AlertDialog(
      title: const Text('Add Batch'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [widget.collegeName, widget.branchLabel, widget.departmentName]
                .where((e) => e.isNotEmpty)
                .join(' · '),
            style: AppTheme.body(size: 12, color: AppColors.ink500),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _year,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Admission Year',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _duration,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Course Duration'),
            items: const [
              DropdownMenuItem(value: 2, child: Text('2 years')),
              DropdownMenuItem(value: 3, child: Text('3 years')),
              DropdownMenuItem(value: 4, child: Text('4 years')),
            ],
            onChanged: (v) => setState(() => _duration = v ?? 3),
          ),
          const SizedBox(height: 10),
          Text(
            'This will create Batch $year–${year + _duration} '
            '${widget.departmentName.isEmpty ? '' : 'for ${widget.departmentName}.'}',
            style: AppTheme.body(size: 12, color: AppColors.ink500),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, [year, _duration]),
          child: const Text('Create Batch'),
        ),
      ],
    );
  }
}
