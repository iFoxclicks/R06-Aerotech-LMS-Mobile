import 'package:flutter/material.dart';
import '../../core/role.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Shown after the user taps Sign in when one email/phone + password holds more than one
/// portal. Pops with the chosen role string ("master", "teacher", ...), or null if cancelled.
class ChoosePortalScreen extends StatelessWidget {
  final String? name;
  final List<String> roles;
  const ChoosePortalScreen({super.key, required this.name, required this.roles});

  @override
  Widget build(BuildContext context) {
    const order = ['master', 'director', 'teacher', 'student'];
    final sorted = order.where(roles.contains).toList();
    final first = (name ?? '').trim().split(' ').first;

    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.navy950),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            if (first.isNotEmpty)
              Text('WELCOME BACK, ${first.toUpperCase()}',
                  style: AppTheme.mono(size: 11, color: AppColors.gold300)),
            const SizedBox(height: 8),
            Text('Which portal today?',
                style: AppTheme.display(size: 28, weight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 6),
            Text('One account, ${sorted.length} portals. You can switch any time after signing in.',
                style: AppTheme.body(size: 13, color: AppColors.mist300)),
            const SizedBox(height: 24),
            for (final r in sorted) ...[
              _PortalCard(roleKey: r),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    );
  }
}

class _PortalCard extends StatelessWidget {
  final String roleKey;
  const _PortalCard({required this.roleKey});

  @override
  Widget build(BuildContext context) {
    final role = appRoleFromString(roleKey);
    if (role == null) return const SizedBox.shrink();
    final needs2FA = roleKey == 'master' || roleKey == 'director';
    final accent = role == AppRole.teacher || role == AppRole.student ? AppColors.gold400 : AppColors.navy800;
    final white = Colors.white;

    return Material(
      color: AppTheme.adapt(accent).withOpacity(role == AppRole.teacher ? 0.85 : 1),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.pop(context, roleKey),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(role.icon, color: white),
                  ),
                  const Spacer(),
                  if (needs2FA)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.shield_outlined, size: 13, color: white),
                        const SizedBox(width: 4),
                        Text('2FA', style: AppTheme.mono(size: 10.5, color: white)),
                      ]),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(role.label,
                  style: AppTheme.display(size: 20, weight: FontWeight.w700, color: white)),
              const SizedBox(height: 4),
              Row(children: [
                Text('Continue',
                    style: AppTheme.body(size: 13, weight: FontWeight.w600, color: white)),
                const SizedBox(width: 6),
                Icon(Icons.arrow_forward_rounded, size: 15, color: white),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}