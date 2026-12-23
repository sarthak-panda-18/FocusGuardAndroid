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
    canvas.drawRect(rect, Paint()..color = bg);

    // Subtle soft paper/linen top-right warm glow
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.9, -0.88),
          radius: 1.0,
          colors: [
            accent.withValues(alpha: isDark ? 0.11 : 0.055),
            bg.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // Soft bottom-left balancing wash
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.85, 0.9),
          radius: 0.95,
          colors: [
            (isDark ? const Color(0xFF4A372B) : const Color(0xFFE7DACB))
                .withValues(alpha: isDark ? 0.14 : 0.35),
            bg.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientWashPainter old) =>
      old.isDark != isDark || old.bg != bg || old.accent != accent;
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
            p.surface,
            Color.lerp(p.surface, p.surface2, p.isDark ? 0.35 : 0.22) ?? p.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border.withValues(alpha: p.isDark ? 0.9 : 0.65)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.22 : 0.032),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: padding,
      child: Material(
        color: Colors.transparent,
        child: child,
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
    return Opacity(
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
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Center(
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
