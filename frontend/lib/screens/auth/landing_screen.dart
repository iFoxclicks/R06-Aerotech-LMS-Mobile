import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'login_screen.dart';
import '../crm/crm_login_screen.dart';

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.navy950),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: [
              const Spacer(flex: 3),
              Image.asset(
                'assets/images/r06_logo.png',
                width: 230,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 20),
              Text('LMS & College Administration',
                  style: AppTheme.body(size: 13.5, color: AppColors.mist300)),
              const SizedBox(height: 6),
              Text('Master · Director · Teacher · Student',
                  style: AppTheme.mono(size: 11, color: AppColors.gold300)),
              const Spacer(flex: 4),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold400,
                    foregroundColor: AppColors.navy950,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(kRadiusMd)),
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const LoginScreen()));
                  },
                  child: Text('Get Started',
                      style: AppTheme.body(size: 14.5, weight: FontWeight.w700, color: AppTheme.onGold)),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.gold300,
                    side: BorderSide(color: AppColors.gold300.withOpacity(0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                  ),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrmLoginScreen())),
                  child: Text('CRM Staff Login', style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.gold300)),
                ),
              ),
              const SizedBox(height: 28),
              Text('',
                  style: AppTheme.body(size: 11, color: AppColors.mist400)),
              const SizedBox(height: 22),
            ],
          ),
        ),
      ),
    );
  }
}
