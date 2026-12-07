import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/college_model.dart';
import '../../services/api_service.dart';
import '../../services/master_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'create_director_screen.dart';

void _snack(BuildContext context, String m, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(m), backgroundColor: error ? AppColors.signalRed : null),
  );
}

Future<bool> _confirm(BuildContext context, String title, String body, {String action = 'Confirm'}) async {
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


final Map<String, Color> _roleColors = {
  'master': AppColors.gold600,
  'director': AppColors.navy900,
  'teacher': AppColors.signalGreen,
  'student': AppColors.signalBlue,
};

Widget _infoRow(IconData icon, String text) => text.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Icon(icon, size: 14, color: AppColors.ink500),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 12, color: AppColors.ink500)),
          ),
        ]),
      );

Widget _errorBox(String msg, VoidCallback retry) => Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const Icon(Icons.cloud_off_rounded, size: 36, color: AppColors.ink400),
        const SizedBox(height: 10),
        Text(msg, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: retry, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Try again')),
      ]),
    );

// ════════════════════════════════════════════════════════════════
//  ROLES & ACCESS   (web: /master/access)
//  GET /api/users/access · POST /api/users/:id/roles · DELETE /api/users/:id/roles/:role
// ════════════════════════════════════════════════════════════════
class MasterAccessRolesScreen extends StatefulWidget {
  const MasterAccessRolesScreen({super.key});

  @override
  State<MasterAccessRolesScreen> createState() => _MasterAccessRolesScreenState();
}

class _MasterAccessRolesScreenState extends State<MasterAccessRolesScreen> {
  static const _order = ['master', 'director', 'teacher', 'student'];
  static const _titles = {
    'master': 'Master',
    'director': 'Director',
    'teacher': 'Teacher',
    'student': 'Student',
  };

  final _search = TextEditingController();
  Timer? _debounce;
  String _role = '';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _users = [];
  final Set<String> _busy = {};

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
      final users = await MasterApi.getUserAccess(search: _search.text.trim(), role: _role);
      if (!mounted) return;
      setState(() {
        _users = users;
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

  Future<void> _addRole(Map<String, dynamic> u, String role) async {
    final id = '${u['id']}';
    final profiles = (u['profiles'] as Map?) ?? {};
    if (role != 'master' && profiles[role] != true) {
      _snack(
        context,
        role == 'student'
            ? '${u['name']} has no student profile yet — add them as a student in their class first.'
            : '${u['name']} has no $role profile yet — create one from the ${_titles[role]}s page first.',
        error: true,
      );
      return;
    }
    setState(() => _busy.add(id));
    try {
      await MasterApi.addUserRole(id, role);
      _snack(context, '${_titles[role]} access added for ${u['name']}.');
      await _load();
    } catch (e) {
      _snack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _removeRole(Map<String, dynamic> u, String role) async {
    final ok = await _confirm(
      context,
      'Remove ${_titles[role]} access?',
      '${u['name']} will no longer be able to open the ${_titles[role]} portal. Their $role data is kept.',
      action: 'Remove',
    );
    if (!ok) return;
    final id = '${u['id']}';
    setState(() => _busy.add(id));
    try {
      await MasterApi.removeUserRole(id, role);
      _snack(context, 'Role removed.');
      await _load();
    } catch (e) {
      _snack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Institutions',
            title: 'Roles & Access',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), _load);
              },
              decoration: const InputDecoration(
                hintText: 'Search by name, email or phone',
                prefixIcon: Icon(Icons.search_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                isDense: true,
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final r in ['', ..._order])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(r.isEmpty ? 'All' : _titles[r]!),
                      selected: _role == r,
                      onSelected: (_) {
                        _role = r;
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            _errorBox(_error!, _load)
          else if (_users.isEmpty)
            const EmptyState(
              icon: Icons.person_search_rounded,
              title: 'No users found',
              subtitle: 'Try a different name, email or role filter.',
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('${_users.length} ${_users.length == 1 ? 'person' : 'people'}',
                  style: AppTheme.body(size: 12, color: AppColors.ink500)),
            ),
            for (final u in _users) _userCard(u),
          ],
        ],
      ),
    );
  }

  Widget _userCard(Map<String, dynamic> u) {
    final id = '${u['id']}';
    final roles = ((u['roles'] as List?) ?? const []).map((e) => '$e').toList();
    final primary = '${u['role'] ?? ''}';
    final addable = _order.where((r) => !roles.contains(r)).toList();
    final busy = _busy.contains(id);
    final name = '${u['name'] ?? ''}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              AppAvatar(name.isEmpty ? '?' : name, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                  const SizedBox(height: 2),
                  Text(
                    ['${u['email'] ?? ''}', '${u['phone'] ?? ''}'].where((x) => x.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                  ),
                ]),
              ),
              if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 0, children: [
              for (final r in roles)
                InputChip(
                  avatar: r == primary ? Icon(Icons.star_rounded, size: 14, color: _roleColors[r] ?? AppColors.gold600) : null,
                  label: Text(_titles[r] ?? r),
                  labelStyle: AppTheme.body(size: 12, weight: FontWeight.w600, color: _roleColors[r] ?? AppColors.ink900),
                  backgroundColor: (_roleColors[r] ?? AppColors.ink500).withOpacity(0.10),
                  side: BorderSide(color: (_roleColors[r] ?? AppColors.ink500).withOpacity(0.25)),
                  deleteIconColor: _roleColors[r] ?? AppColors.ink500,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onDeleted: busy ? null : () => _removeRole(u, r),
                ),
              if (addable.isNotEmpty)
                PopupMenuButton<String>(
                  enabled: !busy,
                  onSelected: (r) => _addRole(u, r),
                  itemBuilder: (_) => [
                    for (final r in addable) PopupMenuItem(value: r, child: Text('Add ${_titles[r]}')),
                  ],
                  child: Chip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add role'),
                    shape: StadiumBorder(side: BorderSide(color: AppColors.gold600.withOpacity(0.6))),
                  ),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
//  DIRECTORS   (web: /master/directors — list, view, edit, delete, create)
// ════════════════════════════════════════════════════════════════
class MasterDirectorsManageScreen extends StatefulWidget {
  /// When set, only this director is shown (opened from a college's "View Director").
  final String? directorId;
  final String? collegeName;
  const MasterDirectorsManageScreen({super.key, this.directorId, this.collegeName});

  @override
  State<MasterDirectorsManageScreen> createState() => _MasterDirectorsManageScreenState();
}

class _MasterDirectorsManageScreenState extends State<MasterDirectorsManageScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _directors = [];
  List<College> _colleges = [];
  String _q = '';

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
      final res = await Future.wait([MasterApi.getDirectors(), ApiService.getColleges()]);
      if (!mounted) return;
      setState(() {
        _directors = res[0] as List<Map<String, dynamic>>;
        _colleges = res[1] as List<College>;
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

  String _collegeName(dynamic id) {
    final m = _colleges.where((c) => c.id == '$id');
    return m.isEmpty ? '' : m.first.name;
  }

  List<String> _collegeIdsOf(Map<String, dynamic> d) =>
      ((d['collegeIds'] as List?) ?? const []).map((e) => e is Map ? '${e['_id']}' : '$e').toList();

  Future<void> _add() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CreateDirectorScreen()));
    if (mounted) _load();
  }

  Future<void> _edit(Map<String, dynamic> d) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DirectorEditSheet(director: d, colleges: _colleges, selected: _collegeIdsOf(d)),
    );
    if (saved == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> d) async {
    final ok = await _confirm(
      context,
      'Delete ${d['name']}?',
      'This removes the director profile. Colleges assigned to them keep existing but lose their director.',
      action: 'Delete',
    );
    if (!ok) return;
    try {
      await MasterApi.deleteDirector('${d['_id']}');
      _snack(context, 'Director deleted.');
      _load();
    } catch (e) {
      _snack(context, e.toString(), error: true);
    }
  }

  void _open(Map<String, dynamic> d) {
    final names = _collegeIdsOf(d).map(_collegeName).where((n) => n.isNotEmpty).toList();
    final name = '${d['name'] ?? ''}';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                AppAvatar(name.isEmpty ? '?' : name, size: 48),
                const SizedBox(width: 12),
                Expanded(child: Text(name, style: AppTheme.display(size: 18))),
                AppBadge('${d['status'] ?? 'Active'}'),
              ]),
              const SizedBox(height: 14),
              _infoRow(Icons.mail_outline_rounded, '${d['email'] ?? ''}'),
              _infoRow(Icons.phone_outlined, '${d['phone'] ?? ''}'),
              const SizedBox(height: 16),
              Text('COLLEGES',
                  style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500).copyWith(letterSpacing: 1)),
              const SizedBox(height: 6),
              if (names.isEmpty)
                Text('No colleges assigned yet.', style: AppTheme.body(size: 13, color: AppColors.ink500))
              else
                Wrap(spacing: 6, runSpacing: 6, children: [for (final n in names) Chip(label: Text(n))]),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _edit(d);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      side: BorderSide(color: AppColors.signalRed.withOpacity(0.5)),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.signalRed),
                    label: const Text('Delete', style: TextStyle(color: AppColors.signalRed)),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _delete(d);
                    },
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _directors.where((d) {
      if (widget.directorId != null && '${d['_id']}' != widget.directorId) return false;
      if (_q.isEmpty) return true;
      final hay = '${d['name']} ${d['email']} ${d['phone']}'.toLowerCase();
      return hay.contains(_q.toLowerCase());
    }).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (widget.directorId != null)
            PageHeader(
              eyebrow: 'Institutions',
              title: 'Director',
              description: 'Head of ${widget.collegeName ?? 'this college'}.',
            )
          else
            const PageHeader(eyebrow: 'Institutions', title: 'Directors'),
          if (widget.directorId == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(
                      hintText: 'Search directors',
                      prefixIcon: Icon(Icons.search_rounded),
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add'),
                ),
              ]),
            ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            _errorBox(_error!, _load)
          else if (rows.isEmpty)
            EmptyState(
              icon: Icons.badge_outlined,
              title: widget.directorId != null ? 'No director assigned' : 'No directors yet',
              subtitle: widget.directorId != null
                  ? 'Assign a director to this college from the Directors page.'
                  : 'Tap Add to create the first director.',
            )
          else
            ...[
              if (widget.directorId == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
                  child: Text('${rows.length} of ${_directors.length} directors',
                      style: AppTheme.body(size: 12, color: AppColors.ink500)),
                ),
              for (final d in rows) _directorCard(d),
            ],
        ],
      ),
    );
  }

  Widget _directorCard(Map<String, dynamic> d) {
    final name = '${d['name'] ?? ''}';
    final colleges = _collegeIdsOf(d).map(_collegeName).where((n) => n.isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _open(d),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              AppAvatar(name.isEmpty ? '?' : name, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                  const SizedBox(height: 2),
                  Text('${d['email'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                  const SizedBox(height: 2),
                  Text(
                    colleges.isEmpty
                        ? 'No college assigned'
                        : colleges.length == 1
                            ? colleges.first
                            : '${colleges.first} +${colleges.length - 1} more',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: colleges.isEmpty ? AppColors.ink400 : AppColors.gold600),
                  ),
                ]),
              ),
              const SizedBox(width: 8),
              Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                AppBadge('${d['status'] ?? 'Active'}'),
                const SizedBox(height: 6),
                const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.ink400),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _DirectorEditSheet extends StatefulWidget {
  final Map<String, dynamic> director;
  final List<College> colleges;
  final List<String> selected;
  const _DirectorEditSheet({required this.director, required this.colleges, required this.selected});

  @override
  State<_DirectorEditSheet> createState() => _DirectorEditSheetState();
}

class _DirectorEditSheetState extends State<_DirectorEditSheet> {
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final Set<String> _ids;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: '${widget.director['name'] ?? ''}');
    _email = TextEditingController(text: '${widget.director['email'] ?? ''}');
    _phone = TextEditingController(text: '${widget.director['phone'] ?? ''}');
    _ids = {...widget.selected};
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Director name is required.');
    if (_email.text.trim().isEmpty) return setState(() => _error = 'Email is required.');
    if (_phone.text.trim().isEmpty) return setState(() => _error = 'Phone is required.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await MasterApi.updateDirector(
        '${widget.director['_id']}',
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        collegeIds: _ids.toList(),
      );
      if (!mounted) return;
      _snack(context, 'Director updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit director', style: AppTheme.display(size: 16)),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Text('Colleges', style: AppTheme.body(size: 12, color: AppColors.ink500)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final c in widget.colleges)
                FilterChip(
                  label: Text(c.name),
                  selected: _ids.contains(c.id),
                  onSelected: (on) => setState(() => on ? _ids.add(c.id) : _ids.remove(c.id)),
                ),
            ]),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: AppTheme.body(size: 12, color: AppColors.signalRed)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Save changes'),
              ),
            ),
          ],
        ),
      ),
    ));
  }
}