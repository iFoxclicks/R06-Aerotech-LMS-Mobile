import 'dart:math' as math;

import 'add_branch_screen.dart';
import 'add_college_screen.dart';
import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../models/college_model.dart';
import '../../models/director_model.dart';
import '../../models/master_dashboard_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/list_page.dart';
import '../../widgets/row_card.dart';
import '../../widgets/student/flutter__async_screen.dart';
import 'create_director_screen.dart';
import '../shared/notifications_screen.dart';
import 'master_access_directors_screens.dart';
import 'master_college_detail.dart';
export 'master_document_bank_screen.dart' show MasterDocuments;
export 'master_role_access_screen.dart' show MasterRoleManagement;

// =========================================================================
// MASTER – COLLEGES & CLIENTS (fetched from API, card grid like the web)
// =========================================================================
String _fmtOnboarded(String? iso) {
  final t = DateTime.tryParse(iso ?? '');
  if (t == null) return '—';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day.toString().padLeft(2, '0')} ${months[t.month - 1]} ${t.year}';
}

class MasterColleges extends StatefulWidget {
  const MasterColleges({super.key});

  @override
  State<MasterColleges> createState() => _MasterCollegesState();
}

class _MasterCollegesState extends State<MasterColleges> {
  List<College> colleges = [];
  bool isLoading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final data = await ApiService.getColleges();
      setState(() {
        colleges = data;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching colleges: $e');
      setState(() => isLoading = false);
    }
  }

  int get _totalBranches => colleges.fold(0, (s, c) => s + c.branches.length);
  int get _totalStudents => colleges.fold(0, (s, c) => s + c.studentCount);

  List<College> get _filtered => colleges.where((c) {
        final q = _query.trim().toLowerCase();
        if (q.isEmpty) return true;
        return '${c.name} ${c.legalName ?? ''} ${c.type}'
            .toLowerCase()
            .contains(q);
      }).toList();

  Future<void> _toggleStatus(College c) async {
    final next = c.status == 'Active' ? 'Inactive' : 'Active';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${next == 'Inactive' ? 'Deactivate' : 'Activate'} ${c.name}?'),
        content: Text(next == 'Inactive'
            ? 'Users of this college will not be able to use the portal until it is activated again.'
            : 'The college will be active again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(next == 'Inactive' ? 'Deactivate' : 'Activate')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiService.updateCollegeStatus(c.id, next);
      if (!mounted) return;
      toast(context, '${c.name} is now $next');
      _fetchData();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  Future<void> _delete(College c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${c.name}?'),
        content: const Text('This permanently removes the college, along with all its branches, departments, staff, and student records. This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.signalRed)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiService.deleteCollege(c.id);
      if (!mounted) return;
      toast(context, '${c.name} deleted');
      _fetchData();
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    }
  }

  Future<void> _addBranch(College c) async {
    final updated = await Navigator.of(context).push<College>(
      MaterialPageRoute(builder: (_) => AddBranchScreen(college: c)),
    );
    if (updated != null) _fetchData();
  }

  void _openDetail(College c) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(appBar: AppBar(title: Text(c.name)), body: SafeArea(child: MasterCollegeDetail(collegeId: c.id))),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final filtered = _filtered;

    return RefreshIndicator(
      onRefresh: _fetchData,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PageHeader(
            eyebrow: 'Institutions',
            title: 'Colleges & Clients',
            description: 'Every institution runs on isolated data while you monitor all of them from here.',
            action: AppButton(
              label: 'Add College',
              small: true,
              icon: Icons.add_rounded,
              onPressed: () async {
                final added = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(builder: (_) => const AddCollegeScreen()),
                );
                if (added == true) _fetchData();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.adapt(AppColors.surface0),
                borderRadius: BorderRadius.circular(kRadiusMd),
                border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
              ),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: AppTheme.body(size: 13.5),
                decoration: InputDecoration(
                  hintText: 'Search colleges...',
                  hintStyle: AppTheme.body(size: 13, color: AppColors.ink400),
                  prefixIcon: const Icon(Icons.search_rounded, size: 19, color: AppColors.ink500),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: StatTile(label: 'Total Colleges', value: '${colleges.length}', icon: Icons.apartment_rounded, stacked: true)),
                const SizedBox(width: 10),
                Expanded(child: StatTile(label: 'Total Branches', value: '$_totalBranches', icon: Icons.location_city_rounded, stacked: true)),
                const SizedBox(width: 10),
                Expanded(child: StatTile(label: 'Total Students', value: '$_totalStudents', icon: Icons.school_rounded, stacked: true)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
              child: Text(
                colleges.isEmpty
                    ? 'No colleges yet — use "Add College" to create the first one.'
                    : 'No colleges found for "$_query".',
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 13, color: AppColors.ink500),
              ),
            )
          else
            LayoutBuilder(
              builder: (ctx, constraints) {
                final cols = constraints.maxWidth > 640 ? 2 : 1;
                final rows = <Widget>[];
                for (var i = 0; i < filtered.length; i += cols) {
                  final chunk = filtered.sublist(i, (i + cols).clamp(0, filtered.length));
                  rows.add(Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var j = 0; j < cols; j++) ...[
                          if (j > 0) const SizedBox(width: 12),
                          Expanded(
                            child: j < chunk.length
                                ? _CollegeCard(
                                    college: chunk[j],
                                    onManage: () => _openDetail(chunk[j]),
                                    onAddBranch: () => _addBranch(chunk[j]),
                                    onToggleStatus: () => _toggleStatus(chunk[j]),
                                    onDelete: () => _delete(chunk[j]),
                                    onViewDirector: () => Navigator.of(context).push(MaterialPageRoute(
                                      builder: (_) => Scaffold(
                                        appBar: AppBar(title: Text(chunk[j].name)),
                                        body: SafeArea(
                                          child: MasterDirectorsManageScreen(
                                            directorId: (chunk[j].directorId ?? '').isEmpty ? '__none__' : chunk[j].directorId,
                                            collegeName: chunk[j].name,
                                          ),
                                        ),
                                      ),
                                    )),
                                  )
                                : const SizedBox(),
                          ),
                        ],
                      ],
                    ),
                  ));
                }
                return Column(children: rows);
              },
            ),
        ],
      ),
    );
  }
}

class _CollegeCard extends StatelessWidget {
  final College college;
  final VoidCallback onManage;
  final VoidCallback onAddBranch;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;
  final VoidCallback onViewDirector;

  const _CollegeCard({
    required this.college,
    required this.onManage,
    required this.onAddBranch,
    required this.onToggleStatus,
    required this.onDelete,
    required this.onViewDirector,
  });

  @override
  Widget build(BuildContext context) {
    final c = college;
    final inactive = c.status == 'Inactive';

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Opacity(
                  opacity: inactive ? 0.4 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (!inactive)
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: const BoxDecoration(
                                color: AppColors.signalGreen,
                                shape: BoxShape.circle,
                              ),
                            ),
                          Flexible(
                            child: Text(c.name,
                                style: AppTheme.display(size: 15),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${c.legalName ?? c.name} · ${c.type}',
                        style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              if (inactive) ...[
                const SizedBox(width: 8),
                AppBadge(c.status),
              ],
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.settings_outlined, size: 18),
                color: AppColors.ink500,
                tooltip: 'College settings',
                onPressed: inactive ? null : onManage,
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 18),
                onSelected: (v) {
                  if (v == 'branch') onAddBranch();
                  if (v == 'status') onToggleStatus();
                  if (v == 'delete') onDelete();
                },
                itemBuilder: (_) => [
                  if (!inactive)
                    const PopupMenuItem(value: 'branch', child: Text('Add Branch')),
                  PopupMenuItem(
                    value: 'status',
                    child: Text(inactive ? 'Activate College' : 'Deactivate College'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete College', style: TextStyle(color: AppColors.signalRed)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Opacity(
            opacity: inactive ? 0.4 : 1,
            child: Row(
              children: [
                _miniStat('${c.branches.length}', 'Branches'),
                _miniStat('${c.studentCount}', 'Students'),
                _miniStat('${c.staffCount}', 'Staff'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Opacity(
                opacity: inactive ? 0.4 : 1,
                child: Text('Onboarded ${_fmtOnboarded(c.createdAt)}',
                    style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
              ),
              if (inactive)
                AppButton(label: 'Activate', small: true, icon: Icons.refresh_rounded, onPressed: onToggleStatus)
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppButton(label: 'Manage', small: true, variant: AppBtnVariant.ghost, onPressed: onManage),
                    if ((c.directorId ?? '').isNotEmpty) ...[
                      const SizedBox(width: 8),
                      AppButton(label: 'View Director', small: true, variant: AppBtnVariant.secondary, onPressed: onViewDirector),
                    ],
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String value, String label) => Expanded(
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.adapt(AppColors.surface100),
            borderRadius: BorderRadius.circular(kRadiusMd),
          ),
          child: Column(
            children: [
              Text(value,
                  style: AppTheme.display(size: 14, weight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text(label.toUpperCase(),
                  style: AppTheme.mono(size: 9, color: AppColors.ink500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      );
}

// =========================================================================
// MASTER – DIRECTORS (fetched from API, with Create Director)
// =========================================================================
class MasterDirectors extends StatefulWidget {
  const MasterDirectors({super.key});

  @override
  State<MasterDirectors> createState() => _MasterDirectorsState();
}

class _MasterDirectorsState extends State<MasterDirectors> {
  List<Director> directors = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchDirectors();
  }

  Future<void> _fetchDirectors() async {
    try {
      final data = await ApiService.getDirectors();
      setState(() {
        directors = data;
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching directors: $e');
      setState(() => isLoading = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => isLoading = true);
    await _fetchDirectors();
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final active = directors.where((d) => d.status == 'Active').length;

    return AppListPage<Director>(
      eyebrow: 'Institutions',
      title: 'Directors',
      description: 'Institution heads created and managed by Master Console.',
      stats: [
        StatTile(label: 'Total Directors', value: '${directors.length}'),
        StatTile(label: 'Active', value: '$active'),
      ],
      items: directors,
      searchKey: (d) => d.name,
      addLabel: 'Create Director',
      onAdd: () async {
        final result = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const CreateDirectorScreen()),
        );
        if (result == true) {
          _refresh();
        }
      },
      itemBuilder: (ctx, d) => RowCard(
        title: d.name,
        subtitle: '${d.college} · ${d.email}',
        trailing: AppBadge(d.status),
        onTap: () => toast(ctx, 'Opening ${d.name} — demo detail view'),
      ),
    );
  }
}

// =========================================================================
// MASTER – BRANCHES (still dummy – no dedicated endpoint yet)
// =========================================================================
class MasterBranches extends StatelessWidget {
  const MasterBranches({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<College>>(
      loader: () => ApiService.getColleges(),
      errorMessage: 'Could not load branches right now. Pull down to retry.',
      builder: (ctx, colleges, reload) {
        final rows = <Map<String, dynamic>>[];
        final cities = <String>{};
        for (final college in colleges) {
          for (final b in college.branches) {
            final branch = b as Map<String, dynamic>;
            final city = branch['city'] as String? ?? '';
            if (city.isNotEmpty) cities.add(city);
            rows.add({
              'label': branch['label'] as String? ?? 'Branch',
              'collegeName': college.name,
              'city': city,
              'status': branch['status'] as String? ?? 'Active',
              'staffCount': (branch['teacherIds'] as List?)?.length ?? 0,
            });
          }
        }
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Institutions',
          title: 'Branches',
          description: 'All physical branches across every onboarded college.',
          stats: [
            StatTile(label: 'Total Branches', value: '${rows.length}'),
            StatTile(label: 'Cities Covered', value: '${cities.length}'),
          ],
          items: rows,
          searchKey: (b) => '${b['label']} ${b['collegeName']}',
          emptyIcon: Icons.location_city_rounded,
          itemBuilder: (ctx2, b) => RowCard(
            title: b['label'] as String,
            subtitle: '${b['collegeName']} · ${b['city']}',
            useAvatar: false,
            leadingIcon: Icons.location_city_rounded,
            trailing: AppBadge('${b['staffCount']} staff', tone: AppColors.signalBlue),
          ),
        );
      },
    );
  }
}

// =========================================================================
// MASTER – STAT PAGES (mostly dummy, can be adapted later)
// =========================================================================
class _StatGridPage extends StatelessWidget {
  final String eyebrow, title, description;
  final List<StatTile> tiles;
  final List<Widget> kpiCards; // when set, shown instead of `tiles` (statistics-style cards)
  final List<Widget> extra;
  const _StatGridPage({
    required this.eyebrow,
    required this.title,
    required this.description,
    this.tiles = const [],
    this.kpiCards = const [],
    this.extra = const [],
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PageHeader(eyebrow: eyebrow, title: title, description: description),
        if (kpiCards.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              for (var i = 0; i < kpiCards.length; i += 2)
                Padding(
                  padding: EdgeInsets.only(bottom: i + 2 < kpiCards.length ? 12 : 0),
                  child: IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: kpiCards[i]),
                      const SizedBox(width: 12),
                      Expanded(child: i + 1 < kpiCards.length ? kpiCards[i + 1] : const SizedBox()),
                    ]),
                  ),
                ),
            ]),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.55,
              children: tiles,
            ),
          ),
        const SizedBox(height: 8),
        ...extra,
      ],
    );
  }
}

class MasterStudentStats extends StatelessWidget {
  const MasterStudentStats({super.key});
  @override
  Widget build(BuildContext context) {
    return _StatGridPage(
      eyebrow: 'Insights',
      title: 'Student Statistics',
      description: 'Enrollment and academic distribution across all colleges.',
      tiles: const [
        StatTile(label: 'Total Students', value: '5,880'),
        StatTile(label: 'Active', value: '5,612', valueColor: AppColors.signalGreen),
        StatTile(label: 'At Risk', value: '143', valueColor: AppColors.signalRed),
        StatTile(label: 'Avg. Attendance', value: '91.2%'),
      ],
      extra: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('By Department', style: AppTheme.display(size: 15)),
                const SizedBox(height: 10),
                ...const [
                  ('Aerospace Engg.', '1,680'),
                  ('Computer Science', '1,540'),
                  ('Mechanical Engg.', '1,210'),
                  ('Arts & Humanities', '1,450'),
                ].map((d) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(child: Text(d.$1, style: AppTheme.body(size: 12.5))),
                          Text(d.$2, style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppColors.ink900)),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MasterStaffStats extends StatelessWidget {
  const MasterStaffStats({super.key});
  @override
  Widget build(BuildContext context) {
    return _StatGridPage(
      eyebrow: 'Insights',
      title: 'Staff Statistics',
      description: 'Faculty and staff distribution across all colleges.',
      tiles: const [
        StatTile(label: 'Total Staff', value: '392'),
        StatTile(label: 'Teaching Staff', value: '318'),
        StatTile(label: 'On Leave Today', value: '9', valueColor: AppColors.signalAmber),
        StatTile(label: 'Avg. Attendance', value: '96.4%'),
      ],
    );
  }
}

class MasterAttendanceReports extends StatelessWidget {
  const MasterAttendanceReports({super.key});
  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () async {
        final teachers = await ApiService.getTeachers();
        final summary = await ApiService.getTeacherAttendanceSummary(
          teachers.map((t) => t.id).toList(),
        );
        return teachers.map((t) {
          final s = summary[t.id] as Map<String, dynamic>? ?? {};
          return {
            'name': t.name,
            'status': s['todayStatus'] as String? ?? 'Not marked',
            'monthPct': s['monthPct'] as num? ?? 0,
          };
        }).toList();
      },
      errorMessage: 'Could not load attendance right now. Pull down to retry.',
      builder: (ctx, rows, reload) {
        final marked = rows.where((r) => r['status'] != 'Not marked').length;
        final missed = rows.length - marked;
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Reports',
          title: 'Attendance Reports',
          description: "Today's staff attendance across every institution.",
          stats: [
            StatTile(label: 'Marked Today', value: '$marked/${rows.length}'),
            StatTile(label: 'Missed Punches', value: '$missed', valueColor: AppColors.signalRed),
          ],
          items: rows,
          searchKey: (r) => r['name'] as String? ?? '',
          emptyIcon: Icons.fact_check_outlined,
          itemBuilder: (ctx2, r) => RowCard(
            title: r['name'] as String,
            subtitle: 'This month: ${r['monthPct']}% present',
            trailing: AppBadge(r['status'] as String),
          ),
        );
      },
    );
  }
}

class MasterAssessmentReports extends StatelessWidget {
  const MasterAssessmentReports({super.key});
  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: ApiService.getAssessments,
      errorMessage: 'Could not load assessments right now. Pull down to retry.',
      builder: (ctx, items, reload) {
        final published = items.where((a) => a['status'] == 'Published').length;
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Reports',
          title: 'Assessment Reports',
          description: 'Every assessment across every course, platform-wide.',
          stats: [
            StatTile(label: 'Assessments', value: '${items.length}'),
            StatTile(label: 'Published', value: '$published'),
          ],
          items: items,
          searchKey: (a) => a['title'] as String? ?? '',
          emptyIcon: Icons.quiz_outlined,
          itemBuilder: (ctx2, a) {
            final questionCount = (a['questions'] as List?)?.length ?? 0;
            final passPct = a['passPercentage'] as num? ?? 80;
            final status = a['status'] as String? ?? 'Draft';
            return RowCard(
              title: a['title'] as String? ?? '',
              subtitle: '${a['type'] ?? ''} · $questionCount Qs · Pass $passPct%',
              useAvatar: false,
              leadingIcon: Icons.quiz_outlined,
              trailing: AppBadge(status, tone: status == 'Published' ? AppColors.signalGreen : AppColors.ink400),
            );
          },
        );
      },
    );
  }
}

String _inrShort(num v) {
  if (v >= 10000000) return '₹${(v / 10000000).toStringAsFixed(2)}Cr';
  if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(2)}L';
  if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
  return '₹${v.toStringAsFixed(0)}';
}

Widget _statRow(String label, String value, {IconData icon = Icons.circle_outlined}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: RowCard(
        title: label,
        subtitle: '',
        useAvatar: false,
        leadingIcon: icon,
        trailing: Text(value, style: AppTheme.body(size: 13, weight: FontWeight.w600)),
      ),
    );

// =========================================================================
// MASTER – PERFORMANCE ANALYTICS (rich, staff-stats–style UI)
// =========================================================================
const _perfNavy = Color(0xFF142C57);
const _perfNavyDeep = Color(0xFF0B1B3A);
const _perfGold = Color(0xFFD4A06A);
const _perfGoldSoft = Color(0xFFF7E9D6);

String _progressLabel(double p) {
  if (p >= 90) return 'On track';
  if (p >= 75) return 'Good progress';
  if (p >= 50) return 'In progress';
  return 'Needs attention';
}

Color _perfScoreColor(double? v) {
  if (v == null) return AppColors.ink400;
  if (v >= 85) return AppColors.signalGreen;
  if (v >= 70) return AppColors.gold600;
  if (v >= 55) return AppColors.signalAmber;
  return AppColors.signalRed;
}

class _PerfRing extends StatelessWidget {
  final double value, size, stroke;
  final Color color, track;
  final Widget child;
  const _PerfRing({
    required this.value,
    required this.size,
    required this.stroke,
    required this.color,
    required this.track,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _PerfRingPainter(value.clamp(0, 100).toDouble(), stroke, color, track),
          child: Center(child: child),
        ),
      );
}

class _PerfRingPainter extends CustomPainter {
  final double value, stroke;
  final Color color, track;
  _PerfRingPainter(this.value, this.stroke, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    if (value > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value / 100, false, arc);
  }

  @override
  bool shouldRepaint(covariant _PerfRingPainter o) =>
      o.value != value || o.color != color || o.track != track || o.stroke != stroke;
}

class MasterPerformanceAnalytics extends StatelessWidget {
  const MasterPerformanceAnalytics({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<MasterDashboardModel?>(
      loader: () async {
        final d = await ApiService.getMasterDashboard();
        if (d == null) throw Exception('dashboard unavailable');
        return d;
      },
      errorMessage: 'Could not load analytics right now. Pull down to retry.',
      builder: (ctx, d, reload) {
        final ac = d?.academics;
        final stuAtt = (d?.attendance?['students']?.avg7 ?? 0).toDouble();
        final staffAtt = (d?.attendance?['staff']?.avg7 ?? 0).toDouble();

        final progress = (ac?.progress.avg ?? 0).toDouble();
        final tracked = ac?.progress.tracked ?? 0;
        final completed = ac?.progress.completed ?? 0;
        final courses = ac?.courses ?? 0;
        final published = ac?.assessments.published ?? 0;
        final submitted = ac?.assignments.submitted ?? 0;
        final approved = ac?.assignments.approved ?? 0;
        final rejected = ac?.assignments.rejected ?? 0;
        final correction = ac?.assignments.correction ?? 0;

        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _hero(progress, stuAtt, staffAtt, published, courses),
            _kpiGrid(progress, stuAtt, staffAtt, published, tracked),
            _syllabusPanel(progress, tracked, completed, courses),
            _assignmentsPanel(submitted, approved, rejected, correction),
          ],
        );
      },
    );
  }

  // ───────────────────────── HERO ─────────────────────────
  Widget _hero(double progress, double stuAtt, double staffAtt, int published, int courses) {
    Widget chip(String label, String value, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withOpacity(.12)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label.toUpperCase(),
                style: AppTheme.body(size: 9, color: Colors.white60, weight: FontWeight.w600)
                    .copyWith(letterSpacing: .8)),
            const SizedBox(height: 2),
            Text(value, style: AppTheme.display(size: 17).copyWith(color: color)),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_perfNavyDeep, _perfNavy],
          ),
          boxShadow: [
            BoxShadow(color: _perfNavyDeep.withOpacity(.35), blurRadius: 24, offset: const Offset(0, 12)),
          ],
        ),
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('INSIGHTS',
              style: AppTheme.body(size: 10, weight: FontWeight.w700, color: _perfGold)
                  .copyWith(letterSpacing: 2.2)),
          const SizedBox(height: 6),
          Text('Performance Analytics',
              style: AppTheme.display(size: 28).copyWith(color: Colors.white, height: 1.05)),
          const SizedBox(height: 8),
          Text(
            'Institution-wide learning outcomes, attendance and workload trends across all colleges.',
            style: AppTheme.body(size: 12.5, color: Colors.white70),
          ),
          const SizedBox(height: 18),
          Row(children: [
            _PerfRing(
              value: progress,
              size: 100,
              stroke: 10,
              color: _perfGold,
              track: Colors.white.withOpacity(.14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${progress.round()}%',
                    style: AppTheme.display(size: 26).copyWith(color: Colors.white, height: 1)),
                Text('SYLLABUS', style: AppTheme.body(size: 8.5, color: Colors.white60)),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('AVG. SYLLABUS COMPLETION',
                    style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: _perfGold)
                        .copyWith(letterSpacing: 1.4)),
                const SizedBox(height: 2),
                Text(_progressLabel(progress),
                    style: AppTheme.display(size: 19).copyWith(color: Colors.white)),
                const SizedBox(height: 4),
                Text(
                  'Average completion of tracked subjects across every course.',
                  style: AppTheme.body(size: 11, color: Colors.white60),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            chip('Students', '${stuAtt.round()}%', Colors.white),
            chip('Staff', '${staffAtt.round()}%', Colors.white),
            chip('Assessments', '$published', _perfGoldSoft),
            chip('Courses', '$courses', Colors.white),
          ]),
        ]),
      ),
    );
  }

  // ───────────────────────── KPI GRID ─────────────────────────
  Widget _kpiGrid(double progress, double stuAtt, double staffAtt, int published, int tracked) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.15,
        children: [
          _kpi(
            icon: Icons.menu_book_rounded,
            label: 'Syllabus completion',
            value: '${progress.round()}%',
            color: _perfScoreColor(progress),
            meter: progress,
            hint: '$tracked subjects tracked',
          ),
          _kpi(
            icon: Icons.people_alt_outlined,
            label: 'Student attendance (7d)',
            value: '${stuAtt.round()}%',
            color: _perfScoreColor(stuAtt),
            meter: stuAtt,
            hint: 'Rolling 7-day average',
          ),
          _kpi(
            icon: Icons.badge_outlined,
            label: 'Staff attendance (7d)',
            value: '${staffAtt.round()}%',
            color: _perfScoreColor(staffAtt),
            meter: staffAtt,
            hint: 'Rolling 7-day average',
          ),
          _kpi(
            icon: Icons.assignment_turned_in_outlined,
            label: 'Published assessments',
            value: '$published',
            color: _perfNavy,
            hint: 'Live across all colleges',
          ),
        ],
      ),
    );
  }

  Widget _kpi({
    required IconData icon,
    required String label,
    required String value,
    Color? color,
    double? meter,
    String? hint,
  }) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: _perfNavy, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 15, color: _perfGold),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 11, weight: FontWeight.w500, color: AppColors.ink500)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: AppTheme.display(size: 24).copyWith(color: color)),
            ),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (meter != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (meter / 100).clamp(0, 1),
                  minHeight: 5,
                  color: color ?? _perfGold,
                  backgroundColor: AppColors.surface200,
                ),
              ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(size: 10, color: AppColors.ink500)),
            ],
          ]),
        ],
      ),
    );
  }

  // ───────────────────────── SYLLABUS PANEL ─────────────────────────
  Widget _syllabusPanel(double progress, int tracked, int completed, int courses) {
    final ratio = tracked == 0 ? 0.0 : completed / tracked * 100;
    return _panel(
      'Academics',
      'Syllabus progress',
      Icons.menu_book_rounded,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Average completion',
                style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink900)),
          ),
          Text('${progress.round()}%',
              style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (progress / 100).clamp(0, 1),
            minHeight: 9,
            color: _perfScoreColor(progress),
            backgroundColor: AppColors.surface200,
          ),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: _statBox('$tracked', 'Subjects tracked', Icons.menu_book_rounded, _perfNavy),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _statBox('$completed', 'Fully completed', Icons.check_circle_outline_rounded,
                AppColors.signalGreen),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _statBox('$courses', 'Courses', Icons.school_outlined, AppColors.signalBlue),
          ),
        ]),
        const SizedBox(height: 10),
        Text(
          '${ratio.round()}% of tracked subjects are fully completed across the institution.',
          style: AppTheme.body(size: 11, color: AppColors.ink500),
        ),
      ]),
    );
  }

  // ───────────────────────── ASSIGNMENTS PANEL ─────────────────────────
  Widget _assignmentsPanel(int submitted, int approved, int rejected, int correction) {
    final approvalRate = submitted == 0 ? 0.0 : approved / submitted * 100;
    return _panel(
      'Workflow',
      'Assignments',
      Icons.assignment_outlined,
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: _statBox('$submitted', 'Submitted', Icons.assignment_turned_in_outlined,
                AppColors.signalBlue),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _statBox('$approved', 'Approved', Icons.thumb_up_alt_outlined,
                AppColors.signalGreen),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _statBox('$rejected', 'Rejected', Icons.thumb_down_alt_outlined,
                AppColors.signalRed),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _statBox('$correction', 'Fixes', Icons.edit_note_rounded, AppColors.signalAmber),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: Text('Approval rate',
                style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink900)),
          ),
          Text('${approvalRate.toStringAsFixed(1)}%',
              style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (approvalRate / 100).clamp(0, 1),
            minHeight: 9,
            color: _perfGold,
            backgroundColor: AppColors.surface200,
          ),
        ),
      ]),
    );
  }

  // ───────────────────────── shared bits ─────────────────────────
  Widget _panel(String eyebrow, String title, IconData icon, Widget child) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: _perfNavy, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 18, color: _perfGold),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(eyebrow.toUpperCase(),
                      style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.gold600)
                          .copyWith(letterSpacing: 1.4)),
                  Text(title, style: AppTheme.display(size: 15)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            child,
          ]),
        ),
      );

  Widget _statBox(String value, String label, IconData icon, Color color) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(.15)),
        ),
        child: Column(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(value, style: AppTheme.display(size: 18).copyWith(color: color)),
          const SizedBox(height: 2),
          Text(label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.body(size: 9.5, color: AppColors.ink500)),
        ]),
      );
}

class MasterPayrollOverview extends StatefulWidget {
  const MasterPayrollOverview({super.key});
  @override
  State<MasterPayrollOverview> createState() => _MasterPayrollOverviewState();
}

class _MasterPayrollOverviewState extends State<MasterPayrollOverview> {
  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  String? _month; // null = server picks the latest month that has payroll
  String _current = ''; // month the server actually returned (YYYY-MM)
  List<String> _months = const []; // months that have payroll, newest first

  String _label(String key) {
    final p = key.split('-');
    if (p.length != 2) return key;
    final m = int.tryParse(p[1]) ?? 0;
    return '${m >= 1 && m <= 12 ? _mon[m - 1] : p[1]} ${p[0]}';
  }

  @override
  Widget build(BuildContext context) {
    final labels = _months.map(_label).toList();
    return Column(
      children: [
        if (_months.length > 1) ...[
          const SizedBox(height: 12),
          AppTabs(
            tabs: labels,
            active: _label(_current),
            onChange: (l) {
              final i = labels.indexOf(l);
              if (i >= 0 && _months[i] != _current) setState(() => _month = _months[i]);
            },
          ),
        ],
        Expanded(
          key: const ValueKey('payroll-body'), // keeps the loader alive when the month tabs appear
          child: AsyncScreen<Map<String, dynamic>>(
            key: ValueKey(_month),
            loader: () async {
              final d = await ApiService.getMasterPayrollOverview(month: _month);
              if (mounted) {
                setState(() {
                  _current = d['month']?.toString() ?? '';
                  _months = (d['months'] as List? ?? const []).map((e) => e.toString()).toList();
                });
              }
              return d;
            },
            errorMessage: 'Could not load payroll right now. Pull down to retry.',
            builder: (ctx, d, reload) {
              final rows = (d['rows'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
              final totals = (d['totals'] as Map?) ?? const {};
              final unprocessed = (d['unprocessed'] as List?)?.length ?? 0;
              final totalNet = (totals['net'] as num?) ?? 0;
              final paid = rows.where((r) => r['paymentStatus'] == 'Paid').length;
              return AppListPage<Map<String, dynamic>>(
                eyebrow: 'Finance',
                title: 'Payroll Overview',
                description: 'Processed payroll per teacher for the selected month, across every college.',
                stats: [
                  StatTile(label: 'Total Net Pay', value: _inrShort(totalNet)),
                  StatTile(label: 'Paid', value: '$paid/${rows.length}'),
                  StatTile(label: 'Not Processed', value: '$unprocessed'),
                ],
                items: rows,
                searchKey: (r) => '${r['name'] ?? ''} ${r['college'] ?? ''}',
                emptyIcon: Icons.payments_outlined,
                itemBuilder: (ctx2, r) => RowCard(
                  title: r['name']?.toString() ?? 'Unknown staff',
                  subtitle: '${r['college'] ?? '-'} · Net: ${_inrShort((r['net'] as num?) ?? 0)}',
                  trailing: AppBadge(r['paymentStatus']?.toString() ?? 'Pending'),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// Statistics-style KPI card (navy icon chip, delta badge, value, meter, hint).
class _RevenueKpi extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color? valueColor;
  final double? delta;
  final double? meter;
  final Color? meterColor;
  final String? hint;
  const _RevenueKpi({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.delta,
    this.meter,
    this.meterColor,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final up = (delta ?? 0) >= 0;
    final dc = up ? AppColors.signalGreen : AppColors.signalRed;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: AppColors.navy900, borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 17, color: AppColors.gold300),
          ),
          const Spacer(),
          if (delta != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: dc.withOpacity(0.10),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: dc.withOpacity(0.25)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(up ? Icons.north_east_rounded : Icons.south_east_rounded, size: 11, color: dc),
                const SizedBox(width: 3),
                Text('${delta!.abs().toStringAsFixed(1)}%',
                    style: AppTheme.body(size: 10.5, weight: FontWeight.w700, color: dc)),
              ]),
            ),
        ]),
        const SizedBox(height: 12),
        Text(label, style: AppTheme.body(size: 11, weight: FontWeight.w500, color: AppColors.ink500)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value,
              maxLines: 1,
              style: AppTheme.display(size: 26, weight: FontWeight.w600, color: valueColor ?? AppColors.ink950, height: 1.15)),
        ),
        const Spacer(),
        const SizedBox(height: 8),
        if (meter != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (meter! / 100).clamp(0, 1).toDouble()),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, x, __) => LinearProgressIndicator(
                value: x,
                minHeight: 6,
                color: meterColor ?? AppColors.iconGold,
                backgroundColor: AppTheme.adapt(AppColors.mist100),
              ),
            ),
          ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11, color: AppColors.ink500)),
        ],
      ]),
    );
  }
}

class MasterRevenueReports extends StatelessWidget {
  const MasterRevenueReports({super.key});
  @override
  Widget build(BuildContext context) {
    return AsyncScreen<MasterDashboardModel?>(
      loader: () async {
        final d = await ApiService.getMasterDashboard();
        if (d == null) throw Exception('dashboard unavailable');
        return d;
      },
      errorMessage: 'Could not load revenue right now. Pull down to retry.',
      builder: (ctx, d, reload) {
        final r = d?.revenue;
        final delta = r?.deltaPct;
        final months = r?.monthly ?? const <MonthlyRevenue>[];
        final types = r?.byType ?? const <FeeType>[];
        return _StatGridPage(
          eyebrow: 'Finance',
          title: 'Revenue Reports',
          description: 'Fee collection and revenue across all colleges.',
          kpiCards: [
            _RevenueKpi(
              icon: Icons.trending_up_rounded,
              label: 'Revenue (This Month)',
              value: _inrShort(r?.mtd ?? 0),
              valueColor: AppColors.signalGreen,
              delta: delta,
              hint: delta == null ? 'This month so far' : 'vs last month',
            ),
            _RevenueKpi(
              icon: Icons.pending_actions_rounded,
              label: 'Outstanding',
              value: _inrShort(r?.outstanding ?? 0),
              valueColor: AppColors.signalRed,
              meter: (100 - (r?.collectionRate ?? 0)).toDouble(),
              meterColor: AppColors.signalRed,
              hint: 'Yet to be collected',
            ),
            _RevenueKpi(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Total Collected',
              value: _inrShort(r?.totalCollected ?? 0),
              hint: 'Across all colleges',
            ),
            _RevenueKpi(
              icon: Icons.donut_large_rounded,
              label: 'Collection Rate',
              value: '${(r?.collectionRate ?? 0).round()}%',
              meter: (r?.collectionRate ?? 0).toDouble(),
              meterColor: AppColors.signalGreen,
              hint: 'Of total fees billed',
            ),
          ],
          extra: [
            if (months.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text('Monthly collection', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              ...months.reversed.map((m) => _statRow('${m.label} ${m.year}', _inrShort(m.collected), icon: Icons.calendar_month_rounded)),
            ],
            if (types.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text('By fee type', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              ...types.map((t) => _statRow(t.name, _inrShort(t.total), icon: Icons.receipt_long_rounded)),
            ],
            if (months.isEmpty && types.isEmpty)
              const EmptyState(
                icon: Icons.trending_up_rounded,
                title: 'No receipts yet',
                subtitle: 'Collected fees appear here once receipts are confirmed.',
              ),
          ],
        );
      },
    );
  }
}

class MasterPlacementReports extends StatelessWidget {
  const MasterPlacementReports({super.key});
  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () => ApiService.getCampusPosts(type: 'Placement Drive'),
      errorMessage: 'Could not load placement drives right now. Pull down to retry.',
      builder: (ctx, drives, reload) {
        int interestedOf(Map<String, dynamic> d) => ((d['counts'] as Map?)?['interested'] as num?)?.toInt() ?? 0;
        String text(Map<String, dynamic> d, String k) => (d[k] ?? '').toString().trim();
        final open = drives.where((d) => d['closed'] != true).length;
        final companies = drives.map((d) => text(d, 'company')).where((c) => c.isNotEmpty).toSet().length;
        final interested = drives.fold<int>(0, (sum, d) => sum + interestedOf(d));
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Reports',
          title: 'Placement Reports',
          description: 'Placement drives posted across all institutions, and how many students showed interest.',
          stats: [
            StatTile(label: 'Drives', value: '${drives.length}'),
            StatTile(label: 'Open', value: '$open'),
            StatTile(label: 'Companies', value: '$companies'),
            StatTile(label: 'Interested', value: '$interested'),
          ],
          items: drives,
          searchKey: (d) => '${text(d, 'company')} ${text(d, 'title')} ${text(d, 'roleTitle')}',
          emptyIcon: Icons.work_outline_rounded,
          itemBuilder: (ctx2, d) {
            final closed = d['closed'] == true;
            final company = text(d, 'company');
            final parts = [text(d, 'roleTitle'), text(d, 'ctc'), text(d, 'location'), '${interestedOf(d)} interested']
                .where((p) => p.isNotEmpty)
                .toList();
            return RowCard(
              title: company.isNotEmpty ? company : text(d, 'title'),
              subtitle: parts.join(' · '),
              trailing: AppBadge(closed ? 'Closed' : 'Open', tone: closed ? AppColors.ink500 : AppColors.signalGreen),
            );
          },
        );
      },
    );
  }
}

String _timeAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${d.day}/${d.month}/${d.year}';
}

class MasterNotifications extends StatefulWidget {
  const MasterNotifications({super.key});
  @override
  State<MasterNotifications> createState() => _MasterNotificationsState();
}

class _MasterNotificationsState extends State<MasterNotifications> {
  // Activity = what students and teachers do (absences, missed classes, profile edits, documents, ...).
  // Security = sign-in and account alerts.
  String _tab = 'Activity';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Align(alignment: Alignment.centerLeft, child: PageHeader(eyebrow: 'System', title: 'Notifications')),
        AppTabs(tabs: const ['Activity', 'Security'], active: _tab, onChange: (t) => setState(() => _tab = t)),
        const SizedBox(height: 8),
        Expanded(
          child: _tab == 'Activity' ? const UserNotificationsScreen(role: 'master') : const _MasterSecurityAlerts(),
        ),
      ],
    );
  }
}

class _MasterSecurityAlerts extends StatelessWidget {
  const _MasterSecurityAlerts();
  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () => ApiService.getSecurityAlerts(),
      errorMessage: 'Could not load notifications right now. Pull down to retry.',
      builder: (ctx, alerts, reload) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (alerts.isEmpty)
              const EmptyState(
                icon: Icons.notifications_none_rounded,
                title: 'No alerts',
                subtitle: 'Security and account alerts will show up here.',
              )
            else
              ...alerts.map((n) {
                final createdAt = DateTime.tryParse(n['createdAt'] as String? ?? '');
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: RowCard(
                    title: n['message'] as String? ?? 'Security alert',
                    subtitle: createdAt != null ? _timeAgo(createdAt) : '',
                    useAvatar: false,
                    leadingIcon: Icons.notifications_none_rounded,
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}

/// A single pending leave request, flattened out of one teacher's leave
/// record and tagged with enough teacher/type context to display and act
/// on it from a cross-institution list.
class _PendingLeave {
  final String teacherId;
  final String teacherName;
  final String requestId;
  final String leaveTypeName;
  final DateTime fromDate;
  final DateTime toDate;
  final bool isHalfDay;
  final String reason;

  _PendingLeave({
    required this.teacherId,
    required this.teacherName,
    required this.requestId,
    required this.leaveTypeName,
    required this.fromDate,
    required this.toDate,
    required this.isHalfDay,
    required this.reason,
  });
}

String _fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

class MasterApprovals extends StatefulWidget {
  const MasterApprovals({super.key});

  @override
  State<MasterApprovals> createState() => _MasterApprovalsState();
}

class _MasterApprovalsState extends State<MasterApprovals> {
  final Set<String> _deciding = {};

  Future<List<_PendingLeave>> _loadPending() async {
    final teachers = await ApiService.getTeachers();
    final leaveTypeNamesByCollege = <String, Map<String, String>>{};

    Future<Map<String, String>> namesFor(String? collegeId) async {
      if (collegeId == null) return {};
      final cached = leaveTypeNamesByCollege[collegeId];
      if (cached != null) return cached;
      final types = await ApiService.getLeaveTypes(collegeId);
      final map = {
        for (final t in types) (t['_id'] as String? ?? ''): (t['name'] as String? ?? 'Leave'),
      };
      leaveTypeNamesByCollege[collegeId] = map;
      return map;
    }

    final results = <_PendingLeave>[];
    for (final teacher in teachers) {
      final raw = await ApiService.getTeacherRaw(teacher.id);
      final collegeId = raw?['collegeId'] as String?;
      final record = await ApiService.getTeacherLeaveRecord(teacher.id);
      if (record == null) continue;
      final requests = (record['leaveRequests'] as List? ?? []).cast<Map<String, dynamic>>();
      final pending = requests.where((r) => r['status'] == 'pending');
      if (pending.isEmpty) continue;
      final names = await namesFor(collegeId);
      for (final r in pending) {
        results.add(_PendingLeave(
          teacherId: teacher.id,
          teacherName: teacher.name,
          requestId: r['_id'] as String? ?? '',
          leaveTypeName: names[r['leaveTypeId'] as String? ?? ''] ?? 'Leave',
          fromDate: DateTime.tryParse(r['fromDate'] as String? ?? '') ?? DateTime.now(),
          toDate: DateTime.tryParse(r['toDate'] as String? ?? '') ?? DateTime.now(),
          isHalfDay: r['isHalfDay'] as bool? ?? false,
          reason: r['reason'] as String? ?? '',
        ));
      }
    }
    return results;
  }

  Future<void> _decide(_PendingLeave l, bool approve, VoidCallback reload) async {
    setState(() => _deciding.add(l.requestId));
    final ok = await ApiService.decideTeacherLeaveRequest(
      teacherId: l.teacherId,
      requestId: l.requestId,
      approve: approve,
    );
    if (!mounted) return;
    setState(() => _deciding.remove(l.requestId));
    if (ok) {
      toast(context, approve ? 'Approved' : 'Rejected', success: approve);
      reload();
    } else {
      toast(context, 'Could not update this request. Try again.', success: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<_PendingLeave>>(
      loader: _loadPending,
      errorMessage: 'Could not load approvals right now. Pull down to retry.',
      builder: (ctx, items, reload) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const PageHeader(
              eyebrow: 'System',
              title: 'Approvals',
              description: 'Pending teacher leave requests across every college.',
            ),
            if (items.isEmpty)
              const EmptyState(
                icon: Icons.fact_check_outlined,
                title: 'Nothing pending',
                subtitle: 'All teacher leave requests are up to date.',
              )
            else
              ...items.map((l) => Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: AppCard(
                      child: Row(
                        children: [
                          AppAvatar(l.teacherName, size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.teacherName,
                                    style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                                Text(
                                  '${l.leaveTypeName} · ${_fmtDate(l.fromDate)}${l.fromDate != l.toDate ? ' – ${_fmtDate(l.toDate)}' : ''}${l.isHalfDay ? ' (Half day)' : ''}',
                                  style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                                ),
                                if (l.reason.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(l.reason,
                                      style: AppTheme.body(size: 11, color: AppColors.ink400),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                ],
                              ],
                            ),
                          ),
                          if (_deciding.contains(l.requestId))
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Reject',
                                  onPressed: () => _decide(l, false, reload),
                                  icon: const Icon(Icons.close_rounded, color: AppColors.signalRed, size: 24),
                                ),
                                IconButton(
                                  tooltip: 'Approve',
                                  onPressed: () => _decide(l, true, reload),
                                  icon: const Icon(Icons.check_rounded, color: AppColors.signalGreen, size: 24),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }
}

class MasterSettings extends StatelessWidget {
  const MasterSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final items = [
      ('General Settings', Icons.tune_rounded),
      ('Security & Access', Icons.lock_outline_rounded),
      ('Billing & Subscription', Icons.credit_card_rounded),
      ('Integrations', Icons.extension_outlined),
      ('Backup & Data Export', Icons.cloud_download_outlined),
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageHeader(eyebrow: 'System', title: 'Settings'),
        ...items.map((i) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: RowCard(
                title: i.$1,
                subtitle: 'Configure',
                useAvatar: false,
                leadingIcon: i.$2,
                trailing: Icon(Icons.chevron_right_rounded, color: AppTheme.adaptText(AppColors.ink400)),
              ),
            )),
      ],
    );
  }
}

// =========================================================================
// HELPERS
// =========================================================================
void toast(BuildContext context, String msg, {bool success = true}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: success ? Colors.green : Colors.red,
      duration: const Duration(seconds: 2),
    ),
  );
}