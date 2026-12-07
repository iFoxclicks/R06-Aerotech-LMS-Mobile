import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/nav_item.dart';
import '../../core/role.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/user_avatar.dart';
import '../auth/landing_screen.dart';
import 'profile_screen.dart';
import '../teacher/teacher_profile_screen.dart';
import 'role_switcher.dart';

class MenuScreen extends StatelessWidget {
  final AppRole role;
  final List<NavGroup> groups;

  const MenuScreen({
    super.key,
    required this.role,
    required this.groups,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthState>();
    final displayName = (auth.user?['name'] as String?)?.trim();
    final name = (displayName != null && displayName.isNotEmpty) ? displayName : role.label;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.appBarTheme.backgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: theme.appBarTheme.foregroundColor ?? AppTheme.adaptText(AppColors.ink900)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Menu', style: AppTheme.display(size: 17, color: theme.appBarTheme.foregroundColor ?? AppColors.ink900)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Profile header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: AppCard(
                child: InkWell(
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => role == AppRole.teacher
                          ? Scaffold(
                              backgroundColor: AppTheme.adapt(AppColors.surface50),
                              appBar: AppBar(title: const Text('Profile & KYC')),
                              body: const SafeArea(child: TeacherProfileScreen()),
                            )
                          : ProfileScreen(role: role),
                    ));
                  },
                  child: Row(
                    children: [
                      UserAvatar(role: role, name: name, size: 46),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name,
                                style: AppTheme.display(size: 14.5, color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900)),
                            Text(role.label, style: AppTheme.body(size: 11, color: AppColors.gold600)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: theme.brightness == Brightness.dark ? const Color(0xFF6B6E7D) : AppColors.ink500, size: 20),
                    ],
                  ),
                ),
              ),
            ),
            // Navigation groups
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final group in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
                      child: Text(group.title.toUpperCase(),
                          style: AppTheme.mono(size: 10.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500, weight: FontWeight.w600)),
                    ),
                    ...group.items.map((item) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      child: AppCard(
                        child: ListTile(
                          dense: true,
                          leading: Icon(item.icon, size: 19, color: AppTheme.adaptText(role.color)),
                          title: Text(item.label, style: AppTheme.body(size: 13, color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900)),
                          onTap: () {
                            Navigator.of(context).push(MaterialPageRoute(
                              builder: (ctx) => Scaffold(
                                backgroundColor: theme.scaffoldBackgroundColor,
                                // back arrow appears automatically because this page is pushed
                                appBar: AppBar(title: Text(item.label)),
                                body: SafeArea(child: Material(color: theme.scaffoldBackgroundColor, child: item.builder(ctx))))));
                          },
                        ),
                      ),
                    )),
                  ],
                  const SizedBox(height: 12),
                  if (auth.roles.length > 1)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      child: AppCard(
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.swap_horiz_rounded, size: 19, color: AppTheme.adaptText(role.color)),
                          title: Text('Switch Role', style: AppTheme.body(size: 13, color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900)),
                          onTap: () => showRoleSwitcher(context),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: AppCard(
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.logout_rounded, size: 19, color: AppColors.signalRed),
                        title: Text('Log Out', style: AppTheme.body(size: 13, color: AppColors.signalRed)),
                        onTap: () {
                          // Previously used pushNamedAndRemoveUntil('/', ...),
                          // but this app has no named-routes table (main.dart
                          // uses `home:`, not `routes:`), so that threw a
                          // "could not find a generator for route '/'" error
                          // instead of logging out. Also never actually
                          // cleared the session — fixed both here.
                          context.read<AuthState>().logout();
                          Navigator.of(context).pushAndRemoveUntil(
                            MaterialPageRoute(builder: (_) => const LandingScreen()),
                            (route) => false,
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}