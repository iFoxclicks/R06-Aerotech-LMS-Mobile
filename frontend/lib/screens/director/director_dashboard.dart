import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/dummy_data.dart' as dummy;
import '../../services/api_service.dart';
import '../../models/college_model.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class DirectorDashboard extends StatefulWidget {
  const DirectorDashboard({super.key});

  @override
  State<DirectorDashboard> createState() => _DirectorDashboardState();
}

class _DirectorDashboardState extends State<DirectorDashboard> {
  List<College> colleges = [];
  College? myCollege;
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchColleges();
  }

  Future<void> _fetchColleges() async {
    // Previously read auth.user?['collegeIds'] — but the login response
    // never includes that field at all (collegeIds lives on the Director
    // document, not the User one), so this always fell back to
    // fetchedColleges.first: every director's dashboard showed the first
    // college in the whole system's list, not their own. Now uses the
    // properly-resolved AuthState.collegeIds (see setCredentials).
    try {
      final auth = context.read<AuthState>();
      final myCollegeIds = auth.collegeIds;
      final fetchedColleges = await ApiService.getColleges();
      College? matched;
      for (final c in fetchedColleges) {
        if (myCollegeIds.contains(c.id)) {
          matched = c;
          break;
        }
      }
      setState(() {
        colleges = fetchedColleges;
        myCollege = matched; // null (not a wrong college) if no match found
        isLoading = false;
      });
    } catch (e) {
      print('Error fetching colleges: $e');
      setState(() {
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PageHeader(
          eyebrow: 'Overview',
          title: 'Director Dashboard',
          description: myCollege != null
              ? '${myCollege!.name} — institution-wide snapshot.'
              : 'Institution-wide snapshot.',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: StatTile(label: 'Students', value: '${myCollege?.students ?? 0}', icon: Icons.groups_rounded)),
                  const SizedBox(width: 10),
                  Expanded(child: StatTile(label: 'Teachers', value: '${myCollege?.staff ?? 0}', icon: Icons.school_rounded)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  // No attendance-summary / leave-approvals endpoints yet —
                  // left as dummy placeholders until the backend exposes them.
                  Expanded(child: const StatTile(label: 'Attendance Today', value: '94%', valueColor: AppColors.signalGreen)),
                  const SizedBox(width: 10),
                  Expanded(child: const StatTile(label: 'Pending Leaves', value: '3', valueColor: AppColors.signalAmber)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Staff Leave Approvals', style: AppTheme.display(size: 15)),
                const SizedBox(height: 4),
                Text('Requests awaiting your decision', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                const SizedBox(height: 12),
                ...dummy.leaveRequests.where((l) => l.role == 'Teacher').map((l) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          AppAvatar(l.name, size: 32),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.name, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
                                Text('${l.type} · ${l.dates}', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                              ],
                            ),
                          ),
                          if (l.status == 'Pending')
                            Row(
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => toast(context, 'Rejected', success: false),
                                  icon: const Icon(Icons.close_rounded, color: AppColors.signalRed, size: 19),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => toast(context, 'Approved'),
                                  icon: const Icon(Icons.check_rounded, color: AppColors.signalGreen, size: 19),
                                ),
                              ],
                            )
                          else
                            AppBadge(l.status),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Departments', style: AppTheme.display(size: 15)),
                const SizedBox(height: 10),
                ...const [
                  ('Aerospace Engineering', '420 students · 24 staff'),
                  ('Computer Science', '380 students · 21 staff'),
                  ('Mechanical Engineering', '260 students · 18 staff'),
                  ('Arts & Humanities', '180 students · 12 staff'),
                ].map((d) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(d.$1, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink800)),
                          ),
                          Text(d.$2, style: AppTheme.body(size: 11, color: AppColors.ink500)),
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