import 'package:flutter/material.dart';

import '../../models/college_model.dart';
import '../../models/student_model.dart';
import '../../models/teacher_model.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/list_page.dart';
import '../../widgets/primitives.dart';
import '../../widgets/row_card.dart';
import 'master_teacher_student_screens.dart';

/// Master-level people directories (web: Teachers, Students & Batches).
/// Data comes from GET /api/teachers and GET /api/students, optionally
/// filtered to one college with ?collegeId=.
class _PeopleDirectory<T> extends StatefulWidget {
  final String title;
  final String description;
  final IconData emptyIcon;
  final Future<List<T>> Function(String? collegeId) loader;
  final String Function(T) searchKey;
  final Widget Function(BuildContext, T, Future<void> Function() reload) itemBuilder;
  final String? addLabel;
  final Future<void> Function(Future<void> Function() reload)? onAdd;
  final String countLabel;
  final List<StatTile> Function(List<T>) extraStats;
  final bool showCollegeFilter;

  const _PeopleDirectory({
    required this.title,
    required this.description,
    required this.emptyIcon,
    required this.loader,
    required this.searchKey,
    required this.itemBuilder,
    required this.countLabel,
    required this.extraStats,
    this.addLabel,
    this.onAdd,
    this.showCollegeFilter = true,
  });

  @override
  State<_PeopleDirectory<T>> createState() => _PeopleDirectoryState<T>();
}

class _PeopleDirectoryState<T> extends State<_PeopleDirectory<T>> {
  List<College> _colleges = [];
  List<T> _items = [];
  String _collegeId = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    ApiService.getColleges().then((c) {
      if (mounted) setState(() => _colleges = c);
    }).catchError((_) {});
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.loader(_collegeId.isEmpty ? null : _collegeId);
      if (!mounted) return;
      setState(() {
        _items = items;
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

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.showCollegeFilter && _colleges.length > 1)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All colleges'),
                    selected: _collegeId.isEmpty,
                    onSelected: (_) {
                      _collegeId = '';
                      _load();
                    },
                  ),
                ),
                for (final c in _colleges)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(c.name),
                      selected: _collegeId == c.id,
                      onSelected: (_) {
                        _collegeId = c.id;
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error!,
                              textAlign: TextAlign.center,
                              style: AppTheme.body(size: 13, color: AppColors.ink500)),
                          const SizedBox(height: 10),
                          ElevatedButton(onPressed: _load, child: const Text('Retry')),
                        ]),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: AppListPage<T>(
                        eyebrow: 'Institutions',
                        title: widget.title,
                        description: widget.description,
                        stats: [
                          StatTile(label: widget.countLabel, value: '${_items.length}'),
                          ...widget.extraStats(_items),
                        ],
                        items: _items,
                        searchKey: widget.searchKey,
                        emptyIcon: widget.emptyIcon,
                        itemBuilder: (c, i) => widget.itemBuilder(c, i, _load),
                        addLabel: widget.addLabel,
                        onAdd: widget.onAdd == null ? null : () => widget.onAdd!(_load),
                      ),
                    ),
        ),
      ],
    );
  }
}

class MasterTeachersScreen extends StatelessWidget {
  const MasterTeachersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _PeopleDirectory<Teacher>(
      title: 'Teachers',
      description: 'Faculty across all colleges.',
      emptyIcon: Icons.badge_outlined,
      countLabel: 'Teachers',
      loader: (collegeId) => ApiService.getTeachers(collegeId: collegeId),
      searchKey: (t) => '${t.name} ${t.employeeId ?? ''} ${t.dept}',
      extraStats: (list) => [
        StatTile(
          label: 'Active',
          value: '${list.where((t) => t.status == 'Active').length}',
          valueColor: AppColors.signalGreen,
        ),
      ],
      addLabel: 'Add Teacher',
      onAdd: (reload) async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MasterAddTeacherScreen()));
        await reload();
      },
      itemBuilder: (ctx, t, reload) => RowCard(
        onTap: () async {
          await Navigator.of(ctx).push(
            MaterialPageRoute(builder: (_) => MasterTeacherDetailScreen(teacherId: t.id)),
          );
          await reload();
        },
        title: t.name,
        subtitle: [
          if ((t.employeeId ?? '').isNotEmpty) t.employeeId!,
          if ((t.designation ?? '').isNotEmpty) t.designation!,
          if (t.dept.isNotEmpty) t.dept,
        ].join(' · '),
        trailing: AppBadge(t.status),
      ),
    );
  }
}

/// Students enrolled in one batch — reached by tapping a batch card on the
/// "Students & Batches" screen. The backend GET /api/students accepts
/// collegeId/branchId/departmentId/batchId filters.
class MasterBatchStudentsScreen extends StatelessWidget {
  final String collegeId;
  final String branchId;
  final String departmentId;
  final String batchId;
  final String batchLabel;

  const MasterBatchStudentsScreen({
    super.key,
    required this.collegeId,
    required this.branchId,
    required this.departmentId,
    required this.batchId,
    required this.batchLabel,
  });

  @override
  Widget build(BuildContext context) {
    return _PeopleDirectory<Student>(
      title: batchLabel,
      description: 'Students enrolled in $batchLabel.',
      emptyIcon: Icons.groups_outlined,
      countLabel: 'Students',
      showCollegeFilter: false,
      loader: (_) => ApiService.getStudents(
        collegeId: collegeId,
        branchId: branchId,
        departmentId: departmentId,
        batchId: batchId,
      ),
      searchKey: (s) => '${s.name} ${s.roll} ${s.dept}',
      extraStats: (list) => [
        StatTile(
          label: 'Active',
          value: '${list.where((s) => s.status == 'Active').length}',
          valueColor: AppColors.signalGreen,
        ),
      ],
      itemBuilder: (ctx, s, reload) => RowCard(
        onTap: () async {
          await Navigator.of(ctx).push(
            MaterialPageRoute(builder: (_) => MasterStudentDetailScreen(studentId: s.id)),
          );
          await reload();
        },
        title: s.name,
        subtitle: [
          if (s.roll.isNotEmpty) s.roll,
          if (s.dept.isNotEmpty) s.dept,
        ].join(' · '),
        trailing: AppBadge(s.status),
      ),
    );
  }
}
