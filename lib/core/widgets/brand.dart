import 'package:flutter/material.dart';

import '../../styles/app_styles.dart';

/// The Donify mark: a soft rounded square with the giving-hand glyph.
class DonifyMark extends StatelessWidget {
  const DonifyMark({super.key, this.size = 56, this.showGlow = false});

  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.primary, palette.primaryDark],
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: palette.primary.withValues(alpha: 0.35),
                  blurRadius: size * 0.5,
                  offset: Offset(0, size * 0.12),
                ),
              ]
            : null,
      ),
      child: Icon(
        Icons.volunteer_activism_rounded,
        size: size * 0.52,
        color: palette.isDark ? const Color(0xFF06281A) : Colors.white,
      ),
    );
  }
}

class DonifyWordmark extends StatelessWidget {
  const DonifyWordmark({super.key, this.fontSize = 24});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Text(
      'Donify',
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        color: context.palette.textDark,
      ),
    );
  }
}

/// Mark plus wordmark, used on auth screens and the splash.
class DonifyBrand extends StatelessWidget {
  const DonifyBrand({
    super.key,
    this.markSize = 56,
    this.wordmarkSize = 24,
    this.axis = Axis.horizontal,
    this.gap = 12,
    this.showGlow = false,
  });

  final double markSize;
  final double wordmarkSize;
  final Axis axis;
  final double gap;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      DonifyMark(size: markSize, showGlow: showGlow),
      SizedBox(
        width: axis == Axis.horizontal ? gap : 0,
        height: axis == Axis.horizontal ? 0 : gap,
      ),
      DonifyWordmark(fontSize: wordmarkSize),
    ];
    return axis == Axis.horizontal
        ? Row(mainAxisSize: MainAxisSize.min, children: children)
        : Column(mainAxisSize: MainAxisSize.min, children: children);
  }
}
