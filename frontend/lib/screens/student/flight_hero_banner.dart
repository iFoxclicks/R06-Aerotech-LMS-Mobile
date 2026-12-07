import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

class FlightHeroBanner extends StatefulWidget {
  final String greeting;
  final String name;
  final String eyebrow;
  final String hint;

  final int level;
  final int xpIntoLevel;
  final int xpForNextLevel;

  final int streakDays;
  final int? rank;
  final int? rankOf;

  final VoidCallback onResume;
  final VoidCallback onAssess;

  const FlightHeroBanner({
    super.key,
    required this.greeting,
    required this.name,
    required this.eyebrow,
    required this.hint,
    required this.level,
    required this.xpIntoLevel,
    required this.xpForNextLevel,
    required this.streakDays,
    this.rank,
    this.rankOf,
    required this.onResume,
    required this.onAssess,
  });

  @override
  State<FlightHeroBanner> createState() => _FlightHeroBannerState();
}

class _FlightHeroBannerState extends State<FlightHeroBanner>
    with TickerProviderStateMixin {
  late final AnimationController _fly;
  late final AnimationController _intro;
  late final Animation<double> _fill;

  @override
  void initState() {
    super.initState();
    // The plane loops from left to right
    _fly = AnimationController(vsync: this, duration: const Duration(seconds: 6))
      ..repeat();

    final pct = widget.xpForNextLevel <= 0
        ? 0.0
        : (widget.xpIntoLevel / widget.xpForNextLevel).clamp(0.0, 1.0);
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _fill = Tween<double>(begin: 0.0, end: pct).animate(
      CurvedAnimation(parent: _intro, curve: Curves.easeOutCubic),
    );
    _intro.forward();
  }

  @override
  void dispose() {
    _fly.dispose();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // 1. Sky Background
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.navy950, AppColors.navy800, AppColors.navy700],
                  ),
                ),
              ),
            ),
            // 2. Twinkling stars
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _fly,
                builder: (_, __) =>
                    CustomPaint(painter: _StarFieldPainter(_fly.value)),
              ),
            ),
            // 3. The Large Flight Path & Plane (positioned to overlap text slightly)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _fly,
                builder: (_, __) =>
                    CustomPaint(painter: _FlightPathPainter(_fly.value)),
              ),
            ),
            // 4. Main Content
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.eyebrow.isNotEmpty)
                    Text(
                      widget.eyebrow.toUpperCase(),
                      style: AppTheme.mono(size: 10, color: AppColors.gold300)
                          .copyWith(letterSpacing: 1.2),
                    ),
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${widget.greeting}, '),
                      TextSpan(
                        text: widget.name,
                        style: const TextStyle(color: AppColors.gold300),
                      ),
                    ]),
                    style: AppTheme.display(size: 22, color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  // Limit text width so the plane doesn't crash into it
                  SizedBox(
                    width: MediaQuery.of(context).size.width * 0.65,
                    child: Text(
                      widget.hint,
                      style: AppTheme.body(size: 12, color: AppTheme.adaptText(Colors.white70))
                          .copyWith(height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // XP flight bar
                  _XpFlightBar(
                    level: widget.level,
                    into: widget.xpIntoLevel,
                    next: widget.xpForNextLevel,
                    fill: _fill,
                  ),
                  const SizedBox(height: 14),

                  // Streak + rank chips
                  Row(
                    children: [
                      _StatChip(
                        icon: Icons.local_fire_department_rounded,
                        color: AppColors.signalAmber,
                        label: '${widget.streakDays} day streak',
                      ),
                      if (widget.rank != null && widget.rankOf != null) ...[
                        const SizedBox(width: 8),
                        _StatChip(
                          icon: Icons.emoji_events_rounded,
                          color: AppColors.gold400,
                          label: 'Rank #${widget.rank} of ${widget.rankOf}',
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),

                  // CTA buttons
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: widget.onResume,
                          icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
                          label: const Text('Resume', overflow: TextOverflow.ellipsis),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.gold400,
                            foregroundColor: AppColors.navy950,
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: widget.onAssess,
                          icon: const Icon(Icons.quiz_rounded, size: 18),
                          label: const Text('Assessment', overflow: TextOverflow.ellipsis),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white, // hero card is navy in both modes, so keep a solid light button
                            foregroundColor: AppColors.navy900,
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _XpFlightBar extends StatelessWidget {
  final int level;
  final int into;
  final int next;
  final Animation<double> fill;

  const _XpFlightBar({
    required this.level,
    required this.into,
    required this.next,
    required this.fill,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: fill,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('LEVEL $level',
                    style: AppTheme.mono(size: 10, color: AppColors.gold300)),
                const Spacer(),
                Text('$into / $next XP',
                    style: AppTheme.mono(size: 10, color: AppTheme.adaptText(Colors.white70))),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth;
              final tipX = (w * fill.value).clamp(6.0, w - 6.0);
              return SizedBox(
                height: 18,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Track
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 6,
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    // Fill
                    Positioned(
                      left: 0,
                      top: 6,
                      width: w * fill.value,
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [AppColors.gold300, AppColors.gold500],
                          ),
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.gold400.withOpacity(0.5),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Plane marker at the tip of the XP bar
                    Positioned(
                      left: tipX - 9,
                      top: 0,
                      child: Transform.rotate(
                        angle: math.pi / 2, // Point right
                        child: const Icon(Icons.flight_rounded,
                            size: 18, color: AppColors.gold400),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;

  const _StatChip({
    required this.icon,
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final white = Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: white.withOpacity(0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: white.withOpacity(0.15)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(label,
            style: AppTheme.body(
                size: 11, weight: FontWeight.w600, color: white)),
      ]),
    );
  }
}

// ---------- Painters ----------

class _StarFieldPainter extends CustomPainter {
  final double t;
  _StarFieldPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(7);
    final p = Paint();
    for (var i = 0; i < 30; i++) {
      final x = rnd.nextDouble() * size.width;
      final y = rnd.nextDouble() * size.height;
      final r = 0.4 + rnd.nextDouble() * 1.2;
      final twinkle = 0.5 + 0.5 * math.sin(t * 2 * math.pi + i * 1.7);
      p.color = Colors.white.withOpacity(0.10 + 0.30 * twinkle);
      canvas.drawCircle(Offset(x, y), r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _StarFieldPainter old) => old.t != t;
}

class _FlightPathPainter extends CustomPainter {
  final double progress;
  _FlightPathPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    // A long, sweeping curve from bottom-left to top-right
    final path = Path()
      ..moveTo(size.width * 0.1, size.height * 0.9)
      ..quadraticBezierTo(
        size.width * 0.6, size.height * 0.9,
        size.width * 0.95, size.height * 0.25,
      );

    // 1. Draw the full dashed path (faint background path)
    final dash = Paint()
      ..color = Colors.white.withOpacity(0.20)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final m in path.computeMetrics()) {
      double d = 0;
      while (d < m.length) {
        final end = math.min(d + 6, m.length);
        canvas.drawPath(m.extractPath(d, end), dash);
        d = end + 6;
      }
    }

    // 2. Calculate plane position
    final m = path.computeMetrics().first;
    final offset = m.length * progress;
    final tangent = m.getTangentForOffset(offset);
    if (tangent == null) return;

    // 3. Draw glowing contrail behind the plane
    final trailStart = (offset - 60).clamp(0.0, m.length);
    final trail = Paint()
      ..shader = LinearGradient(
        colors: [Colors.transparent, AppColors.gold400.withOpacity(0.8)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    
    canvas.drawPath(m.extractPath(trailStart, offset), trail);

    // 4. Draw the large plane
    canvas.save();
    canvas.translate(tangent.position.dx, tangent.position.dy);
    // Tangent angle + 45 degrees to point up/right like the web
    canvas.rotate(tangent.angle + math.pi / 4); 
    
    // Add a soft glow behind the plane
    canvas.drawCircle(
      Offset.zero,
      20,
      Paint()
        ..color = AppColors.gold400.withOpacity(0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15),
    );

    // Draw the plane icon very large (Scale up!)
    final icon = Icons.flight_rounded;
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: 48, // <--- MASSIVE INCREASE HERE (from 20)
          color: Colors.white,
          shadows: [
            Shadow(color: Colors.black.withOpacity(0.3), blurRadius: 4, offset: const Offset(2, 2)),
            Shadow(color: AppColors.gold400.withOpacity(0.8), blurRadius: 12),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FlightPathPainter old) =>
      old.progress != progress;
}