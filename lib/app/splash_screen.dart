import 'package:flutter/material.dart';

import '../core/widgets/brand.dart';
import '../styles/app_styles.dart';

/// Branded cold-start screen. Shown for a short, fixed time before the auth
/// gate so the app opens with a calm, recognisable moment instead of a spinner.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 900),
  )..forward();

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  late final Animation<double> _scale = Tween<double>(
    begin: 0.82,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.25),
            radius: 1.1,
            colors: [
              palette.primarySoft,
              palette.bg,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: FadeTransition(
              opacity: _fade,
              child: ScaleTransition(
                scale: _scale,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const DonifyMark(size: 92, showGlow: true),
                    const SizedBox(height: 22),
                    DonifyWordmark(fontSize: 34),
                    const SizedBox(height: 10),
                    Text(
                      'Give with confidence',
                      style: TextStyle(
                        fontSize: 13,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w600,
                        color: palette.textLight,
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
