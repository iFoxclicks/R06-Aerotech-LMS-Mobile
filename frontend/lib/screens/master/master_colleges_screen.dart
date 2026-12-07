import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/college_model.dart';
import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class MasterCollegesScreen extends StatefulWidget {
  const MasterCollegesScreen({super.key});

  @override
  State<MasterCollegesScreen> createState() => _MasterCollegesScreenState();
}

class _MasterCollegesScreenState extends State<MasterCollegesScreen> {
  List<College> colleges = [];
  bool isLoading = true;
  String searchQuery = "";
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchColleges();
  }

  Future<void> _fetchColleges() async {
    setState(() => isLoading = true);
    try {
      final data = await ApiService.getColleges();
      setState(() {
        colleges = data;
        isLoading = false;
      });
    } catch (e) {
      debugPrint("Error loading colleges: $e");
      setState(() => isLoading = false);
    }
  }

  // Filter colleges based on search
  List<College> get filteredColleges {
    if (searchQuery.isEmpty) return colleges;
    return colleges.where((c) {
      final text = "${c.name} ${c.legalName ?? ''} ${c.type}".toLowerCase();
      return text.contains(searchQuery.toLowerCase());
    }).toList();
  }

  // Helper stats
  int get totalBranches => colleges.fold(0, (sum, c) => sum + c.branches.length);
  
  // Assuming you add studentCount and staffCount to your College model later
  int get totalStudents => 0; 
  int get totalStaff => 0;

  Future<void> _toggleStatus(College college) async {
    final isActivating = college.status.toLowerCase() == 'inactive';
    final actionText = isActivating ? 'Activate' : 'Deactivate';
    
    // Show confirmation dialog
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$actionText College?'),
        content: Text(isActivating 
            ? 'This will restore full access for ${college.name}. Students and staff will regain login access immediately.'
            : 'This will suspend access for ${college.name}. Students and staff will be unable to log in until it\'s reactivated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(actionText, style: TextStyle(color: isActivating ? AppColors.signalGreen : AppColors.signalRed)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final newStatus = isActivating ? 'Active' : 'Inactive';
      await ApiService.updateCollegeStatus(college.id, newStatus);
      _fetchColleges(); // Refresh list
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('College $actionText successful')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to update status: $e')));
      }
    }
  }

  void _deleteCollege(College college) async {
     final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete College?'),
        content: Text('This will permanently delete ${college.name}, along with all its branches, departments, staff, and student records. This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.signalRed)),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    // TODO: Implement ApiService.deleteCollege(college.id)
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Delete API call pending')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(
        title: const Text('Colleges & Clients'),
        backgroundColor: AppTheme.adapt(AppColors.surface0),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchColleges,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // ── SEARCH & ADD ──────────────────────────────────────
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search colleges...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        filled: true,
                        fillColor: AppColors.surface0,
                        contentPadding: const EdgeInsets.symmetric(vertical: 0),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                          borderSide: BorderSide(color: AppColors.surface300),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(kRadiusMd),
                          borderSide: BorderSide(color: AppColors.surface300),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  AppButton(
                    label: 'Add',
                    icon: Icons.add_rounded,
                    onPressed: () {
                      // TODO: Navigate to AddCollegeScreen
                    },
                  ),
                ],
              ),
            ),

            // ── STATS ─────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Row(
                children: [
                  Expanded(child: _buildStatCard('Colleges', colleges.length.toString(), Icons.apartment_rounded, AppColors.navy900)),
                  const SizedBox(width: 10),
                  Expanded(child: _buildStatCard('Branches', totalBranches.toString(), Icons.location_city_rounded, AppColors.gold500)),
                  const SizedBox(width: 10),
                  Expanded(child: _buildStatCard('Students', totalStudents.toString(), Icons.school_rounded, AppColors.navy900)),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ── LIST ──────────────────────────────────────────────
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : filteredColleges.isEmpty
                      ? Center(child: Text('No colleges found for "$searchQuery"', style: AppTheme.body(size: 14, color: AppColors.ink500)))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: filteredColleges.length,
                          itemBuilder: (context, index) {
                            final c = filteredColleges[index];
                            return _buildCollegeCard(c);
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color iconColor) {
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: iconColor.withOpacity(0.1), shape: BoxShape.circle),
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(height: 8),
          Text(value, style: AppTheme.display(size: 18, weight: FontWeight.bold)),
          Text(label, style: AppTheme.body(size: 11, color: AppColors.ink500), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }

  Widget _buildCollegeCard(College c) {
    final isInactive = c.status.toLowerCase() == 'inactive';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isInactive)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 6),
                    child: Container(
                      width: 8, height: 8,
                      decoration: const BoxDecoration(color: AppColors.signalGreen, shape: BoxShape.circle),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name, 
                        style: AppTheme.display(size: 15, weight: FontWeight.w600, color: isInactive ? AppColors.ink400 : AppColors.ink900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${c.legalName ?? c.name} · ${c.type}', 
                        style: AppTheme.body(size: 11, color: AppColors.ink500),
                      ),
                    ],
                  ),
                ),
                if (isInactive)
                  AppBadge('Inactive', tone: AppColors.signalRed)
                else
                  AppBadge('Active', tone: AppColors.signalGreen),
                
                // 3-Dots Menu
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
                  onSelected: (value) {
                    if (value == 'add_branch') { /* TODO: Add Branch Modal */ }
                    if (value == 'activate') _toggleStatus(c);
                    if (value == 'deactivate') _toggleStatus(c);
                    if (value == 'delete') _deleteCollege(c);
                  },
                  itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                    if (!isInactive)
                      const PopupMenuItem(value: 'add_branch', child: Text('Add Branch')),
                    if (isInactive)
                      const PopupMenuItem(value: 'activate', child: Text('Activate College')),
                    if (!isInactive)
                      const PopupMenuItem(value: 'deactivate', child: Text('Deactivate College')),
                    const PopupMenuDivider(),
                    const PopupMenuItem(value: 'delete', child: Text('Delete College', style: TextStyle(color: AppColors.signalRed))),
                  ],
                ),
              ],
            ),
            
            const SizedBox(height: 16),

            // Stats Grid
            Row(
              children: [
                _buildMiniStat('BRANCHES', c.branches.length.toString(), isInactive),
                const SizedBox(width: 8),
                _buildMiniStat('STUDENTS', '0', isInactive), // Replace with c.studentCount if available
                const SizedBox(width: 8),
                _buildMiniStat('STAFF', '0', isInactive), // Replace with c.staffCount if available
              ],
            ),
            
            const SizedBox(height: 16),

            // Footer Actions
            Row(
              children: [
                Text('Onboarded recently', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                const Spacer(),
                if (isInactive)
                  AppButton(
                    label: 'Activate',
                    variant: AppBtnVariant.primary,
                    small: true,
                    icon: Icons.rotate_left_rounded,
                    onPressed: () => _toggleStatus(c),
                  )
                else ...[
                  AppButton(
                    label: 'Manage',
                    variant: AppBtnVariant.ghost,
                    small: true,
                    onPressed: () {
                      // TODO: Navigate to College Detail Screen
                    },
                  ),
                  const SizedBox(width: 8),
                  AppButton(
                    label: 'Director',
                    variant: AppBtnVariant.secondary,
                    small: true,
                    onPressed: () {
                      // TODO: Navigate to Director Detail Screen
                    },
                  ),
                ]
              ],
            )
          ],
        ),
      ),
    );
  }

  Widget _buildMiniStat(String label, String value, bool isInactive) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface100,
          borderRadius: BorderRadius.circular(kRadiusMd),
        ),
        child: Column(
          children: [
            Text(
              value, 
              style: AppTheme.display(size: 14, weight: FontWeight.w600, color: isInactive ? AppColors.ink400 : AppColors.ink900),
            ),
            const SizedBox(height: 2),
            Text(
              label, 
              style: AppTheme.body(size: 9, color: AppColors.ink500, weight: FontWeight.w600).copyWith(letterSpacing: 0.5),
            ),
          ],
        ),
      ),
    );
  }
}