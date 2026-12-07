import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'primitives.dart';

/// Standard "avatar + title/subtitle + trailing" row used throughout every
/// portal's list screens (teachers, students, colleges, leave rows, etc).
class RowCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;
  final IconData? leadingIcon;
  final bool useAvatar;
  final VoidCallback? onTap;
  const RowCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.leadingIcon,
    this.useAvatar = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          if (useAvatar)
            AppAvatar(title, size: 40)
          else
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.gold100,
                borderRadius: BorderRadius.circular(kRadiusMd),
              ),
              child: Icon(leadingIcon ?? Icons.description_outlined,
                  color: AppColors.gold600, size: 19),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppTheme.body(
                        size: 13.5, weight: FontWeight.w600, color: AppColors.ink900),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}
