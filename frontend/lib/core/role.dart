import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

enum AppRole { master, director, teacher, student }

extension AppRoleX on AppRole {
  String get label => switch (this) {
        AppRole.master => 'Master Admin',
        AppRole.director => 'Director',
        AppRole.teacher => 'Teacher',
        AppRole.student => 'Student',
      };

  String get subtitle => switch (this) {
        AppRole.master => 'Super Admin · All Institutions',
        AppRole.director => 'R06 Arts College',
        AppRole.teacher => 'Aerospace Engineering Dept.',
        AppRole.student => 'Semester 5 · Aerospace Engg.',
      };

  Color get color => switch (this) {
        AppRole.master => AppColors.navy900,
        AppRole.director => AppColors.navy700,
        AppRole.teacher => AppColors.gold600,
        AppRole.student => AppColors.signalBlue,
      };

  IconData get icon => switch (this) {
        AppRole.master => Icons.workspace_premium_rounded,
        AppRole.director => Icons.admin_panel_settings_rounded,
        AppRole.teacher => Icons.school_rounded,
        AppRole.student => Icons.menu_book_rounded,
      };

  String get demoName => switch (this) {
        AppRole.master => 'Arjun Iyer',
        AppRole.director => 'Dr. Anand Rajan',
        AppRole.teacher => 'Dr. Meera Krishnan',
        AppRole.student => 'Sneha Varma',
      };
}

/// Maps a backend role string ("master", "director", ...) to [AppRole], or null if unknown.
AppRole? appRoleFromString(String? value) {
  for (final r in AppRole.values) {
    if (r.name == value) return r;
  }
  return null;
}