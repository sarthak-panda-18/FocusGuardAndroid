import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';

class _FlashcardItem {
  final IconData icon;
  final String title;
  final String body;
  const _FlashcardItem(this.icon, this.title, this.body);
}

/// First-install FocusGuard onboarding flashcards with 3D drop-in / fall-out card physics,
/// styled in the Warm Cream & Terracotta palette.
class OnboardingFlashcardsScreen extends StatefulWidget {
  final VoidCallback onFinished;

  const OnboardingFlashcardsScreen({
    super.key,
    required this.onFinished,
  });

  @override
  State<OnboardingFlashcardsScreen> createState() => _OnboardingFlashcardsScreenState();
}

class _OnboardingFlashcardsScreenState extends State<OnboardingFlashcardsScreen>
    with TickerProviderStateMixin {
  static const List<_FlashcardItem> _cards = [
    _FlashcardItem(
      Icons.shield_rounded,
      'Welcome to FocusGuard',
      'Take back your focus. Track your screen time, block distractions, and stay locked in.',
    ),
    _FlashcardItem(
      Icons.pie_chart_rounded,
      'See where time goes',
      'Exact daily screen time for every app, paired with 7-day trends in one calm dashboard.',
    ),
    _FlashcardItem(
      Icons.verified_user_rounded,
      'Block harmful sites & Shorts',
      'Social media, 18+, betting sites, and distracting YouTube Shorts are filtered right on your phone.',
    ),
    _FlashcardItem(
      Icons.schedule_rounded,
      'Set automatic app schedules',
      'Lock distracting apps during college or study hours — even when Focus Mode is off.',
    ),
  ];

  static const Color _bg = Color(0xFFFBF6EF);
  static const Color _cardBg = Color(0xFFFFFFFF);
  static const Color _cardBorder = Color(0xFFEADFD3);
  static const Color _badgeBg = Color(0xFFF5E6DA);
  static const Color _terracotta = Color(0xFFD2693E);
  static const Color _dotIdle = Color(0xFFE8D5C6);
  static const Color _espresso = Color(0xFF3A2B22);
  static const Color _muted = Color(0xFF9A8576);

  int _index = 0;
  int? _exitingIndex;
  bool _busy = false;

  late final AnimationController _inCtrl;
  late final AnimationController _outCtrl;

  @override
  void initState() {
    super.initState();
    _inCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _outCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) _inCtrl.forward(from: 0.0);
    });
  }

  @override
  void dispose() {
    _inCtrl.dispose();
    _outCtrl.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await NativeBridge.updateSettings({'onboarding_done': true});
    if (mounted) widget.onFinished();
  }

  Future<void> _onNext() async {
    if (_busy) return;
    if (_index >= _cards.length - 1) {
      await _finish();
      return;
    }

    setState(() {
      _busy = true;
      _exitingIndex = _index;
      _index = _index + 1;
    });

    _outCtrl.forward(from: 0.0);
    Future.delayed(const Duration(milliseconds: 220), () {
      if (mounted) _inCtrl.forward(from: 0.0);
    });

    await Future.delayed(const Duration(milliseconds: 1120));
    if (!mounted) return;
    setState(() {
      _exitingIndex = null;
      _busy = false;
    });
  }

  Widget _buildAnimatedDropIn(_FlashcardItem item) {
    return AnimatedBuilder(
      animation: _inCtrl,
      builder: (_, child) {
        final t = _inCtrl.value;
        // Keyframes matching the HTML dropIn curve:
        // 0.00 -> y=-420, rotX=35deg, rotZ=-8deg, opacity=0
        // 0.65 -> y=+14,  rotX=-6deg, rotZ=1.5deg, opacity=1
        // 0.82 -> y=-6,   rotX=2deg,  rotZ=-0.5deg, opacity=1
        // 1.00 -> y=0,    rotX=0,     rotZ=0, opacity=1
        double lerpRange(double a, double b, double u) => a + (b - a) * u;
        double y, rxDeg, rzDeg, op;
        if (t < 0.65) {
          final u = Curves.easeOut.transform(t / 0.65);
          y = lerpRange(-420, 14, u);
          rxDeg = lerpRange(35, -6, u);
          rzDeg = lerpRange(-8, 1.5, u);
          op = u.clamp(0.0, 1.0);
        } else if (t < 0.82) {
          final u = Curves.easeInOut.transform((t - 0.65) / 0.17);
          y = lerpRange(14, -6, u);
          rxDeg = lerpRange(-6, 2, u);
          rzDeg = lerpRange(1.5, -0.5, u);
          op = 1.0;
        } else {
          final u = Curves.easeOut.transform((t - 0.82) / 0.18);
          y = lerpRange(-6, 0, u);
          rxDeg = lerpRange(2, 0, u);
          rzDeg = lerpRange(-0.5, 0, u);
          op = 1.0;
        }

        final mat = Matrix4.identity()
          ..setEntry(3, 2, 0.0011)
          ..translateByDouble(0.0, y, 0.0, 1.0)
          ..rotateX(rxDeg * math.pi / 180.0)
          ..rotateZ(rzDeg * math.pi / 180.0);

        return Opacity(
          opacity: op,
          child: Transform(
            transform: mat,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
      },
      child: _FlashcardView(item: item),
    );
  }

  Widget _buildAnimatedFallOut(_FlashcardItem item) {
    return AnimatedBuilder(
      animation: _outCtrl,
      builder: (_, child) {
        final u = const Cubic(0.6, 0.0, 0.9, 0.5).transform(_outCtrl.value);
        final y = 520.0 * u;
        final rxDeg = -30.0 * u;
        final rzDeg = 7.0 * u;
        final op = (1.0 - 0.7 * u).clamp(0.0, 1.0);

        final mat = Matrix4.identity()
          ..setEntry(3, 2, 0.0011)
          ..translateByDouble(0.0, y, 0.0, 1.0)
          ..rotateX(rxDeg * math.pi / 180.0)
          ..rotateZ(rzDeg * math.pi / 180.0);

        return Opacity(
          opacity: op,
          child: Transform(
            transform: mat,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
      },
      child: _FlashcardView(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _index == _cards.length - 1;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
          child: Column(
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset('assets/images/app_icon.png', width: 30, height: 30),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'FocusGuard',
                    style: TextStyle(
                      color: _espresso,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _finish,
                    child: const Text(
                      'Skip',
                      style: TextStyle(color: _muted, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: SizedBox(
                        width: double.infinity,
                        height: 360,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_exitingIndex != null)
                              _buildAnimatedFallOut(_cards[_exitingIndex!]),
                            _buildAnimatedDropIn(_cards[_index]),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Expanding dot indicators
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_cards.length, (k) {
                  final active = k == _index;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: active ? _terracotta : _dotIdle,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 22),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _espresso,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    onPressed: _busy ? null : _onNext,
                    child: Text(
                      isLast ? 'Get started' : 'Next',
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FlashcardView extends StatelessWidget {
  final _FlashcardItem item;
  const _FlashcardView({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 290,
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: _OnboardingFlashcardsScreenState._cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _OnboardingFlashcardsScreenState._cardBorder),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3A2B22).withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: _OnboardingFlashcardsScreenState._badgeBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              item.icon,
              color: _OnboardingFlashcardsScreenState._terracotta,
              size: 32,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            item.title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _OnboardingFlashcardsScreenState._espresso,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item.body,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _OnboardingFlashcardsScreenState._muted,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
