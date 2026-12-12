import 'dart:math' as math;

import 'package:flutter/material.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final AnimationController _glowController;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _fade = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );
    _fadeController.forward();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _glowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF10091B), Color(0xFF08060E), Color(0xFF110A1B)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _glowController,
            builder:
                (context, _) => CustomPaint(
                  painter: _CornerGlowPainter(_glowController.value),
                ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final logoSize = math.min(
                  290.0,
                  math.min(
                    constraints.maxWidth * 0.72,
                    constraints.maxHeight * 0.36,
                  ),
                );
                return Column(
                  children: [
                    const Spacer(flex: 3),
                    FadeTransition(
                      opacity: _fade,
                      child: AnimatedBuilder(
                        animation: _glowController,
                        builder:
                            (context, child) => Container(
                              width: logoSize,
                              height: logoSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(34),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF8B35F2).withValues(
                                      alpha: 0.2 + _glowController.value * 0.09,
                                    ),
                                    blurRadius: 36 + _glowController.value * 12,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: child,
                            ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(34),
                          child: Image.asset(
                            'assets/images/gamehub_icon.png',
                            key: const ValueKey('gamehub-logo'),
                            width: logoSize,
                            height: logoSize,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            semanticLabel: 'GameHub by Komic logo',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 17),
                    FadeTransition(
                      opacity: _fade,
                      child: const Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 39,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.2,
                            height: 1.1,
                          ),
                          children: [
                            TextSpan(
                              text: 'Game',
                              style: TextStyle(color: Color(0xFFF8F5FC)),
                            ),
                            TextSpan(
                              text: 'Hub',
                              style: TextStyle(color: Color(0xFFFFC83D)),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 5),
                    FadeTransition(
                      opacity: _fade,
                      child: const Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 17,
                            fontStyle: FontStyle.italic,
                            letterSpacing: 0.5,
                          ),
                          children: [
                            TextSpan(
                              text: 'by ',
                              style: TextStyle(color: Color(0xFFD8CFE4)),
                            ),
                            TextSpan(
                              text: 'Komic',
                              style: TextStyle(
                                color: Color(0xFFFFC83D),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 21),
                    FadeTransition(
                      opacity: _fade,
                      child: const Text(
                        'PLAY  •  CONNECT  •  COMPETE',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFFD8C7F2),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    const Spacer(flex: 4),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 26),
                      child: _SplashLoadingIndicator(),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _SplashLoadingIndicator extends StatelessWidget {
  const _SplashLoadingIndicator();

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Color(0xFFB36AFF),
          backgroundColor: Color(0x332D2042),
        ),
      ),
      SizedBox(width: 11),
      Text(
        'GETTING THINGS READY',
        style: TextStyle(
          color: Color(0xFFAA9BBF),
          fontSize: 9,
          letterSpacing: 1.7,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );
}

class _CornerGlowPainter extends CustomPainter {
  const _CornerGlowPainter(this.glow);

  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    const violet = Color(0xFF8B35F2);
    final topLeft =
        Path()
          ..moveTo(0, 0)
          ..lineTo(size.width * 0.42, 0)
          ..cubicTo(
            size.width * 0.28,
            size.height * 0.1,
            size.width * 0.17,
            size.height * 0.18,
            0,
            size.height * 0.24,
          )
          ..close();
    final bottomRight =
        Path()
          ..moveTo(size.width, size.height * 0.72)
          ..cubicTo(
            size.width * 0.83,
            size.height * 0.82,
            size.width * 0.82,
            size.height * 0.94,
            size.width * 0.65,
            size.height,
          )
          ..lineTo(size.width, size.height)
          ..close();

    final cornerPaint =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              violet.withValues(alpha: 0.32 + glow * 0.08),
              violet.withValues(alpha: 0.09),
              violet.withValues(alpha: 0),
            ],
            stops: const [0, 0.58, 1],
          ).createShader(Offset.zero & size);
    canvas.drawPath(topLeft, cornerPaint);
    canvas.drawPath(bottomRight, cornerPaint);

    final topAccent =
        Path()
          ..moveTo(0, size.height * 0.24)
          ..cubicTo(
            size.width * 0.18,
            size.height * 0.18,
            size.width * 0.24,
            size.height * 0.06,
            size.width * 0.42,
            0,
          );
    final bottomAccent =
        Path()
          ..moveTo(size.width, size.height * 0.76)
          ..cubicTo(
            size.width * 0.84,
            size.height * 0.85,
            size.width * 0.81,
            size.height * 0.95,
            size.width * 0.65,
            size.height,
          );
    final accentPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..color = const Color(
            0xFFFFC83D,
          ).withValues(alpha: 0.35 + glow * 0.2);
    canvas
      ..drawPath(topAccent, accentPaint)
      ..drawPath(bottomAccent, accentPaint);
  }

  @override
  bool shouldRepaint(covariant _CornerGlowPainter oldDelegate) =>
      oldDelegate.glow != glow;
}
