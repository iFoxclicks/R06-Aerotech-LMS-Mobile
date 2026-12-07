import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class HelpSupportScreen extends StatefulWidget {
  const HelpSupportScreen({super.key});

  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  final TextEditingController messageCtrl = TextEditingController();
  final TextEditingController subjectCtrl = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    messageCtrl.dispose();
    subjectCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitSupportRequest() async {
    final subject = subjectCtrl.text.trim();
    final message = messageCtrl.text.trim();

    if (subject.isEmpty) {
      toast(context, 'Please enter a subject');
      return;
    }
    if (message.isEmpty) {
      toast(context, 'Please enter your message');
      return;
    }

    setState(() => _isSubmitting = true);

    // TODO: Implement actual support request submission
    await Future.delayed(const Duration(seconds: 1));

    if (mounted) {
      setState(() => _isSubmitting = false);
      toast(context, 'Support request submitted');
      subjectCtrl.clear();
      messageCtrl.clear();
    }
  }

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (mounted) toast(context, 'Could not open link');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Help & Support')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.gold100.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(kRadiusMd),
              border: Border.all(color: AppColors.gold200),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.support_agent_rounded,
                  color: AppColors.gold700,
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Need help?',
                        style: AppTheme.display(
                          size: 15,
                          weight: FontWeight.w600,
                          color: AppColors.ink900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'We\'re here to assist you with any questions or issues.',
                        style: AppTheme.body(size: 12, color: AppColors.ink600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _sectionHeader('Quick Help'),
          const SizedBox(height: 8),
          _quickHelpTile(
            icon: Icons.menu_book_outlined,
            title: 'User Guide',
            subtitle: 'Learn how to use the app',
            onTap: () {
              // TODO: Open user guide
              toast(context, 'User Guide — Coming soon');
            },
          ),
          const SizedBox(height: 8),
          _quickHelpTile(
            icon: Icons.video_library_outlined,
            title: 'Video Tutorials',
            subtitle: 'Watch step-by-step guides',
            onTap: () {
              // TODO: Open video tutorials
              toast(context, 'Video Tutorials — Coming soon');
            },
          ),
          const SizedBox(height: 8),
          _quickHelpTile(
            icon: Icons.question_answer_outlined,
            title: 'FAQ',
            subtitle: 'Find answers to common questions',
            onTap: () {
              // TODO: Open FAQ
              toast(context, 'FAQ — Coming soon');
            },
          ),
          const SizedBox(height: 24),
          _sectionHeader('Contact Us'),
          const SizedBox(height: 8),
          _contactTile(
            icon: Icons.email_outlined,
            title: 'Email Support',
            subtitle: 'support@r06aerotech.in',
            onTap: () => _launchUrl('mailto:support@r06aerotech.in'),
          ),
          const SizedBox(height: 8),
          _contactTile(
            icon: Icons.phone_outlined,
            title: 'Call Support',
            subtitle: '+91 98765 43210',
            onTap: () => _launchUrl('tel:+919876543210'),
          ),
          const SizedBox(height: 8),
          _contactTile(
            icon: Icons.language_outlined,
            title: 'Visit Website',
            subtitle: 'www.r06aerotech.in',
            onTap: () => _launchUrl('https://www.r06aerotech.in'),
          ),
          const SizedBox(height: 24),
          _sectionHeader('Send us a message'),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Subject',
                  style: AppTheme.body(
                    size: 12,
                    weight: FontWeight.w600,
                    color: AppColors.ink700,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: subjectCtrl,
                  style: AppTheme.body(size: 14, color: AppColors.ink900),
                  decoration: InputDecoration(
                    hintText: 'Brief description of your issue',
                    hintStyle: AppTheme.body(size: 13, color: AppColors.ink400),
                    filled: true,
                    fillColor: AppTheme.adapt(AppColors.surface0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadiusSm),
                      borderSide: BorderSide(color: AppTheme.adapt(AppColors.surface300)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadiusSm),
                      borderSide: BorderSide(color: AppColors.gold400, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Message',
                  style: AppTheme.body(
                    size: 12,
                    weight: FontWeight.w600,
                    color: AppColors.ink700,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: messageCtrl,
                  maxLines: 5,
                  style: AppTheme.body(size: 14, color: AppColors.ink900),
                  decoration: InputDecoration(
                    hintText: 'Describe your issue in detail...',
                    hintStyle: AppTheme.body(size: 13, color: AppColors.ink400),
                    filled: true,
                    fillColor: AppTheme.adapt(AppColors.surface0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadiusSm),
                      borderSide: BorderSide(color: AppTheme.adapt(AppColors.surface300)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(kRadiusSm),
                      borderSide: BorderSide(color: AppColors.gold400, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AppButton(
                  label: _isSubmitting ? 'Sending...' : 'Send Message',
                  fullWidth: true,
                  onPressed: _isSubmitting ? null : _submitSupportRequest,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: AppTheme.body(
          size: 11.5,
          weight: FontWeight.w600,
          color: AppColors.ink500,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _quickHelpTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppTheme.adaptText(AppColors.ink700)),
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
                    color: AppColors.ink900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: AppTheme.adaptText(AppColors.ink400),
          ),
        ],
      ),
    );
  }

  Widget _contactTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.gold600),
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
                    color: AppColors.ink900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: AppTheme.adaptText(AppColors.ink400),
          ),
        ],
      ),
    );
  }
}
