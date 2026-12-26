import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class _Snowflake {
  double x;
  double y;
  double size;
  double speedY;
  double swayAmp;
  double swayFreq;
  double phase;
  double baseOpacity;
  bool alt;

  _Snowflake({
    required this.x,
    required this.y,
    required this.size,
    required this.speedY,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.baseOpacity,
    required this.alt,
  });
}

/// Zero-rebuild GPU-friendly falling Christmas snow overlay.
/// Uses a repaint ValueNotifier directly on CustomPainter so it never calls setState() per frame.
class SnowOverlay extends StatefulWidget {
  final bool enabled;
  final bool isDark;

  const SnowOverlay({
    super.key,
    required this.enabled,
    required this.isDark,
  });

  @override
  State<SnowOverlay> createState() => _SnowOverlayState();
}

class _SnowOverlayState extends State<SnowOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const int _count = 42;
  final math.Random _rng = math.Random();
  final List<_Snowflake> _flakes = [];
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;
  double _elapsedSec = 0;
  bool _appActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initFlakes();
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  void _initFlakes() {
    _flakes.clear();
    for (int i = 0; i < _count; i++) {
      _flakes.add(_Snowflake(
        x: _rng.nextDouble(),
        y: _rng.nextDouble(),
        size: 1.5 + _rng.nextDouble() * 2.0,
        speedY: 0.022 + _rng.nextDouble() * 0.048,
        swayAmp: 0.008 + _rng.nextDouble() * 0.016,
        swayFreq: 0.45 + _rng.nextDouble() * 0.9,
        phase: _rng.nextDouble() * math.pi * 2,
        baseOpacity: 0.25 + _rng.nextDouble() * 0.50,
        alt: i % 3 == 0,
      ));
    }
  }

  void _syncTicker() {
    final shouldRun = widget.enabled && _appActive;
    final ticker = _ticker;
    if (ticker == null) return;
    if (shouldRun && !ticker.isActive) {
      _lastElapsed = Duration.zero;
      ticker.start();
    } else if (!shouldRun && ticker.isActive) {
      ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (_lastElapsed == Duration.zero)
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastElapsed = elapsed;
    _elapsedSec += dt;

    for (final f in _flakes) {
      f.y += f.speedY * dt;
      f.x += math.sin(_elapsedSec * f.swayFreq + f.phase) * f.swayAmp * dt;
      if (f.y > 1.03) {
        f.y = -0.02 - _rng.nextDouble() * 0.06;
        f.x = _rng.nextDouble();
      } else if (f.x < -0.02) {
        f.x = 1.02;
      } else if (f.x > 1.02) {
        f.x = -0.02;
      }
    }
    _frame.value = _frame.value + 1;
  }

  @override
  void didUpdateWidget(covariant SnowOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _syncTicker();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SnowPainter(flakes: _flakes, isDark: widget.isDark, repaint: _frame),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _SnowPainter extends CustomPainter {
  final List<_Snowflake> flakes;
  final bool isDark;

  _SnowPainter({
    required this.flakes,
    required this.isDark,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    for (final f in flakes) {
      final center = Offset(f.x * size.width, f.y * size.height);
      if (isDark) {
        final c = f.alt ? const Color(0xFFE0E8F5) : Colors.white;
        fillPaint.color = c.withValues(alpha: f.baseOpacity);
        canvas.drawCircle(center, f.size, fillPaint);
      } else {
        final r = f.size + 0.5;
        final op = (f.baseOpacity + 0.25).clamp(0.0, 0.88);
        fillPaint.color = (f.alt ? const Color(0xFF82A6D0) : const Color(0xFFF8FBFF))
            .withValues(alpha: op);
        strokePaint.color = const Color(0xFF4E74A2).withValues(alpha: op * 0.78);
        canvas.drawCircle(center, r, fillPaint);
        canvas.drawCircle(center, r, strokePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.flakes != flakes;
}
