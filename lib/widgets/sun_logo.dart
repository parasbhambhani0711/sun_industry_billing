import 'package:flutter/material.dart';

import '../core/app_theme.dart';

/// Displays `assets/logo.png` cleanly in both Light Mode and Dark Mode.
/// Keeps the charcoal "INDUSTRIES" text sharp on dark surfaces via a white plate.
class SunLogo extends StatelessWidget {
  final double height;
  final double padding;
  final double borderRadius;
  final bool elevated;

  const SunLogo({
    super.key,
    required this.height,
    this.padding = 10,
    this.borderRadius = 16,
    this.elevated = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isDark
              ? AppColors.emberOrange.withValues(alpha: 0.35)
              : AppColors.lightBorder,
          width: 1,
        ),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: AppColors.vermilion.withValues(
                    alpha: isDark ? 0.28 : 0.14,
                  ),
                  blurRadius: 32,
                  spreadRadius: 2,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: AppColors.solarOrange.withValues(
                    alpha: isDark ? 0.16 : 0.08,
                  ),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Image.asset(
        'assets/logo.png',
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}
