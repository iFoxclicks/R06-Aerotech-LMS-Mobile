import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Who has which portal. Real users from GET /api/users/access
/// (same data as the web "Access & Roles" page). Read-only on mobile:
/// granting / removing roles stays on web.
class MasterRoleManagement extends StatefulWidget {
  const MasterRoleManagement({super.key});

  @override
  State<MasterRoleManagement> createState() => _MasterRoleManagementState();
}

class _MasterRoleManagementState extends State<MasterRoleManagement> {
  static const _filters = [
    ['', 'All'],
    ['master', 'Master'],
    ['director', 'Director'],
    ['teacher', 'Teacher'],
    ['student', 'Student'],
  ];

  final _search = TextEditingController();
  Timer? _debounce;
  String _role = '';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _users = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ApiService.getUserAccess(search: _search.text.trim(), role: _role);
      if (!mounted) return;
      setState(() {
        _users = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load users right now.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'System',
            title: 'Role Management',
            description: 'Who has access to which portal. Grant or remove roles from the web console.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search name, email or phone',
              ),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), _load);
              },
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _filters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(_filters[i][1]),
                selected: _role == _filters[i][0],
                onSelected: (_) {
                  setState(() => _role = _filters[i][0]);
                  _load();
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Text(_error!, style: AppTheme.body(size: 13, color: AppColors.ink500)),
                const SizedBox(height: 12),
                AppButton(label: 'Retry', icon: Icons.refresh_rounded, onPressed: _load),
              ]),
            )
          else if (_users.isEmpty)
            const EmptyState(
              icon: Icons.people_outline_rounded,
              title: 'No users found',
              subtitle: 'Try a different search or role filter.',
            )
          else
            ..._users.map((u) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: _UserCard(user: u),
                )),
        ],
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  final Map<String, dynamic> user;
  const _UserCard({required this.user});

  String _s(dynamic v) => (v ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    final roles = (user['roles'] is List) ? (user['roles'] as List).map((e) => '$e').toList() : <String>[];
    final contact = [_s(user['email']), _s(user['phone'])].where((e) => e.isNotEmpty).join(' · ');
    final inactive = _s(user['status']).toLowerCase() == 'inactive';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(_s(user['name']), style: AppTheme.display(size: 14))),
              if (inactive) const AppBadge('Inactive'),
            ],
          ),
          if (contact.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(contact, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: roles
                .map((r) => AppBadge(r.isEmpty ? r : '${r[0].toUpperCase()}${r.substring(1)}'))
                .toList(),
          ),
        ],
      ),
    );
  }
}
