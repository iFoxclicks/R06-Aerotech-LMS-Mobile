import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../services/master_api.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// ════════════════════════════════════════════════════════════════
//  MASTERS   (web: Add Master Account on the master dashboard)
//  GET /api/users/masters · POST /api/users/create-master
// ════════════════════════════════════════════════════════════════

void _snack(BuildContext context, String m, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(m), backgroundColor: error ? AppColors.signalRed : null),
  );
}

String _errText(Object e) {
  if (e is ApiException) return (e.data?['message'] ?? e.message).toString();
  return e.toString();
}

String _fmtDate(dynamic iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (t == null) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day.toString().padLeft(2, '0')} ${m[t.month - 1]} ${t.year}';
}

class MasterAdminsScreen extends StatefulWidget {
  const MasterAdminsScreen({super.key});

  @override
  State<MasterAdminsScreen> createState() => _MasterAdminsScreenState();
}

class _MasterAdminsScreenState extends State<MasterAdminsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _masters = [];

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
      final list = await MasterApi.getMasters(search: _search.text.trim());
      if (!mounted) return;
      setState(() {
        _masters = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errText(e);
      });
    }
  }

  Future<void> _add() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddMasterSheet(),
    );
    if (created == true) _load();
  }

  void _open(Map<String, dynamic> m) {
    final name = '${m['name'] ?? ''}';
    final roles = ((m['roles'] as List?) ?? const []).map((e) => '$e').toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                AppAvatar(name.isEmpty ? '?' : name, size: 48),
                const SizedBox(width: 12),
                Expanded(child: Text(name, style: AppTheme.display(size: 18))),
                AppBadge('${m['status'] ?? 'Active'}'),
              ]),
              const SizedBox(height: 14),
              _row(Icons.mail_outline_rounded, '${m['email'] ?? ''}'),
              _row(Icons.phone_outlined, '${m['phone'] ?? ''}'),
              _row(Icons.event_outlined, _fmtDate(m['createdAt']).isEmpty ? '' : 'Added ${_fmtDate(m['createdAt'])}'),
              _row(Icons.login_rounded, _fmtDate(m['lastLogin']).isEmpty ? 'Has not signed in yet' : 'Last login ${_fmtDate(m['lastLogin'])}'),
              if (roles.length > 1) ...[
                const SizedBox(height: 12),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final r in roles) Chip(label: Text(r[0].toUpperCase() + r.substring(1))),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(IconData icon, String text) => text.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(icon, size: 16, color: AppColors.ink500),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: AppTheme.body(size: 13, color: AppColors.ink500))),
          ]),
        );

  @override
  Widget build(BuildContext context) {
    final myId = (context.read<AuthState>().user?['_id'] ?? context.read<AuthState>().user?['id'])?.toString();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PageHeader(
            eyebrow: 'Institutions',
            title: 'Masters',
            description: 'Super Admins with full platform access.',
            action: AppButton(label: 'Add', icon: Icons.add_rounded, small: true, onPressed: _add),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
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
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Icon(Icons.cloud_off_rounded, size: 36, color: AppColors.ink400),
                const SizedBox(height: 10),
                Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                    onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Try again')),
              ]),
            )
          else if (_masters.isEmpty)
            const EmptyState(
              icon: Icons.shield_outlined,
              title: 'No masters found',
              subtitle: 'Try a different search, or add a new master.',
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('${_masters.length} ${_masters.length == 1 ? 'master' : 'masters'}',
                  style: AppTheme.body(size: 12, color: AppColors.ink500)),
            ),
            for (final m in _masters)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () => _open(m),
                  child: Row(children: [
                    AppAvatar('${m['name'] ?? '?'}'.isEmpty ? '?' : '${m['name']}', size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(
                            child: Text('${m['name'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                          ),
                          if (myId != null && myId == '${m['id']}') ...[
                            const SizedBox(width: 6),
                            const AppBadge('You'),
                          ],
                        ]),
                        const SizedBox(height: 2),
                        Text(
                          ['${m['email'] ?? ''}', '${m['phone'] ?? ''}'].where((x) => x.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                        ),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.ink400),
                  ]),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ── Add master bottom sheet (same fields + validation as the web modal) ──
class _AddMasterSheet extends StatefulWidget {
  const _AddMasterSheet();

  @override
  State<_AddMasterSheet> createState() => _AddMasterSheetState();
}

class _AddMasterSheetState extends State<_AddMasterSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit({bool link = false}) async {
    if (!link && !_formKey.currentState!.validate()) return;
    final auth = context.read<AuthState>();
    final userId = (auth.user?['_id'] ?? auth.user?['id'])?.toString();
    if (userId == null || userId.isEmpty) {
      setState(() => _error = 'You must be logged in to perform this action.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await MasterApi.createMaster(
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        createdByUserId: userId,
        linkExistingUser: link,
      );
      if (!mounted) return;
      _snack(context, 'Master account created. They can set a password via Forgot Password.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 409 && e.data?['code'] == 'USER_EXISTS') {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Account already exists'),
            content: Text('${e.data?['prompt'] ?? e.data?['message'] ?? 'Add the master role to this account?'}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add role')),
            ],
          ),
        );
        if (ok == true && mounted) {
          await _submit(link: true);
          return;
        }
      } else {
        setState(() => _error = (e.data?['message'] ?? e.message).toString());
      }
    } catch (e) {
      if (mounted) setState(() => _error = _errText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  InputDecoration _dec(String label, IconData icon, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: AppColors.ink500),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Add Master Account', style: AppTheme.display(size: 18)),
                const SizedBox(height: 6),
                Text(
                  'Creates a new Super Admin with full platform access. They set their own password via '
                  '"Forgot Password" using this email or phone. Other masters are notified.',
                  style: AppTheme.body(size: 12, color: AppColors.ink500),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec('Full Name', Icons.person_outline, hint: 'e.g. Priya Sundaram'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Please enter the full name' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _dec('Email', Icons.email_outlined, hint: 'priya@r06aero.com'),
                  validator: (v) =>
                      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email address.',
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: _dec('Phone', Icons.phone_outlined, hint: '9000000000'),
                  validator: (v) =>
                      RegExp(r'^[6-9]\d{9}$').hasMatch((v ?? '').trim()) ? null : 'Valid 10-digit number, starting with 6–9.',
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: AppTheme.body(size: 12, color: AppColors.signalRed)),
                ],
                const SizedBox(height: 20),
                AppButton(
                  label: _submitting ? 'Creating...' : 'Create Master Account',
                  fullWidth: true,
                  icon: Icons.add_rounded,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
