import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
import '../../models/company.dart';
import '../../widgets/sun_logo.dart';
import '../company/company_picker_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _ambientController;
  late final AnimationController _shimmerController;

  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;
  late final Animation<double> _lineExpand;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;

  Timer? _minDurationTimer;
  bool _minAnimDone = false;
  bool _dataReady = false;
  bool _navigated = false;
  String? _error;

  List<Company> _companies = const [];
  Map<String, List<FinancialYear>> _fysByCompany = const {};

  @override
  void initState() {
    super.initState();

    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    );
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    )..repeat();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    )..repeat();

    _logoScale = Tween<double>(begin: 0.78, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.05, 0.55, curve: Curves.easeOutBack),
      ),
    );
    _logoFade = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.05, 0.42, curve: Curves.easeOut),
    );
    _lineExpand = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.42, 0.75, curve: Curves.easeOutCubic),
    );
    _textFade = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.48, 0.85, curve: Curves.easeOut),
    );
    _textSlide = Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _introController,
            curve: const Interval(0.48, 0.85, curve: Curves.easeOutCubic),
          ),
        );

    _introController.forward();
    _minDurationTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      _minAnimDone = true;
      _tryProceed();
    });

    _preloadFromSupabase();
  }

  Future<void> _preloadFromSupabase() async {
    setState(() {
      _error = null;
      _dataReady = false;
    });

    try {
      final client = Supabase.instance.client;
      final results = await Future.wait([
        client.from('companies').select().order('code'),
        client
            .from('financial_years')
            .select()
            .order('start_date', ascending: false),
      ]);

      final companies = (results[0] as List)
          .map((e) => Company.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      final fysMap = <String, List<FinancialYear>>{};
      for (final row in (results[1] as List)) {
        final fy = FinancialYear.fromJson(
          Map<String, dynamic>.from(row as Map),
        );
        fysMap.putIfAbsent(fy.companyId, () => []).add(fy);
      }

      if (!mounted) return;
      setState(() {
        _companies = companies;
        _fysByCompany = fysMap;
        _dataReady = true;
      });
      _tryProceed();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  void _tryProceed() {
    if (_navigated || !_minAnimDone || !_dataReady || !mounted) return;
    _navigated = true;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 480),
        pageBuilder: (_, _, _) => CompanyPickerScreen(
          initialCompanies: _companies,
          initialFysByCompany: _fysByCompany,
        ),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _minDurationTimer?.cancel();
    _introController.dispose();
    _ambientController.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final isCompact = size.width < 600;
    final logoHeight = isCompact ? 96.0 : 126.0;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.1),
            radius: 1.15,
            colors: isDark
                ? const [Color(0xFF2B1410), Color(0xFF171211), AppColors.darkBg]
                : const [
                    Color(0xFFFFFFFF),
                    Color(0xFFFFF3ED),
                    Color(0xFFFBE6DC),
                  ],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Rotating crimson-orange sunburst & pulse rings
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    _ambientController,
                    _shimmerController,
                    _introController,
                  ]),
                  builder: (_, _) => CustomPaint(
                    painter: _SunburstPainter(
                      rotation: _ambientController.value * 2 * math.pi,
                      pulse: _shimmerController.value,
                      reveal: _logoFade.value,
                      isDark: isDark,
                    ),
                  ),
                ),
              ),
            ),
            // Foreground emblem & progress block
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FadeTransition(
                          opacity: _logoFade,
                          child: ScaleTransition(
                            scale: _logoScale,
                            child: SunLogo(
                              height: logoHeight,
                              padding: isCompact ? 14 : 20,
                              borderRadius: 24,
                              elevated: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),
                        // Expanding gradient accent underline
                        AnimatedBuilder(
                          animation: _lineExpand,
                          builder: (_, _) => FractionallySizedBox(
                            widthFactor: 0.48 * _lineExpand.value,
                            child: Container(
                              height: 3.5,
                              decoration: BoxDecoration(
                                gradient: AppColors.brandGradient,
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        FadeTransition(
                          opacity: _textFade,
                          child: SlideTransition(
                            position: _textSlide,
                            child: Column(
                              children: [
                                Text(
                                  'BILLING & LEDGER SUITE',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: isCompact ? 12 : 13,
                                    letterSpacing: 3.2,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? AppColors.emberOrange
                                        : AppColors.crimson,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Electrical Goods Wholesale · Gujarat & Mumbai',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? AppColors.mutedDark
                                        : AppColors.mutedLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 38),
                        if (_error == null) ...[
                          _ShimmerProgressBar(
                            controller: _shimmerController,
                            isDark: isDark,
                          ),
                          const SizedBox(height: 12),
                          FadeTransition(
                            opacity: _textFade,
                            child: Text(
                              _dataReady
                                  ? 'Opening workspace...'
                                  : 'Connecting to cloud database...',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? AppColors.mutedDark
                                    : AppColors.mutedLight,
                              ),
                            ),
                          ),
                        ] else
                          _ErrorRetryCard(
                            message: _error!,
                            onRetry: _preloadFromSupabase,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShimmerProgressBar extends StatelessWidget {
  final AnimationController controller;
  final bool isDark;

  const _ShimmerProgressBar({required this.controller, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        width: 220,
        height: 5,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: isDark ? AppColors.darkBorder : const Color(0xFFEEDAD2),
            ),
            AnimatedBuilder(
              animation: controller,
              builder: (_, _) {
                final x = -1.0 + (controller.value * 2.2);
                return FractionallySizedBox(
                  alignment: Alignment(x, 0),
                  widthFactor: 0.42,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorRetryCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorRetryCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            const Text(
              'Could not reach Supabase',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            SelectableText(
              message,
              maxLines: 3,
              style: const TextStyle(fontSize: 11.5),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Retry Connection'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SunburstPainter extends CustomPainter {
  final double rotation;
  final double pulse;
  final double reveal;
  final bool isDark;

  _SunburstPainter({
    required this.rotation,
    required this.pulse,
    required this.reveal,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.45);
    final baseRadius = math.min(size.width, size.height) * 0.32;

    // 1. Expanding ambient rings
    for (int i = 0; i < 2; i++) {
      final t = (pulse + i * 0.5) % 1.0;
      final r = baseRadius * (0.65 + t * 0.85);
      final alpha = (1.0 - t) * reveal * (isDark ? 0.20 : 0.14);
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = (i.isEven ? AppColors.vermilion : AppColors.solarOrange)
            .withValues(alpha: alpha);
      canvas.drawCircle(center, r, ringPaint);
    }

    // 2. Rotating tapered sun rays (mirrors the logo's ray geometry)
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

    const rayCount = 16;
    final innerR = baseRadius * 0.58;
    final outerR = baseRadius * 1.42;

    for (int i = 0; i < rayCount; i++) {
      final angle = (2 * math.pi / rayCount) * i;
      final isMajor = i.isEven;
      final length = isMajor ? outerR : outerR * 0.84;
      final halfWidth = isMajor ? 0.055 : 0.036;

      final p1 = Offset(
        math.cos(angle - halfWidth) * innerR,
        math.sin(angle - halfWidth) * innerR,
      );
      final p2 = Offset(
        math.cos(angle + halfWidth) * innerR,
        math.sin(angle + halfWidth) * innerR,
      );
      final tip = Offset(math.cos(angle) * length, math.sin(angle) * length);

      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close();

      final rayAlpha =
          reveal * (isDark ? (isMajor ? 0.12 : 0.07) : (isMajor ? 0.09 : 0.05));
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            AppColors.crimson.withValues(alpha: rayAlpha),
            AppColors.solarOrange.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: length));

      canvas.drawPath(path, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SunburstPainter oldDelegate) =>
      oldDelegate.rotation != rotation ||
      oldDelegate.pulse != pulse ||
      oldDelegate.reveal != reveal ||
      oldDelegate.isDark != isDark;
}
