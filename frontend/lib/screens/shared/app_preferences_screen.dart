import 'package:flutter/material.dart';
import '../../services/push_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class AppPreferencesScreen extends StatefulWidget {
  const AppPreferencesScreen({super.key});

  @override
  State<AppPreferencesScreen> createState() => _AppPreferencesScreenState();
}

class _AppPreferencesScreenState extends State<AppPreferencesScreen> {
  bool _notifications = true;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final notifications = await PushService.isEnabled();

    if (mounted) {
      setState(() {
        _notifications = notifications;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('App Preferences')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 8),
          _sectionHeader('Notifications'),
          const SizedBox(height: 8),
          _switchTile(
            icon: Icons.notifications_outlined,
            title: 'Push Notifications',
            subtitle: 'Receive alerts for important updates',
            value: _notifications,
            onChanged: (v) async {
              setState(() => _notifications = v);
              await PushService.setEnabled(v);
              toast(context, 'Notifications: ${v ? "Enabled" : "Disabled"}');
            },
          ),
          const SizedBox(height: 24),
          _sectionHeader('About'),
          const SizedBox(height: 8),
          _infoTile(
            icon: Icons.info_outline_rounded,
            title: 'App Version',
            subtitle: '1.0.0',
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: AppTheme.body(
          size: 11.5,
          weight: FontWeight.w600,
          color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _switchTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.brightness == Brightness.dark ? const Color(0xFFE8E8E8) : AppColors.ink700),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTheme.body(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTheme.body(size: 11.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeTrackColor: AppColors.gold600,
          ),
        ],
      ),
    );
  }

  Widget _infoTile({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.brightness == Brightness.dark ? const Color(0xFFE8E8E8) : AppColors.ink700),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTheme.body(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTheme.body(size: 11.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}