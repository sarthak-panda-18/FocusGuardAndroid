import 'dart:async';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';

/// Minimal Android-only FocusGuard preloader featuring a new geometric shield-ring mark
/// and a smooth left-to-right cursive handwriting reveal at a calm, balanced pace.
class EmberPreloaderOverlay extends StatefulWidget {
  final bool playSound;
  final VoidCallback onFinished;

  const EmberPreloaderOverlay({
    super.key,
    required this.playSound,
    required this.onFinished,
  });

  @override
  State<EmberPreloaderOverlay> createState() => _EmberPreloaderOverlayState();
}

class _EmberPreloaderOverlayState extends State<EmberPreloaderOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _logoCtrl;
  late final AnimationController _writeCtrl;
  late final AnimationController _underlineCtrl;
  late final AnimationController _fadeOutCtrl;
  Timer? _autoTimer;
  bool _dismissing = false;

  static const Color _bg = Color(0xFFF3EFE7);
  static const Color _espresso = Color(0xFF2F2620);
  static const Color _terracotta = Color(0xFFC9683A);
  static const Color _muted = Color(0xFF95867A);

  @override
  void initState() {
    super.initState();
    _logoCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
    _writeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2150));
    _underlineCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
    _fadeOutCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      value: 1.0,
    );

    if (widget.playSound) {
      NativeBridge.playPreloaderAudio();
    }

    _logoCtrl.forward();
    Future.delayed(const Duration(milliseconds: 260), () {
      if (mounted) {
        _writeCtrl.forward().whenComplete(() {
          if (mounted) _underlineCtrl.forward();
        });
      }
    });

    _autoTimer = Timer(const Duration(milliseconds: 3450), _dismiss);
  }

  Future<void> _dismiss() async {
    if (_dismissing || !mounted) return;
    _autoTimer?.cancel();
    setState(() => _dismissing = true);
    NativeBridge.stopPreloaderAudio();
    await _fadeOutCtrl.reverse();
    if (mounted) widget.onFinished();
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _logoCtrl.dispose();
    _writeCtrl.dispose();
    _underlineCtrl.dispose();
    _fadeOutCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final writeAnim = CurvedAnimation(parent: _writeCtrl, curve: Curves.easeInOutCubic);
    final logoAnim = CurvedAnimation(parent: _logoCtrl, curve: Curves.easeOutBack);
    final underlineAnim = CurvedAnimation(parent: _underlineCtrl, curve: Curves.easeOutCubic);

    return IgnorePointer(
      ignoring: _dismissing,
      child: FadeTransition(
        opacity: _fadeOutCtrl,
        child: GestureDetector(
          onTap: _dismiss,
          behavior: HitTestBehavior.opaque,
          child: Container(
            color: _bg,
            child: Stack(
              children: [
                // Subtle soft radial linen glow
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.9,
                        colors: [
                          _terracotta.withValues(alpha: 0.08),
                          _bg,
                        ],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // New Android-only minimal geometric FocusGuard emblem
                      ScaleTransition(
                        scale: Tween<double>(begin: 0.72, end: 1.0).animate(logoAnim),
                        child: FadeTransition(
                          opacity: CurvedAnimation(parent: _logoCtrl, curve: Curves.easeOut),
                          child: const SizedBox(
                            width: 78,
                            height: 78,
                            child: CustomPaint(painter: _FocusGuardLogoPainter()),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Cursive handwriting reveal (balanced speed: 2.15s)
                      AnimatedBuilder(
                        animation: writeAnim,
                        builder: (_, child) {
                          final progress = writeAnim.value.clamp(0.0, 1.0);
                          return Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              ClipRect(
                                clipper: _LeftToRightClipper(progress),
                                child: child,
                              ),
                              if (progress > 0.02 && progress < 0.99)
                                Positioned.fill(
                                  child: Align(
                                    alignment: Alignment(-1.0 + 2.0 * progress, 0.12),
                                    child: Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: _terracotta,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: _terracotta.withValues(alpha: 0.45),
                                            blurRadius: 8,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Text(
                            'FocusGuard',
                            style: TextStyle(
                              fontFamily: 'cursive',
                              color: _espresso,
                              fontSize: 52,
                              fontWeight: FontWeight.w600,
                              fontStyle: FontStyle.italic,
                              letterSpacing: 0.4,
                              height: 1.08,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 4),

                      // Smooth calligraphic underline stroke
                      AnimatedBuilder(
                        animation: underlineAnim,
                        builder: (_, _) => CustomPaint(
                          size: const Size(168, 12),
                          painter: _CalligraphyUnderlinePainter(progress: underlineAnim.value),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  right: 22,
                  bottom: 28,
                  child: Text(
                    'Tap to skip',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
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

class _LeftToRightClipper extends CustomClipper<Rect> {
  final double progress;
  _LeftToRightClipper(this.progress);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * progress, size.height);

  @override
  bool shouldReclip(covariant _LeftToRightClipper old) => old.progress != progress;
}

class _FocusGuardLogoPainter extends CustomPainter {
  const _FocusGuardLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Warm terracotta rounded squircle tile
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(22)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFD9794A), Color(0xFFB85428)],
        ).createShader(rect),
    );

    final cx = size.width / 2;
    final cy = size.height / 2;

    // Clean minimal shield outline in warm white
    final shield = Path()
      ..moveTo(cx, cy - 22)
      ..lineTo(cx + 18, cy - 14)
      ..lineTo(cx + 18, cy + 2)
      ..quadraticBezierTo(cx + 18, cy + 16, cx, cy + 24)
      ..quadraticBezierTo(cx - 18, cy + 16, cx - 18, cy + 2)
      ..lineTo(cx - 18, cy - 14)
      ..close();

    canvas.drawPath(
      shield,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.96)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Inner focus dot / core
    canvas.drawCircle(
      Offset(cx, cy + 1),
      5.5,
      Paint()..color = Colors.white,
    );

    // Minimal focus arc around inner core
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy + 1), radius: 11),
      -1.2,
      2.4,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _FocusGuardLogoPainter old) => false;
}

class _CalligraphyUnderlinePainter extends CustomPainter {
  final double progress;
  _CalligraphyUnderlinePainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01) return;
    final path = Path()
      ..moveTo(0, size.height * 0.65)
      ..quadraticBezierTo(size.width * 0.45, size.height * 0.1, size.width, size.height * 0.52);

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final extract = metrics.first.extractPath(0, metrics.first.length * progress);

    canvas.drawPath(
      extract,
      Paint()
        ..color = const Color(0xFFC9683A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CalligraphyUnderlinePainter old) => old.progress != progress;
}
