import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../services/screen_protection.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

typedef J = Map<String, dynamic>;

String sv(dynamic v) => v == null ? '' : v.toString();
J asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<J> asList(dynamic v) => v is List ? v.map((e) => asMap(e)).toList() : <J>[];
num nv(dynamic v) => v is num ? v : (num.tryParse(sv(v)) ?? 0);

/// CRM palette. Same violet / navy / gold family as the web CRM, built on the app's own AppColors
/// so light + dark mode keep working through AppTheme.adapt.
class CrmC {
  CrmC._();
  static const violet = Color(0xFF7C3AED);
  static const violetDeep = Color(0xFF6D28D9);
  static const indigo = Color(0xFF4F46E5);
  static const teal = Color(0xFF0EA5E9);
  static const green = Color(0xFF10B981);
  static const amber = Color(0xFFF59E0B);
  static const rose = Color(0xFFEF4444);
  static const hero1 = Color(0xFF0D1F40);
  static const hero2 = Color(0xFF1E1938);
  static const hero3 = Color(0xFF2E2352);

  static Color card() => AppTheme.adapt(AppColors.surface0);
  static Color bg() => AppTheme.adapt(AppColors.surface50);
  static Color line() => AppTheme.adapt(AppColors.surface200);
  static Color soft() => AppTheme.adapt(AppColors.surface100);
  static Color ink() => AppTheme.adaptText(AppColors.ink900);
  static Color body() => AppTheme.adaptText(AppColors.ink700);
  static Color muted() => AppTheme.isDark ? const Color(0xFF8A8D99) : AppColors.ink500;
  static Color violetSoft() => AppTheme.isDark ? violet.withOpacity(.18) : const Color(0xFFF5F3FF);

  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [hero1, hero2, hero3],
  );
  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [violet, indigo],
  );

  static List<BoxShadow> shadow([double o = .06]) =>
      [BoxShadow(color: const Color(0xFF1E1938).withOpacity(o), blurRadius: 18, offset: const Offset(0, 6))];
}

/// Every icon the CRM uses, in one place (Lucide, same family as the web CRM).
class CrmIcons {
  CrmIcons._();
  static const dashboard = LucideIcons.layoutDashboard;
  static const leads = LucideIcons.users;
  static const pipeline = Icons.view_kanban_rounded;
  static const followups = LucideIcons.calendarClock;
  static const calendar = LucideIcons.calendarDays;
  static const tasks = LucideIcons.listChecks;
  static const automation = LucideIcons.zap;
  static const capture = LucideIcons.qrCode;
  static const team = LucideIcons.users;
  static const performance = LucideIcons.gauge;
  static const activity = LucideIcons.scrollText;
  static const reports = LucideIcons.barChart3;
  static const bell = LucideIcons.bell;
  static const profile = LucideIcons.user;
  static const phone = LucideIcons.phone;
  static const phoneCall = LucideIcons.phoneCall;
  static const phoneOff = LucideIcons.phoneOff;
  static const whatsapp = LucideIcons.messageCircle;
  static const mail = LucideIcons.mail;
  static const visit = LucideIcons.footprints;
  static const note = LucideIcons.pencil;
  static const search = LucideIcons.search;
  static const filter = LucideIcons.filter;
  static const plus = LucideIcons.plus;
  static const close = LucideIcons.x;
  static const check = LucideIcons.check;
  static const checkCircle = LucideIcons.checkCircle2;
  static const chevronRight = LucideIcons.chevronRight;
  static const chevronLeft = LucideIcons.chevronLeft;
  static const chevronDown = LucideIcons.chevronDown;
  static const lock = LucideIcons.lock;
  static const shield = LucideIcons.shieldCheck;
  static const logout = LucideIcons.logOut;
  static const menu = LucideIcons.menu;
  static const trendUp = LucideIcons.trendingUp;
  static const target = LucideIcons.target;
  static const flame = LucideIcons.flame;
  static const star = LucideIcons.star;
  static const pin = LucideIcons.mapPin;
  static const course = LucideIcons.graduationCap;
  static const college = LucideIcons.building2;
  static const alert = LucideIcons.alertTriangle;
  static const info = LucideIcons.alertCircle;
  static const inbox = LucideIcons.inbox;
  static const addUser = LucideIcons.userPlus;
  static const trophy = LucideIcons.trophy;
  static const refresh = LucideIcons.refreshCw;
  static const trash = LucideIcons.trash2;
  static const more = LucideIcons.moreVertical;
  static const flag = LucideIcons.flag;
  static const clock = LucideIcons.clock;
  static const send = LucideIcons.send;
  static const key = LucideIcons.keyRound;
  static const mic = LucideIcons.mic;
  static const sparkles = LucideIcons.sparkles;
  static const layers = LucideIcons.layers;

  static IconData forLog(String type) {
    switch (type) {
      case 'call':
        return phone;
      case 'whatsapp':
        return whatsapp;
      case 'email':
        return mail;
      case 'visit':
        return visit;
      case 'status':
        return flag;
      case 'assigned':
        return addUser;
      case 'followup':
        return followups;
      case 'created':
        return sparkles;
      case 'note':
        return note;
      default:
        return info;
    }
  }

  static Color forLogColor(String type) {
    switch (type) {
      case 'call':
        return CrmC.violet;
      case 'whatsapp':
        return CrmC.green;
      case 'email':
        return CrmC.teal;
      case 'visit':
        return CrmC.amber;
      case 'status':
        return CrmC.indigo;
      case 'created':
        return const Color(0xFFEC4899);
      default:
        return AppColors.ink500;
    }
  }
}

// ----------------------------------------------------------------------------------------------
// formatting helpers
// ----------------------------------------------------------------------------------------------
String initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  return p.take(2).map((e) => e[0]).join().toUpperCase();
}

DateTime? pd(dynamic v) => v == null ? null : DateTime.tryParse(sv(v))?.toLocal();
String fmtDate(dynamic v) {
  final d = pd(v);
  return d == null ? '—' : DateFormat('dd MMM yyyy').format(d);
}

String fmtDay(dynamic v) {
  final d = pd(v);
  return d == null ? '—' : DateFormat('dd MMM').format(d);
}

String fmtTime(dynamic v) {
  final d = pd(v);
  return d == null ? '—' : DateFormat('hh:mm a').format(d);
}

String fmtDateTime(dynamic v) {
  final d = pd(v);
  return d == null ? '—' : DateFormat('dd MMM, hh:mm a').format(d);
}

String timeAgo(dynamic v) {
  final d = pd(v);
  if (d == null) return '—';
  final s = DateTime.now().difference(d).inSeconds;
  if (s < 60) return 'just now';
  if (s < 3600) return '${s ~/ 60}m ago';
  if (s < 86400) return '${s ~/ 3600}h ago';
  if (s < 604800) return '${s ~/ 86400}d ago';
  return fmtDate(d);
}

bool isOverdue(dynamic v) {
  final d = pd(v);
  if (d == null) return false;
  final t = DateTime.now();
  return d.isBefore(DateTime(t.year, t.month, t.day));
}

bool isToday(dynamic v) {
  final d = pd(v);
  if (d == null) return false;
  final t = DateTime.now();
  return d.year == t.year && d.month == t.month && d.day == t.day;
}

String greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
}

Color priorityColor(String p) => p == 'Hot' ? CrmC.rose : (p == 'Cold' ? CrmC.teal : CrmC.amber);

// ----------------------------------------------------------------------------------------------
// building blocks
// ----------------------------------------------------------------------------------------------
class CrmCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Gradient? gradient;
  final Color? borderColor;
  const CrmCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.gradient,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? CrmC.card() : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor ?? CrmC.line()),
        boxShadow: CrmC.shadow(),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: box),
    );
  }
}

class CrmHeader extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String? desc;
  final Widget? action;
  const CrmHeader({super.key, required this.eyebrow, required this.title, this.desc, this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(eyebrow.toUpperCase(),
                    style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: CrmC.violet)),
                const SizedBox(height: 3),
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(size: 22, color: AppColors.ink900)),
                if (desc != null) ...[
                  const SizedBox(height: 3),
                  Text(desc!, style: AppTheme.body(size: 12.5, color: AppColors.ink500, height: 1.35)),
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

class CrmSectionTitle extends StatelessWidget {
  final String title;
  final String? sub;
  final Widget? trailing;
  const CrmSectionTitle(this.title, {super.key, this.sub, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTheme.display(size: 15, color: AppColors.ink900)),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(sub!, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class CrmPill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const CrmPill(this.text, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 11, color: color), const SizedBox(width: 4)] else ...[
            Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 11, weight: FontWeight.w700, color: color)),
          ),
        ],
      ),
    );
  }
}

class CrmAvatar extends StatelessWidget {
  final String name;
  final double size;
  final Color? ring;
  final String? presence; // online | away | offline
  const CrmAvatar(this.name, {super.key, this.size = 42, this.ring, this.presence});

  @override
  Widget build(BuildContext context) {
    final hue = (name.codeUnits.fold<int>(0, (a, b) => a + b) * 37) % 360;
    final c1 = HSLColor.fromAHSL(1, hue.toDouble(), .55, .52).toColor();
    final c2 = HSLColor.fromAHSL(1, ((hue + 40) % 360).toDouble(), .60, .42).toColor();
    Widget av = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [c1, c2], begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: ring == null ? null : Border.all(color: ring!, width: 2.5),
      ),
      child: Text(initials(name),
          style: AppTheme.display(size: size * .36, weight: FontWeight.w700, color: Colors.white)),
    );
    if (presence != null) {
      final pc = presence == 'online' ? CrmC.green : (presence == 'away' ? CrmC.amber : AppColors.ink400);
      av = Stack(clipBehavior: Clip.none, children: [
        av,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: size * .3,
            height: size * .3,
            decoration: BoxDecoration(
              color: pc,
              shape: BoxShape.circle,
              border: Border.all(color: CrmC.card(), width: 2),
            ),
          ),
        ),
      ]);
    }
    return av;
  }
}

/// Count-up gradient KPI tile. Height follows its content, so nothing is clipped on small phones.
class CrmKpi extends StatelessWidget {
  final String label;
  final num value;
  final String suffix;
  final IconData icon;
  final List<Color> colors;
  final String? sub;
  const CrmKpi({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.suffix = '',
    this.colors = const [CrmC.violet, CrmC.indigo],
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    final isInt = value % 1 == 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: colors.first.withOpacity(.28), blurRadius: 16, offset: const Offset(0, 8))],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -22,
            top: -22,
            child: Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(color: Colors.white.withOpacity(.12), shape: BoxShape.circle),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(size: 10, weight: FontWeight.w700, color: Colors.white70)),
                  ),
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: Colors.white.withOpacity(.2), borderRadius: BorderRadius.circular(10)),
                    child: Icon(icon, size: 15, color: Colors.white),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: value.toDouble()),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text('${isInt ? v.round() : v.toStringAsFixed(1)}$suffix',
                      style: AppTheme.display(size: 28, weight: FontWeight.w700, color: Colors.white, height: 1)),
                ),
              ),
              if (sub != null) ...[
                const SizedBox(height: 6),
                Text(sub!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(size: 11, color: Colors.white70)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Lays children out in `cols` equal columns with natural heights (no fixed aspect ratio, no overflow).
class CrmGrid extends StatelessWidget {
  final List<Widget> children;
  final int cols;
  final double gap;
  const CrmGrid({super.key, required this.children, this.cols = 2, this.gap = 12});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, c) {
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final ch in children) SizedBox(width: w, child: ch)],
      );
    });
  }
}

class CrmEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? sub;
  const CrmEmpty({super.key, required this.icon, required this.title, this.sub});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: CrmC.violetSoft(), shape: BoxShape.circle),
            child: Icon(icon, color: CrmC.violet, size: 26),
          ),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: AppTheme.display(size: 16, color: AppColors.ink900)),
          if (sub != null) ...[
            const SizedBox(height: 6),
            Text(sub!, textAlign: TextAlign.center, style: AppTheme.body(size: 12.5, color: AppColors.ink500, height: 1.4)),
          ],
        ],
      ),
    );
  }
}

class CrmError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const CrmError({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(color: CrmC.rose.withOpacity(.12), shape: BoxShape.circle),
              child: const Icon(LucideIcons.wifiOff, color: CrmC.rose, size: 24),
            ),
            const SizedBox(height: 14),
            Text('Could not load', style: AppTheme.display(size: 16, color: AppColors.ink900)),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
            const SizedBox(height: 16),
            CrmButton(label: 'Try again', icon: CrmIcons.refresh, onTap: onRetry, compact: true),
          ],
        ),
      ),
    );
  }
}

class CrmButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool loading;
  final bool compact;
  final bool outlined;
  final Color? color;
  const CrmButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.loading = false,
    this.compact = false,
    this.outlined = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !loading;
    final fg = outlined ? (color ?? CrmC.violet) : Colors.white;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
        else if (icon != null)
          Icon(icon, size: compact ? 15 : 17, color: fg),
        if (loading || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.body(size: compact ? 12.5 : 14, weight: FontWeight.w700, color: fg)),
        ),
      ],
    );
    return Opacity(
      opacity: enabled ? 1 : .6,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Ink(
            padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20, vertical: compact ? 10 : 14),
            decoration: BoxDecoration(
              gradient: outlined ? null : (color == null ? CrmC.primaryGradient : LinearGradient(colors: [color!, color!])),
              borderRadius: BorderRadius.circular(14),
              border: outlined ? Border.all(color: (color ?? CrmC.violet).withOpacity(.4), width: 1.4) : null,
              boxShadow: outlined ? null : [BoxShadow(color: (color ?? CrmC.violet).withOpacity(.28), blurRadius: 14, offset: const Offset(0, 6))],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Round icon button used for quick call / WhatsApp actions.
class CrmRoundAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;
  const CrmRoundAction({super.key, required this.icon, required this.color, this.onTap, this.size = 40, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final b = Material(
      color: color.withOpacity(.13),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: size, height: size, child: Icon(icon, size: size * .45, color: color)),
      ),
    );
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

class CrmChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;
  const CrmChip({super.key, required this.label, required this.selected, required this.onTap, this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    final c = color ?? CrmC.violet;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? c : CrmC.card(),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: selected ? c : CrmC.line()),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 13, color: selected ? Colors.white : c), const SizedBox(width: 6)],
              Text(label,
                  style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: selected ? Colors.white : AppColors.ink700)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A phone number that is only ever shown masked. Never selectable, never copyable.
class CrmMasked extends StatelessWidget {
  final String text;
  final double size;
  const CrmMasked(this.text, {super.key, this.size = 12.5});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(CrmIcons.lock, size: size - 1, color: CrmC.violet),
      const SizedBox(width: 5),
      Flexible(
        child: Text(text.isEmpty ? 'No number' : text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.mono(size: size, weight: FontWeight.w600, color: AppColors.ink700)),
      ),
    ]);
  }
}

class CrmSkeleton extends StatefulWidget {
  const CrmSkeleton({super.key});
  @override
  State<CrmSkeleton> createState() => _CrmSkeletonState();
}

class _CrmSkeletonState extends State<CrmSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final o = .35 + _c.value * .35;
        Widget bar(double w, double h) => Container(
              width: w,
              height: h,
              decoration: BoxDecoration(color: CrmC.soft().withOpacity(o + .2), borderRadius: BorderRadius.circular(8)),
            );
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            for (int i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CrmCard(
                  child: Row(children: [
                    Container(width: 44, height: 44, decoration: BoxDecoration(color: CrmC.soft().withOpacity(o + .2), shape: BoxShape.circle)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        bar(140, 12),
                        const SizedBox(height: 8),
                        bar(90, 10),
                      ]),
                    ),
                  ]),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Loads data, shows skeleton / error / content, supports pull-to-refresh and silent polling.
class CrmAsync<T> extends StatefulWidget {
  final Future<T> Function() loader;
  final Widget Function(BuildContext context, T data, Future<void> Function() refresh) builder;
  final Duration? poll;
  const CrmAsync({super.key, required this.loader, required this.builder, this.poll});

  @override
  State<CrmAsync<T>> createState() => _CrmAsyncState<T>();
}

class _CrmAsyncState<T> extends State<CrmAsync<T>> {
  T? _data;
  bool _has = false;
  Object? _err;
  bool _loading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.poll != null) {
      _timer = Timer.periodic(widget.poll!, (_) {
        if (mounted) _load(silent: true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && !_has) setState(() => _loading = true);
    try {
      final d = await widget.loader();
      if (!mounted) return;
      setState(() {
        _data = d;
        _has = true;
        _loading = false;
        _err = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent && _has) return;
      setState(() {
        _err = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && !_has) return const CrmSkeleton();
    if (_err != null && !_has) return CrmError(message: _err.toString(), onRetry: () => _load());
    return RefreshIndicator(
      color: CrmC.violet,
      onRefresh: () => _load(silent: true),
      child: widget.builder(context, _data as T, () => _load(silent: true)),
    );
  }
}

// ----------------------------------------------------------------------------------------------
// sheets, toasts, inputs
// ----------------------------------------------------------------------------------------------
Future<T?> crmSheet<T>(BuildContext context, {required Widget Function(BuildContext) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SheetFrame(child: builder(ctx)),
  );
}

class _SheetFrame extends StatelessWidget {
  final Widget child;
  const _SheetFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .92),
        decoration: BoxDecoration(
          color: CrmC.card(),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(width: 42, height: 4, decoration: BoxDecoration(color: CrmC.line(), borderRadius: BorderRadius.circular(4))),
          Flexible(child: child),
        ]),
      ),
    );
  }
}

class CrmSheetBody extends StatelessWidget {
  final String title;
  final String? sub;
  final List<Widget> children;
  final Widget? footer;
  const CrmSheetBody({super.key, required this.title, this.sub, required this.children, this.footer});

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppTheme.display(size: 18, color: AppColors.ink900)),
              if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: AppTheme.body(size: 12, color: AppColors.ink500))),
            ]),
          ),
          IconButton(onPressed: () => Navigator.pop(context), icon: Icon(CrmIcons.close, color: CrmC.muted())),
        ]),
      ),
      Flexible(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          children: children,
        ),
      ),
      if (footer != null)
        Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + MediaQuery.of(context).padding.bottom * .5),
          child: footer,
        ),
    ]);
  }
}

InputDecoration crmInput(String label, {String? hint, IconData? icon}) {
  OutlineInputBorder b(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    labelText: label,
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: CrmC.soft().withOpacity(AppTheme.isDark ? .6 : .55),
    prefixIcon: icon == null ? null : Icon(icon, size: 18, color: CrmC.muted()),
    labelStyle: AppTheme.body(size: 13, color: AppColors.ink500),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    enabledBorder: b(CrmC.line()),
    border: b(CrmC.line()),
    focusedBorder: b(CrmC.violet, 1.6),
  );
}

void crmToast(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    backgroundColor: error ? CrmC.rose : CrmC.hero2,
    content: Row(children: [
      Icon(error ? CrmIcons.alert : CrmIcons.checkCircle, color: Colors.white, size: 18),
      const SizedBox(width: 10),
      Expanded(child: Text(msg, style: AppTheme.body(size: 13, weight: FontWeight.w600, color: Colors.white))),
    ]),
  ));
}

/// Small stage selector row used by lead detail & pipeline.
class CrmDot extends StatelessWidget {
  final Color color;
  final double size;
  const CrmDot(this.color, {super.key, this.size = 8});
  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// Progress bar with rounded ends.
class CrmBar extends StatelessWidget {
  final double value; // 0..1
  final Color color;
  final double height;
  const CrmBar(this.value, {super.key, required this.color, this.height = 8});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Stack(children: [
        Container(height: height, color: CrmC.soft()),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => FractionallySizedBox(
            widthFactor: v,
            child: Container(height: height, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999))),
          ),
        ),
      ]),
    );
  }
}

/// Circular progress ring (goal rings in the dashboard hero).
class CrmRing extends StatelessWidget {
  final double value;
  final double size;
  final Color color;
  final Widget? center;
  final double stroke;
  const CrmRing({super.key, required this.value, required this.color, this.size = 72, this.center, this.stroke = 7});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v, color, stroke),
          child: Center(child: center),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  final Color color;
  final double stroke;
  _RingPainter(this.v, this.color, this.stroke);

  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromLTWH(stroke / 2, stroke / 2, s.width - stroke, s.height - stroke);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withOpacity(.16);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = color;
    canvas.drawArc(r, 0, math.pi * 2, false, track);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter o) => o.v != v || o.color != color;
}

/// Smooth area line chart (14-day trend). No chart package needed, so nothing to break.
class CrmSparkline extends StatelessWidget {
  final List<num> values;
  final Color color;
  final double height;
  const CrmSparkline(this.values, {super.key, this.color = CrmC.violet, this.height = 110});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutCubic,
        builder: (_, t, __) => CustomPaint(painter: _SparkPainter(values, color, t, CrmC.line())),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<num> v;
  final Color color;
  final double t;
  final Color grid;
  _SparkPainter(this.v, this.color, this.t, this.grid);

  @override
  void paint(Canvas canvas, Size s) {
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (int i = 0; i < 4; i++) {
      final y = s.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(s.width, y), g);
    }
    if (v.length < 2) return;
    final maxV = math.max(1, v.map((e) => e.toDouble()).reduce(math.max));
    final pad = 6.0;
    Offset pt(int i) => Offset(
          s.width * i / (v.length - 1),
          pad + (s.height - pad * 2) * (1 - (v[i].toDouble() / maxV) * t),
        );
    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (int i = 1; i < v.length; i++) {
      final a = pt(i - 1), b = pt(i);
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(path)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withOpacity(.28), color.withOpacity(0)],
        ).createShader(Rect.fromLTWH(0, 0, s.width, s.height)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    final last = pt(v.length - 1);
    canvas.drawCircle(last, 5, Paint()..color = color);
    canvas.drawCircle(last, 9, Paint()..color = color.withOpacity(.2));
  }

  @override
  bool shouldRepaint(covariant _SparkPainter o) => o.t != t || o.v != v;
}

/// Donut chart for lead sources.
class CrmDonut extends StatelessWidget {
  final List<MapEntry<Color, double>> parts;
  final double size;
  final Widget? center;
  const CrmDonut({super.key, required this.parts, this.size = 130, this.center});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _DonutPainter(parts, CrmC.soft()), child: Center(child: center)),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<MapEntry<Color, double>> parts;
  final Color track;
  _DonutPainter(this.parts, this.track);

  @override
  void paint(Canvas canvas, Size s) {
    const stroke = 18.0;
    final r = Rect.fromLTWH(stroke / 2, stroke / 2, s.width - stroke, s.height - stroke);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..color = track);
    final total = parts.fold<double>(0, (a, b) => a + b.value);
    if (total <= 0) return;
    double start = -math.pi / 2;
    for (final p in parts) {
      final sweep = math.pi * 2 * (p.value / total);
      canvas.drawArc(r, start + .03, math.max(0, sweep - .06), false,
          Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..strokeCap = StrokeCap.round..color = p.key);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter o) => true;
}

/// Wraps a CRM screen with the same protection the LMS uses for protected documents:
///  - Android: FLAG_SECURE (no screenshots / recordings, hidden in recents)
///  - iOS: content is covered while the screen is being recorded or mirrored
/// Also clamps the text scale so large system fonts can never push the layout out of bounds.
class CrmSecure extends StatefulWidget {
  final Widget child;
  const CrmSecure({super.key, required this.child});
  @override
  State<CrmSecure> createState() => _CrmSecureState();
}

class _CrmSecureState extends State<CrmSecure> {
  @override
  void initState() {
    super.initState();
    ScreenProtection.enable();
  }

  @override
  void dispose() {
    ScreenProtection.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final scaler = mq.textScaler.clamp(minScaleFactor: .9, maxScaleFactor: 1.15);
    return MediaQuery(
      data: mq.copyWith(textScaler: scaler),
      child: ValueListenableBuilder<bool>(
        valueListenable: ScreenProtection.recording,
        builder: (_, rec, child) => Stack(children: [
          child!,
          if (rec)
            Positioned.fill(
              child: Container(
                color: CrmC.hero1,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.shieldAlert, color: Colors.white, size: 44),
                  const SizedBox(height: 16),
                  Text('Screen recording detected',
                      textAlign: TextAlign.center, style: AppTheme.display(size: 18, color: Colors.white)),
                  const SizedBox(height: 8),
                  Text('Lead data is hidden while the screen is recorded or mirrored.',
                      textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: Colors.white70)),
                ]),
              ),
            ),
        ]),
        child: widget.child,
      ),
    );
  }
}


/// Use for every screen pushed from inside the CRM, so it gets the same screenshot protection
/// and text-scale clamp as the shell (pushed routes sit above the shell in the widget tree).
Route<T> crmRoute<T>(Widget page) => MaterialPageRoute<T>(builder: (_) => CrmSecure(child: page));
