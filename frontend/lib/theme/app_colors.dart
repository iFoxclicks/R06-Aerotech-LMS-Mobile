import 'package:flutter/material.dart';

/// Colors ported 1:1 from the R06 Aerotech LMS web app's Tailwind config
/// so the mobile app matches the web brand exactly.
class AppColors {
  AppColors._();

  // Navy — sidebar / primary chrome
  static const navy950 = Color(0xFF08142B);
  static const navy900 = Color(0xFF0D1F40);
  static const navy800 = Color(0xFF132A52);
  static const navy700 = Color(0xFF1A3563);
  static const navy600 = Color(0xFF2A4676);
  static const navy500 = Color(0xFF455D87);

  // Gold / bronze accent
  static const gold50 = Color(0xFFFCF6EF);
  static const gold100 = Color(0xFFF7E9D6);
  static const gold200 = Color(0xFFEED4AF);
  static const gold300 = Color(0xFFE3BD8B);
  static const gold400 = Color(0xFFD4A06A);
  static const gold500 = Color(0xFFC08E58);
  static const gold600 = Color(0xFFA3754A);
  static const gold700 = Color(0xFF845E3C);

  // Surface — light neutral bg/cards
  static const surface0 = Color(0xFFFFFFFF);
  static const surface50 = Color(0xFFF9F8F7);
  static const surface100 = Color(0xFFF3F1EF);
  static const surface200 = Color(0xFFE8E5E1);
  static const surface300 = Color(0xFFD8D4CE);

  // Ink — text
  static const ink950 = Color(0xFF1E2029);
  static const ink900 = Color(0xFF252836);
  static const ink800 = Color(0xFF333648);
  static const ink700 = Color(0xFF4B4E5F);
  static const ink600 = Color(0xFF6B6E7D);
  static const ink500 = Color(0xFF8A8D99);
  static const ink400 = Color(0xFFA6A8B2);

  // Mist
  static const mist50 = Color(0xFFF5F6F8);
  static const mist100 = Color(0xFFECEDF1);
  static const mist200 = Color(0xFFDBDCE3);
  static const mist300 = Color(0xFFB7B9C6);
  static const mist400 = Color(0xFF8A8D99);

  // Signal colors
  static const signalGreen = Color(0xFF179360);
  static const signalAmber = Color(0xFFFEB013);
  static const signalRed = Color(0xFFEF4B5F);
  static const signalBlue = Color(0xFF0C6FDA);
  static const signalTeal = Color(0xFF21B5B8);
  static const signalOrange = Color(0xFFFD6E0B);

  static const iconNavy = Color(0xFF142C57);
  static const iconGold = Color(0xFFD4A06A);

  static const goldSweep = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gold300, gold400, gold600],
  );

  /// Portal accent — every portal uses the same navy/gold brand,
  /// distinguished by a small role-color chip rather than a full retheme.
  static const master = navy900;
  static const director = navy800;
  static const teacher = gold600;
  static const student = signalBlue;

  static Color statusTone(String status) {
    switch (status.toLowerCase()) {
      case 'active':
      case 'approved':
      case 'present':
      case 'published':
      case 'completed':
      case 'passed':
      case 'success':
        return signalGreen;
      case 'pending':
      case 'in review':
      case 'processing':
      case 'draft':
      case 'awaiting':
      case 'ongoing':
        return signalAmber;
      case 'rejected':
      case 'absent':
      case 'missed':
      case 'failed':
      case 'flagged':
      case 'overdue':
      case 'locked':
        return signalRed;
      case 'info':
      case 'submitted':
        return signalBlue;
      default:
        return mist400;
    }
  }
}