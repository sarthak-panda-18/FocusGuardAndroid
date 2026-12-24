import 'dart:math' as math;
import 'package:flutter/material.dart';

class EmberPalette {
  final bool isDark;
  final Color bg;
  final Color surface;
  final Color surface2;
  final Color subtle;
  final Color border;
  final Color text;
  final Color muted;
  final Color accent;
  final Color heroStart;
  final Color heroMid;
  final Color heroEnd;
  final Color heroBorder;
  final Color heroFg;
  final Color success;
  final Color warning;
  final Color barIdle;

  const EmberPalette._({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.subtle,
    required this.border,
    required this.text,
    required this.muted,
    required this.accent,
    required this.heroStart,
    required this.heroMid,
    required this.heroEnd,
    required this.heroBorder,
    required this.heroFg,
    required this.success,
    required this.warning,
    required this.barIdle,
  });

  static const dark = EmberPalette._(
    isDark: true,
    bg: Color(0xFF14110F),
    surface: Color(0xFF1E1916),
    surface2: Color(0xFF28211D),
    subtle: Color(0xFF302722),
    border: Color(0xFF3A302A),
    text: Color(0xFFF5EFE8),
    muted: Color(0xFFA89B8F),
    accent: Color(0xFFDC7B4A),
    heroStart: Color(0xFF3E3027),
    heroMid: Color(0xFF30241D),
    heroEnd: Color(0xFF241B15),
    heroBorder: Color(0x66DC7B4A),
    heroFg: Color(0xFFFFFFFF),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFE9A36B),
    barIdle: Color(0xFF3A2F28),
  );

  static const light = EmberPalette._(
    isDark: false,
    bg: Color(0xFFF3EFE7),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF7F2EA),
    subtle: Color(0xFFF3E7DC),
    border: Color(0xFFEAE2D6),
    text: Color(0xFF2F2620),
    muted: Color(0xFF95867A),
    accent: Color(0xFFC9683A),
    heroStart: Color(0xFF3B2D24),
    heroMid: Color(0xFF30241D),
    heroEnd: Color(0xFF271D17),
    heroBorder: Color(0xFF30241D),
    heroFg: Color(0xFFFFFFFF),
    success: Color(0xFF2E8555),
    warning: Color(0xFFC97A1F),
    barIdle: Color(0xFFEADCCF),
  );

  LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [heroStart, heroMid, heroEnd],
      );
}

/// GPU-cached calm warm cream / espresso backdrop with ultra-soft ambient depth (zero per-frame cost).
class EmberBackdropTexture extends StatelessWidget {
  final EmberPalette p;
  const EmberBackdropTexture({super.key, required this.p});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _AmbientWashPainter(isDark: p.isDark, bg: p.bg, accent: p.accent),
        size: Size.infinite,
      ),
    );
  }
}

class _AmbientWashPainter extends CustomPainter {
  final bool isDark;
  final Color bg;
  final Color accent;
  _AmbientWashPainter({required this.isDark, required this.bg, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Subtle diagonal warm tonal base gradient (paper / brushed espresso feel)
    final topColor = Color.lerp(bg, accent, isDark ? 0.035 : 0.025) ?? bg;
    final botColor = Color.lerp(bg, Colors.black, isDark ? 0.16 : 0.03) ?? bg;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topColor, bg, botColor],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    // 2. Soft top-right terracotta ambient bloom
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.92, -0.84),
          radius: 1.05,
          colors: [
            accent.withValues(alpha: isDark ? 0.14 : 0.08),
            bg.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // 3. Soft mid-left balancing warm sand/espresso bloom
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.92, 0.15),
          radius: 0.85,
          colors: [
            (isDark ? const Color(0xFF5A4030) : const Color(0xFFE3D2BD))
                .withValues(alpha: isDark ? 0.13 : 0.34),
            bg.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // 4. Bottom-right subtle depth pool
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.75, 0.92),
          radius: 0.9,
          colors: [
            (isDark ? const Color(0xFF3E2D22) : const Color(0xFFE8DAC8))
                .withValues(alpha: isDark ? 0.18 : 0.28),
            bg.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // 5. Fine architectural micro-dot grid texture (cached once by RepaintBoundary)
    final dotPaint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF5C4738))
          .withValues(alpha: isDark ? 0.028 : 0.036);
    const step = 22.0;
    for (double y = 11.0; y < size.height; y += step) {
      final offsetX = ((y ~/ step).isOdd) ? step * 0.5 : 0.0;
      for (double x = offsetX; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 0.75, dotPaint);
      }
    }

    // 6. Ultra-fine organic stationery grain (deterministic pseudo-random, zero flicker)
    final rng = math.Random(42);
    final grainLight = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.022 : 0.14);
    final grainDark = Paint()
      ..color = const Color(0xFF3A281C).withValues(alpha: isDark ? 0.08 : 0.028);
    final count = ((size.width * size.height) / 1400).clamp(180, 750).toInt();
    for (int i = 0; i < count; i++) {
      final gx = rng.nextDouble() * size.width;
      final gy = rng.nextDouble() * size.height;
      final r = 0.55 + rng.nextDouble() * 0.65;
      canvas.drawCircle(Offset(gx, gy), r, i.isEven ? grainLight : grainDark);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientWashPainter old) =>
      old.isDark != isDark || old.bg != bg || old.accent != accent;
}

/// Tiny GPU-friendly pulsing status halo dot (24x24px RepaintBoundary).
class LivePulseDot extends StatefulWidget {
  final Color color;
  final double size;
  const LivePulseDot({super.key, required this.color, this.size = 8});

  @override
  State<LivePulseDot> createState() => _LivePulseDotState();
}

class _LivePulseDotState extends State<LivePulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.size * 2.1;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size + 4,
        height: widget.size + 4,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: _ctrl,
              builder: (_, _) {
                final t = Curves.easeOut.transform(_ctrl.value);
                final scale = 0.8 + (t * 1.15);
                final alpha = (1.0 - t) * 0.45;
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: box * 0.62,
                    height: box * 0.62,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.color.withValues(alpha: alpha),
                    ),
                  ),
                );
              },
            ),
            Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: widget.color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.45),
                    blurRadius: 4,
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

/// Tactile zero-jank entrance glide using pure GPU Transform (no saveLayer Opacity).
class EmberEntrance extends StatefulWidget {
  final Widget child;
  final int delayMs;
  const EmberEntrance({super.key, required this.child, this.delayMs = 0});

  @override
  State<EmberEntrance> createState() => _EmberEntranceState();
}

class _EmberEntranceState extends State<EmberEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _curve = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    if (widget.delayMs <= 0) {
      _ctrl.forward();
    } else {
      Future.delayed(Duration(milliseconds: widget.delayMs), () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (_, child) {
        final v = _curve.value;
        return Transform.translate(
          offset: Offset(0, (1.0 - v) * 14.0),
          child: Transform.scale(
            scale: 0.975 + (v * 0.025),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Tactile zero-jank press scale micro-interaction (pure GPU Transform).
class SmoothTapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const SmoothTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
  });

  @override
  State<SmoothTapScale> createState() => _SmoothTapScaleState();
}

class _SmoothTapScaleState extends State<SmoothTapScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _down = false);
              widget.onTap?.call();
            },
      onTapCancel: widget.onTap == null ? null : () => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1.0,
        duration: Duration(milliseconds: _down ? 90 : 180),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

class EmberCard extends StatelessWidget {
  final EmberPalette p;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const EmberCard({
    super.key,
    required this.p,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(p.surface, Colors.white, p.isDark ? 0.025 : 0.35) ?? p.surface,
            p.surface,
            Color.lerp(p.surface, p.surface2, p.isDark ? 0.42 : 0.28) ?? p.surface,
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border.withValues(alpha: p.isDark ? 0.92 : 0.72)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.28 : 0.045),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.18 : 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Stack(
          children: [
            // Crisp top inner specular highlight hairline for tactile ceramic depth
            Positioned(
              left: 16,
              right: 16,
              top: 0,
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.0),
                      Colors.white.withValues(alpha: p.isDark ? 0.11 : 0.85),
                      Colors.white.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: Material(
                color: Colors.transparent,
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmberResponsiveFrame extends StatelessWidget {
  final Widget child;
  const EmberResponsiveFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: child,
      ),
    );
  }
}

class EmberHeroButton extends StatelessWidget {
  final EmberPalette p;
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  const EmberHeroButton({
    super.key,
    required this.p,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 48,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    return SmoothTapScale(
      pressedScale: 0.965,
      onTap: disabled ? null : onPressed,
      child: Opacity(
        opacity: disabled ? 0.5 : 1.0,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: p.heroGradient,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.heroBorder),
            boxShadow: [
              BoxShadow(
                color: p.heroMid.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Stack(
              children: [
                Positioned(
                  left: 14,
                  right: 14,
                  top: 0,
                  child: Container(
                    height: 1,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0.0),
                          Colors.white.withValues(alpha: 0.28),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, color: p.heroFg, size: 18),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.heroFg,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String formatDuration(int totalSeconds) {
  if (totalSeconds <= 0) return '0s';
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  if (h > 0) return '${h}h ${m}m ${s}s';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}

String formatClock(int totalSeconds) {
  final safe = totalSeconds < 0 ? 0 : totalSeconds;
  final h = safe ~/ 3600;
  final m = (safe % 3600) ~/ 60;
  final s = safe % 60;
  if (h > 0) {
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
