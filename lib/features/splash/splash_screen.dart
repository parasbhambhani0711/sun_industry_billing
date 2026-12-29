import 'dart:math' as math;

import 'package:flutter/material.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onComplete;
  final bool isReady;
  final String logoAssetPath;
  final String primaryWord;
  final String secondaryWord;
  final String? tagline;
  final String? statusText;

  const SplashScreen({
    super.key,
    required this.onComplete,
    this.isReady = true,
    this.logoAssetPath = 'assets/sun_only.png',
    this.primaryWord = 'SUN',
    this.secondaryWord = 'INDUSTRIES',
    this.tagline = 'Billing & Ledger Suite',
    this.statusText,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const double _designWidth = 580.0;
  static const double _designHeight = 438.0;

  static const double _sunWidth = 540.0;
  static const double _sunHeight = 334.0;
  static const double _sunDiskCenterY = 166.0;
  // Increase if text sits too close to the sun; decrease if a gap remains
  static const double _textTop = 250.0;
  static const double _swooshTop = 337.0;
  static const double _taglineTop = 392.0;

  late final AnimationController _introCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4000),
  );
  // Slow continuous GPU-only rotation on cached rays texture (0 repaints/frame)
  late final AnimationController _raySpinCtrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 26),
  )..repeat();
  late final AnimationController _exitCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  final List<CurvedAnimation> _curves = [];

  late final Animation<double> _exitOpacity;
  late final Animation<double> _lightOpacity;
  late final Animation<double> _lightScale;
  late final Animation<double> _sunOpacity;
  late final Animation<double> _sunScale;
  late final Animation<Offset> _sunSlide;
  late final Animation<double> _swooshReveal;
  late final Animation<double> _taglineOpacity;
  late final Animation<Offset> _taglineSlide;

  late final List<Animation<double>> _primaryOpacities;
  late final List<Animation<Offset>> _primarySlides;
  late final List<Animation<double>> _secondaryOpacities;
  late final List<Animation<Offset>> _secondarySlides;

  bool _introDone = false;
  bool _exiting = false;

  CurvedAnimation _makeCurve(
    AnimationController parent,
    double start,
    double end, [
    Curve curve = Curves.easeOutCubic,
  ]) {
    final s = start.clamp(0.0, 0.99);
    final e = end.clamp(s + 0.01, 1.0);
    final anim = CurvedAnimation(
      parent: parent,
      curve: Interval(s, e, curve: curve),
    );
    _curves.add(anim);
    return anim;
  }

  static Color _sampleSunColor(double t) {
    final c = t.clamp(0.0, 1.0);
    if (c < 0.5) {
      return Color.lerp(
        const Color(0xFFFF3400),
        const Color(0xFFFF7A00),
        c * 2.0,
      )!;
    }
    return Color.lerp(
      const Color(0xFFFF7A00),
      const Color(0xFFFFD400),
      (c - 0.5) * 2.0,
    )!;
  }

  static List<Color> _sunLetterColors(int index, int total) {
    if (total <= 1) {
      return const [Color(0xFFFF3400), Color(0xFFFF7A00), Color(0xFFFFD400)];
    }
    final startT = (index / total) * 0.78;
    final endT = ((index + 1) / total) * 0.78 + 0.22;
    final midT = (startT + endT) / 2;
    return [
      _sampleSunColor(startT),
      _sampleSunColor(midT),
      _sampleSunColor(endT),
    ];
  }

  @override
  void initState() {
    super.initState();

    final exitCurve = CurvedAnimation(
      parent: _exitCtrl,
      curve: Curves.easeInCubic,
    );
    _curves.add(exitCurve);
    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(exitCurve);

    final lightCurve = _makeCurve(_introCtrl, 0.0, 0.34, Curves.easeOut);
    _lightOpacity = lightCurve;
    _lightScale = Tween<double>(begin: 0.86, end: 1.0).animate(lightCurve);

    final sunCurve = _makeCurve(_introCtrl, 0.0, 0.30);
    _sunOpacity = sunCurve;
    _sunScale = Tween<double>(begin: 0.86, end: 1.0).animate(sunCurve);
    _sunSlide = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(sunCurve);

    final pCount = widget.primaryWord.length;
    final pStep = pCount > 1 ? math.min(0.068, 0.24 / (pCount - 1)) : 0.0;
    _primaryOpacities = [];
    _primarySlides = [];
    for (int i = 0; i < pCount; i++) {
      final start = 0.20 + (i * pStep);
      final c = _makeCurve(_introCtrl, start, start + 0.11);
      _primaryOpacities.add(c);
      _primarySlides.add(
        Tween<Offset>(
          begin: const Offset(0, 0.14),
          end: Offset.zero,
        ).animate(c),
      );
    }

    final sCount = widget.secondaryWord.length;
    final sStep = sCount > 1 ? math.min(0.026, 0.24 / (sCount - 1)) : 0.0;
    _secondaryOpacities = [];
    _secondarySlides = [];
    for (int i = 0; i < sCount; i++) {
      final start = 0.38 + (i * sStep);
      final c = _makeCurve(_introCtrl, start, start + 0.10);
      _secondaryOpacities.add(c);
      _secondarySlides.add(
        Tween<Offset>(
          begin: const Offset(0, 0.16),
          end: Offset.zero,
        ).animate(c),
      );
    }

    _swooshReveal = _makeCurve(_introCtrl, 0.56, 0.78);

    final taglineCurve = _makeCurve(_introCtrl, 0.68, 0.86, Curves.easeOut);
    _taglineOpacity = taglineCurve;
    _taglineSlide = Tween<Offset>(
      begin: const Offset(0, 0.28),
      end: Offset.zero,
    ).animate(taglineCurve);

    _introCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _introDone = true;
        if (widget.isReady) {
          _startExit();
        }
      }
    });
    _introCtrl.forward();
  }

  @override
  void didUpdateWidget(covariant SplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isReady && !oldWidget.isReady && _introDone) {
      _startExit();
    }
  }

  void _startExit() {
    if (_exiting || !mounted) return;
    _exiting = true;
    _exitCtrl.forward().whenComplete(() {
      if (mounted) widget.onComplete();
    });
  }

  @override
  void dispose() {
    for (final c in _curves) {
      c.dispose();
    }
    _introCtrl.dispose();
    _raySpinCtrl.dispose();
    _exitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121316) : const Color(0xFFFFFDF9);
    final industriesColor = isDark
        ? const Color(0xFFF2F3F5)
        : const Color(0xFF1E1F22);
    final mutedColor = isDark
        ? const Color(0xFFAEB4C0)
        : const Color(0xFF5A5F69);

    final primaryChars = widget.primaryWord.split('');
    final secondaryChars = widget.secondaryWord.split('');
    final subtitleText = widget.statusText ?? widget.tagline;

    const sunStyle = TextStyle(
      fontSize: 82,
      fontWeight: FontWeight.w900,
      height: 1.0,
      letterSpacing: 0,
      color: Colors.white,
    );

    final industriesStyle = TextStyle(
      fontSize: 51,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: 0.4,
      color: industriesColor,
    );

    return Scaffold(
      backgroundColor: bg,
      body: FadeTransition(
        opacity: _exitOpacity,
        child: LayoutBuilder(
          builder: (_, constraints) {
            final maxW = math.max(240.0, constraints.maxWidth - 48);
            final maxH = math.max(240.0, constraints.maxHeight - 48);
            final scale = math
                .min(1.25, math.min(maxW / _designWidth, maxH / _designHeight))
                .clamp(0.48, 1.25);

            final scaledW = _designWidth * scale;
            final scaledH = _designHeight * scale;
            final diskCenterX = constraints.maxWidth / 2;
            final diskCenterY =
                constraints.maxHeight / 2 +
                (_sunDiskCenterY - (_designHeight / 2)) * scale;

            final raySize =
                (math.max(constraints.maxWidth, constraints.maxHeight) * 0.88)
                    .clamp(680.0, 1280.0);
            final coreSize = (460.0 * scale).clamp(280.0, 620.0);

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Cached rotating SweepGradient sun rays (zero blur)
                Positioned(
                  left: diskCenterX - raySize / 2,
                  top: diskCenterY - raySize / 2,
                  width: raySize,
                  height: raySize,
                  child: IgnorePointer(
                    child: FadeTransition(
                      opacity: _lightOpacity,
                      child: ScaleTransition(
                        scale: _lightScale,
                        child: RotationTransition(
                          turns: _raySpinCtrl,
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _SunRaysPainter(isDark: isDark),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 2. Stationary radial feather mask melting rays cleanly into bg
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _RaysFadeMaskPainter(
                          bg: bg,
                          center: Offset(diskCenterX, diskCenterY),
                          radius: raySize / 2,
                        ),
                      ),
                    ),
                  ),
                ),

                // 3. Cached golden solar core behind the spiral disk
                Positioned(
                  left: diskCenterX - coreSize / 2,
                  top: diskCenterY - coreSize / 2,
                  width: coreSize,
                  height: coreSize,
                  child: IgnorePointer(
                    child: FadeTransition(
                      opacity: _lightOpacity,
                      child: ScaleTransition(
                        scale: _lightScale,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _SolarCorePainter(isDark: isDark),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 4. Dominant centered logo lockup
                Center(
                  child: SizedBox(
                    width: scaledW,
                    height: scaledH,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: _designWidth,
                        height: _designHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Sun emblem
                            Positioned(
                              top: 0,
                              left: (_designWidth - _sunWidth) / 2,
                              width: _sunWidth,
                              height: _sunHeight,
                              child: FadeTransition(
                                opacity: _sunOpacity,
                                child: SlideTransition(
                                  position: _sunSlide,
                                  child: ScaleTransition(
                                    scale: _sunScale,
                                    child: RepaintBoundary(
                                      child: Image.asset(
                                        widget.logoAssetPath,
                                        width: _sunWidth,
                                        height: _sunHeight,
                                        cacheWidth: 1080,
                                        fit: BoxFit.contain,
                                        alignment: Alignment.bottomCenter,
                                        filterQuality: FilterQuality.medium,
                                        errorBuilder: (_, _, _) => const Icon(
                                          Icons.wb_sunny_rounded,
                                          size: 120,
                                          color: Color(0xFFFF6D00),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Letter-by-letter "SUN INDUSTRIES" (each letter cached once)
                            Positioned(
                              top: _textTop,
                              left: 10,
                              right: 10,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: List.generate(
                                        primaryChars.length,
                                        (i) {
                                          final rightGap =
                                              i == primaryChars.length - 1
                                              ? 0.0
                                              : 2.0;
                                          return FadeTransition(
                                            opacity: _primaryOpacities[i],
                                            child: SlideTransition(
                                              position: _primarySlides[i],
                                              child: RepaintBoundary(
                                                child: ShaderMask(
                                                  blendMode: BlendMode.srcIn,
                                                  shaderCallback: (bounds) =>
                                                      LinearGradient(
                                                        begin: Alignment
                                                            .bottomLeft,
                                                        end: Alignment.topRight,
                                                        colors:
                                                            _sunLetterColors(
                                                              i,
                                                              primaryChars
                                                                  .length,
                                                            ),
                                                        stops: const [
                                                          0.0,
                                                          0.5,
                                                          1.0,
                                                        ],
                                                      ).createShader(bounds),
                                                  child: Padding(
                                                    padding: EdgeInsets.only(
                                                      top: 14,
                                                      bottom: 14,
                                                      right: rightGap,
                                                    ),
                                                    child: Text(
                                                      primaryChars[i],
                                                      style: sunStyle,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 22),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: List.generate(
                                        secondaryChars.length,
                                        (i) {
                                          final rightGap =
                                              i == secondaryChars.length - 1
                                              ? 0.0
                                              : 1.4;
                                          return FadeTransition(
                                            opacity: _secondaryOpacities[i],
                                            child: SlideTransition(
                                              position: _secondarySlides[i],
                                              child: Padding(
                                                padding: EdgeInsets.only(
                                                  top: 14,
                                                  bottom: 14,
                                                  right: rightGap,
                                                ),
                                                child: Text(
                                                  secondaryChars[i],
                                                  style: industriesStyle,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Cached swoosh revealed left-to-right via ClipRect only
                            Positioned(
                              top: _swooshTop,
                              left: (_designWidth - 546) / 2,
                              width: 546,
                              height: 34,
                              child: AnimatedBuilder(
                                animation: _swooshReveal,
                                child: const RepaintBoundary(
                                  child: CustomPaint(
                                    size: Size(546, 34),
                                    painter: _SunSwooshPainter(),
                                  ),
                                ),
                                builder: (_, child) => Align(
                                  alignment: Alignment.centerLeft,
                                  child: ClipRect(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      widthFactor: _swooshReveal.value.clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      child: child,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Subtitle fade-in below logo lockup
                            if (subtitleText != null)
                              Positioned(
                                top: _taglineTop,
                                left: 0,
                                right: 0,
                                child: FadeTransition(
                                  opacity: _taglineOpacity,
                                  child: SlideTransition(
                                    position: _taglineSlide,
                                    child: Text(
                                      subtitleText,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 2.4,
                                        color: mutedColor,
                                      ),
                                    ),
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
            );
          },
        ),
      ),
    );
  }
}

class _SunRaysPainter extends CustomPainter {
  final bool isDark;

  const _SunRaysPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    const rayCount = 12;
    final colors = <Color>[];
    final stops = <double>[];
    final strongAlpha = isDark ? 0.24 : 0.26;
    final softAlpha = isDark ? 0.13 : 0.15;

    for (int i = 0; i < rayCount; i++) {
      final peak = i.isEven ? strongAlpha : softAlpha;
      colors.addAll([
        Colors.transparent,
        const Color(0xFFFFB300).withValues(alpha: peak),
      ]);
      stops.addAll([i / rayCount, (i + 0.5) / rayCount]);
    }
    colors.add(Colors.transparent);
    stops.add(1.0);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = SweepGradient(
          colors: colors,
          stops: stops,
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _SunRaysPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

class _RaysFadeMaskPainter extends CustomPainter {
  final Color bg;
  final Offset center;
  final double radius;

  const _RaysFadeMaskPainter({
    required this.bg,
    required this.center,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [bg.withValues(alpha: 0.0), bg.withValues(alpha: 0.30), bg],
          stops: const [0.0, 0.52, 0.96],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _RaysFadeMaskPainter oldDelegate) =>
      oldDelegate.bg != bg ||
      oldDelegate.center != center ||
      oldDelegate.radius != radius;
}

class _SolarCorePainter extends CustomPainter {
  final bool isDark;

  const _SolarCorePainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            (isDark ? const Color(0xFFFFD54F) : const Color(0xFFFFF3A1))
                .withValues(alpha: isDark ? 0.34 : 0.62),
            const Color(0xFFFFA726).withValues(alpha: isDark ? 0.16 : 0.24),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(covariant _SolarCorePainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

class _SunSwooshPainter extends CustomPainter {
  const _SunSwooshPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final path = Path()
      ..moveTo(0, h * 0.94)
      ..cubicTo(w * 0.24, h * 0.12, w * 0.62, h * 0.02, w, h * 0.66)
      ..cubicTo(w * 0.62, h * 0.24, w * 0.24, h * 0.68, 0, h * 0.94)
      ..close();

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFFFF3A00),
          Color(0xFFFF7A00),
          Color(0xFFFFC400),
          Color(0xFFFFDE00),
        ],
        stops: [0.0, 0.36, 0.72, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SunSwooshPainter oldDelegate) => false;
}
