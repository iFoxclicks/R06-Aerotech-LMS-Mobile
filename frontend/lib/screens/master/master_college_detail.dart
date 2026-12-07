import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../models/college_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/list_page.dart';
import '../../widgets/row_card.dart';
import 'add_branch_screen.dart';
import 'master_branch_manager.dart';

/// Read-only college detail + branch list, reached by tapping a college on
/// the Master Colleges screen. Mirrors the *viewing* half of the web app's
/// CollegeDetail page (branches, departments/batches counts, staff/student
/// counts scoped to this college) — the web page's full CRUD console (edit
/// departments, manage shifts/semesters, deactivate/delete) is a much larger
/// surface and is intentionally out of scope here; only "Add Branch" (already
/// stubbed in the mobile Colleges list) is wired up.
class MasterCollegeDetail extends StatefulWidget {
  final String collegeId;
  const MasterCollegeDetail({super.key, required this.collegeId});

  @override
  State<MasterCollegeDetail> createState() => _MasterCollegeDetailState();
}

class _MasterCollegeDetailState extends State<MasterCollegeDetail> {
  College? college;
  int studentCount = 0;
  int staffCount = 0;
  bool isLoading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      isLoading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        ApiService.getCollegeById(widget.collegeId),
        ApiService.getStudents(collegeId: widget.collegeId),
        ApiService.getTeachers(collegeId: widget.collegeId),
      ]);
      if (!mounted) return;
      setState(() {
        college = results[0] as College;
        studentCount = (results[1] as List).length;
        staffCount = (results[2] as List).length;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching college detail: $e');
      if (!mounted) return;
      setState(() {
        isLoading = false;
        error = 'Could not load this college right now. Pull down to retry.';
      });
    }
  }

  /// College.branches is raw JSON (List<dynamic>) — safely cast each entry
  /// to a Map so we can read label/city/state/status/departments.
  List<Map<String, dynamic>> get _branches {
    final raw = college?.branches ?? [];
    return raw
        .whereType<Map>()
        .map((b) => b.map((k, v) => MapEntry(k.toString(), v)))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null || college == null) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            const SizedBox(height: 80),
            Icon(Icons.wifi_off_rounded, size: 40, color: AppTheme.adaptText(AppColors.ink400)),
            const SizedBox(height: 12),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  error ?? 'College not found.',
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 13, color: AppColors.ink500),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final c = college!;
    final branches = _branches;

    return AppListPage<Map<String, dynamic>>(
      eyebrow: c.type.isNotEmpty ? c.type : 'Institution',
      title: c.name,
      description: '${c.headOfficeCity}, ${c.headOfficeState} · ${c.affiliation}',
      stats: [
        StatTile(label: 'Branches', value: '${branches.length}'),
        StatTile(label: 'Students', value: '$studentCount'),
        StatTile(label: 'Staff', value: '$staffCount'),
        StatTile(label: 'Status', value: c.status),
      ],
      items: branches,
      searchKey: (b) => (b['label'] as String?) ?? '',
      emptyIcon: Icons.apartment_outlined,
      addLabel: 'Add Branch',
      onAdd: () async {
        final updated = await Navigator.of(context).push<College>(
          MaterialPageRoute(builder: (_) => AddBranchScreen(college: c)),
        );
        if (updated != null) {
          setState(() => college = updated);
        }
      },
      itemBuilder: (ctx, b) {
        final depts = (b['departments'] as List?)?.whereType<Map>().toList() ?? [];
        final batchCount = depts.fold<int>(
          0,
          (sum, d) => sum + ((d['batches'] as List?)?.length ?? 0),
        );
        return RowCard(
          title: (b['label'] as String?) ?? '',
          subtitle: '${b['city'] ?? ''}, ${b['state'] ?? ''} · ${depts.length} depts · $batchCount batches',
          useAvatar: false,
          leadingIcon: Icons.apartment_rounded,
          trailing: AppBadge((b['status'] as String?) ?? 'Active'),
          // Tap to manage: branch status / delete, and department add / edit / status / delete.
          onTap: () async {
            await showBranchManager(
              ctx,
              collegeId: widget.collegeId,
              branchId: '${b['_id'] ?? ''}',
            );
            if (mounted) _load();
          },
        );
      },
    );
  }
}
