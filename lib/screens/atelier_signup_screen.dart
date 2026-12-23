import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';

/// Android-only architectural Signup screen inspired by the Atelier Pendant design.
/// Features an interactive hanging pendant lamp with a pull-cord light cone and warm ivory card.
class AtelierSignupScreen extends StatefulWidget {
  final VoidCallback onAccountCreated;

  const AtelierSignupScreen({
    super.key,
    required this.onAccountCreated,
  });

  @override
  State<AtelierSignupScreen> createState() => _AtelierSignupScreenState();
}

class _AtelierSignupScreenState extends State<AtelierSignupScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();

  late final AnimationController _lampCtrl;
  bool _lampOn = true;
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  String _error = '';

  static const Color _bg = Color(0xFF0C0B0A);
  static const Color _cardBg = Color(0xFF151412);
  static const Color _inputBg = Color(0xFF0F0E0C);
  static const Color _border = Color(0xFF2B2722);
  static const Color _ivory = Color(0xFFECE0C8);
  static const Color _ivoryText = Color(0xFFF5EFE6);
  static const Color _muted = Color(0xFF9A9081);
  static const Color _brass = Color(0xFFD7BC8A);
  static const Color _ink = Color(0xFF16130F);

  @override
  void initState() {
    super.initState();
    _lampCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _lampCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _toggleLamp() {
    setState(() => _lampOn = !_lampOn);
    if (_lampOn) {
      _lampCtrl.forward();
    } else {
      _lampCtrl.reverse();
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passwordCtrl.text;
    final confirm = _confirmCtrl.text;

    if (name.isEmpty) {
      setState(() => _error = 'Enter your full name to continue.');
      return;
    }
    if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    if (pass != confirm) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = '';
    });

    try {
      // Stored locally on-device only (zero cloud tracking).
      final encoded = base64Encode(utf8.encode(pass));
      await NativeBridge.updateSettings({
        'account_created': true,
        'account_name': name,
        'account_email': email,
        'account_pass_hash': encoded,
        'user_name': name,
      });
      if (!mounted) return;
      widget.onAccountCreated();
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = 'Could not create account. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    final lampH = (screenH * 0.24).clamp(155.0, 210.0);

    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: [
          // Subtle ambient floor gradient
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.55),
                  radius: 1.05,
                  colors: [
                    const Color(0xFF2B2216).withValues(alpha: _lampOn ? 0.42 : 0.08),
                    _bg,
                  ],
                ),
              ),
            ),
          ),

          // Conical warm light beam shining onto the card
          Positioned(
            top: lampH - 18,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: FadeTransition(
                opacity: CurvedAnimation(parent: _lampCtrl, curve: Curves.easeOutCubic),
                child: SizedBox(
                  height: 300,
                  width: double.infinity,
                  child: CustomPaint(painter: _LightConePainter()),
                ),
              ),
            ),
          ),

          // Scrollable content with lamp at top and centered Create account card
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    children: [
                      // Interactive hanging pendant lamp
                      GestureDetector(
                        onTap: _toggleLamp,
                        behavior: HitTestBehavior.opaque,
                        child: SizedBox(
                          width: 220,
                          height: lampH,
                          child: AnimatedBuilder(
                            animation: _lampCtrl,
                            builder: (_, _) => CustomPaint(
                              painter: _PendantLampPainter(glow: _lampCtrl.value),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      AnimatedOpacity(
                        opacity: _lampOn ? 0.55 : 0.85,
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          _lampOn ? 'Tap lamp to dim' : 'Tap lamp to turn on',
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 11,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Architectural Create Account Card
                      AnimatedOpacity(
                        opacity: _lampOn ? 1.0 : 0.42,
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                          decoration: BoxDecoration(
                            color: _cardBg,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: _lampOn ? const Color(0xFF3E3529) : _border,
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.65),
                                blurRadius: 34,
                                offset: const Offset(0, 18),
                              ),
                              if (_lampOn)
                                BoxShadow(
                                  color: _brass.withValues(alpha: 0.08),
                                  blurRadius: 40,
                                  spreadRadius: -4,
                                  offset: const Offset(0, -6),
                                ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'FOCUSGUARD  ·  ACCOUNT',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 10.5,
                                  letterSpacing: 2.0,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Create account',
                                style: TextStyle(
                                  color: _ivoryText,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Stored privately on your phone. Syncs your greeting.',
                                style: TextStyle(color: _muted, fontSize: 12.5),
                              ),
                              const SizedBox(height: 22),

                              _fieldLabel('FULL NAME'),
                              const SizedBox(height: 7),
                              _AtelierField(
                                controller: _nameCtrl,
                                hint: 'Sarthak Panda',
                                keyboardType: TextInputType.name,
                                textCapitalization: TextCapitalization.words,
                              ),
                              const SizedBox(height: 15),

                              _fieldLabel('EMAIL'),
                              const SizedBox(height: 7),
                              _AtelierField(
                                controller: _emailCtrl,
                                hint: 'name@studio.com',
                                keyboardType: TextInputType.emailAddress,
                              ),
                              const SizedBox(height: 15),

                              _fieldLabel('PASSWORD'),
                              const SizedBox(height: 7),
                              _AtelierField(
                                controller: _passwordCtrl,
                                hint: '••••••••',
                                obscureText: _obscurePass,
                                suffix: IconButton(
                                  icon: Icon(
                                    _obscurePass ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                    color: _muted,
                                    size: 18,
                                  ),
                                  onPressed: () => setState(() => _obscurePass = !_obscurePass),
                                ),
                              ),
                              const SizedBox(height: 15),

                              _fieldLabel('CONFIRM PASSWORD'),
                              const SizedBox(height: 7),
                              _AtelierField(
                                controller: _confirmCtrl,
                                hint: '••••••••',
                                obscureText: _obscureConfirm,
                                suffix: IconButton(
                                  icon: Icon(
                                    _obscureConfirm ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                    color: _muted,
                                    size: 18,
                                  ),
                                  onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                                ),
                              ),

                              if (_error.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                Text(
                                  _error,
                                  style: const TextStyle(color: Color(0xFFE9A36B), fontSize: 12.5, fontWeight: FontWeight.w500),
                                ),
                              ],

                              const SizedBox(height: 22),

                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _ivory,
                                    foregroundColor: _ink,
                                    disabledBackgroundColor: _ivory.withValues(alpha: 0.45),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  onPressed: _submitting ? null : _submit,
                                  child: Text(
                                    _submitting ? 'Creating account...' : 'Create account',
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Center(
                                child: Text(
                                  '100% offline · zero cloud tracking',
                                  style: TextStyle(
                                    color: _muted.withValues(alpha: 0.72),
                                    fontSize: 11.5,
                                    letterSpacing: 0.4,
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
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: _muted,
        fontSize: 10.5,
        letterSpacing: 1.5,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _AtelierField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool obscureText;
  final TextInputType keyboardType;
  final TextCapitalization textCapitalization;
  final Widget? suffix;

  const _AtelierField({
    required this.controller,
    required this.hint,
    this.obscureText = false,
    this.keyboardType = TextInputType.text,
    this.textCapitalization = TextCapitalization.none,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      style: const TextStyle(color: _AtelierSignupScreenState._ivoryText, fontSize: 14.5),
      cursorColor: _AtelierSignupScreenState._brass,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          color: _AtelierSignupScreenState._muted.withValues(alpha: 0.48),
          fontSize: 14,
        ),
        filled: true,
        fillColor: _AtelierSignupScreenState._inputBg,
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _AtelierSignupScreenState._border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _AtelierSignupScreenState._border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _AtelierSignupScreenState._brass, width: 1.2),
        ),
      ),
    );
  }
}

class _PendantLampPainter extends CustomPainter {
  final double glow;
  _PendantLampPainter({required this.glow});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final shadeTopY = size.height - 62;
    final shadeBottomY = size.height - 16;

    // Hanging cord from top edge
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, shadeTopY),
      Paint()
        ..color = const Color(0xFF423B32)
        ..strokeWidth = 2.0,
    );

    // Small brass cap
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, shadeTopY + 2), width: 18, height: 10),
        const Radius.circular(4),
      ),
      Paint()..color = Color.lerp(const Color(0xFF4C4337), const Color(0xFFC5A875), glow)!,
    );

    // Matte dark dome shade
    final domePath = Path()
      ..moveTo(cx - 12, shadeTopY + 4)
      ..quadraticBezierTo(cx - 58, shadeTopY + 12, cx - 64, shadeBottomY)
      ..lineTo(cx + 64, shadeBottomY)
      ..quadraticBezierTo(cx + 58, shadeTopY + 12, cx + 12, shadeTopY + 4)
      ..close();

    canvas.drawPath(
      domePath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF282420),
            const Color(0xFF141210),
          ],
        ).createShader(Rect.fromLTWH(cx - 64, shadeTopY, 128, shadeBottomY - shadeTopY)),
    );

    // Warm brass bottom rim
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, shadeBottomY), width: 128, height: 14),
      Paint()
        ..color = Color.lerp(const Color(0xFF2A251F), const Color(0xFFD6BA85), glow * 0.85)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Inner bulb glow
    if (glow > 0.01) {
      canvas.drawCircle(
        Offset(cx, shadeBottomY + 2),
        14 + (glow * 12),
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFF3D4).withValues(alpha: 0.9 * glow),
              const Color(0xFFD7BC8A).withValues(alpha: 0.25 * glow),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset(cx, shadeBottomY + 2), radius: 26)),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, shadeBottomY + 1), width: 22, height: 9),
        Paint()..color = const Color(0xFFFFF6DE).withValues(alpha: 0.95 * glow),
      );
    }

    // Pull chain dangling slightly to the right
    final chainX = cx + 22;
    canvas.drawLine(
      Offset(chainX, shadeBottomY + 4),
      Offset(chainX, shadeBottomY + 30),
      Paint()
        ..color = const Color(0xFF8F7D63)
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      Offset(chainX, shadeBottomY + 32),
      3.5,
      Paint()..color = const Color(0xFFD7BC8A),
    );
  }

  @override
  bool shouldRepaint(covariant _PendantLampPainter old) => old.glow != glow;
}

class _LightConePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final path = Path()
      ..moveTo(cx - 56, 0)
      ..lineTo(cx + 56, 0)
      ..lineTo(cx + size.width * 0.48, size.height)
      ..lineTo(cx - size.width * 0.48, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFEBC2).withValues(alpha: 0.24),
            const Color(0xFFD7BC8A).withValues(alpha: 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
  }

  @override
  bool shouldRepaint(covariant _LightConePainter old) => false;
}
