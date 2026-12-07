import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// A soft-shadow rounded surface — the base building block used everywhere,
/// mirroring the web app's <Card>.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (theme.brightness == Brightness.dark ? const Color(0xFF1A2030) : AppTheme.adapt(AppColors.surface0)),
        borderRadius: BorderRadius.circular(kRadiusLg),
        border: Border.all(color: theme.brightness == Brightness.dark ? const Color(0xFF2A2F3D) : AppTheme.adapt(AppColors.surface200)),
        boxShadow: kPanelShadow,
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(kRadiusLg),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// Small pill status/label chip.
class AppBadge extends StatelessWidget {
  final String text;
  final Color? tone;
  const AppBadge(this.text, {super.key, this.tone});

  @override
  Widget build(BuildContext context) {
    final c = tone ?? AppColors.statusTone(text);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withOpacity(0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withOpacity(0.30)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTheme.body(size: 11, weight: FontWeight.w600, color: c),
      ),
    );
  }
}

/// Circular initials avatar, matches web <Avatar>.
class AppAvatar extends StatelessWidget {
  final String name;
  final double size;
  const AppAvatar(this.name, {super.key, this.size = 32});

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts[0].isEmpty) return '?';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    if (parts[1].isEmpty) return parts[0].substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: AppColors.goldSweep,
        shape: BoxShape.circle,
      ),
      child: Text(
        _initials,
        style: AppTheme.display(
          size: size * 0.38,
          weight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

enum AppBtnVariant { primary, secondary, ghost, danger }

class AppButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final AppBtnVariant variant;
  final bool small;
  final bool fullWidth;
  const AppButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.variant = AppBtnVariant.primary,
    this.small = false,
    this.fullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color bg;
    final Color fg;
    BoxBorder? border;
    switch (variant) {
      case AppBtnVariant.primary:
        bg = AppColors.navy900;
        fg = Colors.white;
        break;
      case AppBtnVariant.secondary:
        bg = theme.brightness == Brightness.dark ? const Color(0xFF1A2030) : AppTheme.adapt(AppColors.surface0);
        fg = theme.brightness == Brightness.dark ? const Color(0xFFE8E8E8) : AppColors.ink800;
        border = Border.all(color: theme.brightness == Brightness.dark ? const Color(0xFF2A2F3D) : AppTheme.adapt(AppColors.surface300));
        break;
      case AppBtnVariant.ghost:
        bg = Colors.transparent;
        fg = theme.brightness == Brightness.dark ? const Color(0xFFE8E8E8) : AppColors.ink700;
        break;
      case AppBtnVariant.danger:
        bg = AppColors.signalRed.withOpacity(0.10);
        fg = AppColors.signalRed;
        border = Border.all(color: AppColors.signalRed.withOpacity(0.3));
        break;
    }
    final content = Row(
      mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: small ? 15 : 17, color: fg),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.body(
                size: small ? 12.5 : 13.5, weight: FontWeight.w600, color: fg),
          ),
        ),
      ],
    );
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(kRadiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(kRadiusMd),
        onTap: onPressed,
        child: Container(
          padding: EdgeInsets.symmetric(
              horizontal: small ? 12 : 16, vertical: small ? 8 : 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kRadiusMd),
            border: border,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Section header used at top of most screens — eyebrow, title, description,
/// optional trailing action.
class PageHeader extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String? description;
  final Widget? action;
  const PageHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    this.description,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(eyebrow.toUpperCase(),
                    style: AppTheme.mono(
                        size: 11,
                        weight: FontWeight.w600,
                        color: AppColors.gold600)),
                const SizedBox(height: 3),
                Text(title, style: AppTheme.display(size: 21, color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900)),
                if (description != null) ...[
                  const SizedBox(height: 4),
                  Text(description!,
                      style: AppTheme.body(size: 12.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500)),
                ],
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final IconData? icon;
  final String? sub; // <-- ADDED
  final bool stacked; // icon on top, label wraps fully (for narrow 3-up rows)

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.icon,
    this.sub, // <-- ADDED
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chipTone = AppTheme.adaptText(valueColor ?? AppColors.gold600);
    // Horizontal layout — icon beside the text, not stacked above it — so
    // the card hugs its content height instead of a fixed aspect ratio
    // forcing a short block of text to float inside a much taller box
    // with dead space beneath it.
    if (stacked) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: chipTone.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 17, color: chipTone),
              ),
              const SizedBox(height: 8),
            ],
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  maxLines: 1,
                  style: AppTheme.display(
                      size: 19,
                      weight: FontWeight.w700,
                      color: valueColor ?? (theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900))),
            ),
            const SizedBox(height: 2),
            Text(label,
                style: AppTheme.body(size: 11.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500),
                maxLines: 2,
                softWrap: true),
          ],
        ),
      );
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: chipTone.withOpacity(0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: chipTone),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(
                        size: 19, weight: FontWeight.w700, color: valueColor ?? (theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900))),
                const SizedBox(height: 1),
                Text(label,
                    style: AppTheme.body(size: 11.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                // Renders the subtitle if provided
                if (sub != null && sub!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub!,
                      style: AppTheme.body(size: 10, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AppTabs extends StatelessWidget {
  final List<String> tabs;
  final String active;
  final ValueChanged<String> onChange;
  const AppTabs({super.key, required this.tabs, required this.active, required this.onChange});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 38,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final t = tabs[i];
          final isActive = t == active;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => onChange(t),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isActive ? AppColors.navy900 : (theme.brightness == Brightness.dark ? const Color(0xFF1A2030) : AppTheme.adapt(AppColors.surface0)),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                      color: isActive ? AppColors.navy900 : (theme.brightness == Brightness.dark ? const Color(0xFF2A2F3D) : AppTheme.adapt(AppColors.surface300))),
                ),
                alignment: Alignment.center,
                child: Text(t,
                    style: AppTheme.body(
                        size: 12.5,
                        weight: FontWeight.w600,
                        color: isActive ? Colors.white : (theme.brightness == Brightness.dark ? const Color(0xFFE8E8E8) : AppColors.ink700))),
              ),
            ),
          );
        },
      ),
    );
  }
}

class AppProgressBar extends StatelessWidget {
  final double value; // 0-100
  final Color? tone;
  const AppProgressBar({super.key, required this.value, this.tone});

  @override
  Widget build(BuildContext context) {
    final c = tone ?? (value >= 80
        ? AppColors.signalGreen
        : value >= 50
            ? AppColors.gold500
            : AppColors.signalRed);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 7,
        color: AppTheme.adapt(AppColors.surface200),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: (value.clamp(0, 100)) / 100,
          child: Container(color: c),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const EmptyState({super.key, required this.icon, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.gold100,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: AppColors.gold600, size: 26),
          ),
          const SizedBox(height: 14),
          Text(title, style: AppTheme.display(size: 15, color: theme.brightness == Brightness.dark ? const Color(0xFFF5F5F5) : AppColors.ink900)),
          const SizedBox(height: 4),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: AppTheme.body(size: 12.5, color: theme.brightness == Brightness.dark ? const Color(0xFF8A8D99) : AppColors.ink500)),
        ],
      ),
    );
  }
}

/// Snackbar helper — used everywhere dummy actions are "performed".
void toast(BuildContext context, String message, {bool success = true}) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: success
          ? (AppTheme.isDark ? const Color(0xFF2A3142) : AppColors.navy900)
          : AppColors.signalRed,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
      margin: const EdgeInsets.all(12),
      content: Row(
        children: [
          Icon(success ? Icons.check_circle_rounded : Icons.error_rounded,
              color: success ? AppColors.gold300 : Colors.white, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              // Fixed white: the snackbar fill is always dark/coloured, so don't run it through the dark-mode text mapping.
              style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Colors.white, fontWeight: FontWeight.w400),
            ),
          ),
        ],
      ),
    ),
  );
}