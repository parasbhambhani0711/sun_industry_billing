import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_shell.dart';
import '../../core/app_theme.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';

class CompanyPickerScreen extends StatefulWidget {
  final List<Company>? initialCompanies;
  final Map<String, List<FinancialYear>>? initialFysByCompany;

  const CompanyPickerScreen({
    super.key,
    this.initialCompanies,
    this.initialFysByCompany,
  });

  @override
  State<CompanyPickerScreen> createState() => _CompanyPickerScreenState();
}

class _CompanyPickerScreenState extends State<CompanyPickerScreen>
    with SingleTickerProviderStateMixin {
  late bool _loading = widget.initialCompanies == null;
  String? _error;
  int _loadReq = 0;

  late List<Company> _companies = widget.initialCompanies ?? [];
  late Map<String, List<FinancialYear>> _fysByCompany =
      widget.initialFysByCompany ?? {};
  final Map<String, FinancialYear> _selectedFyByCompany = {};

  final FocusNode _rootFocus = FocusNode();

  late final AnimationController _introCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  final List<CurvedAnimation> _curves = [];

  late final Animation<double> _headerFade;
  late final Animation<Offset> _headerSlide;
  late final Animation<double> _cardsFade;
  late final Animation<Offset> _cardsSlide;

  CurvedAnimation _curve(
    double start,
    double end, [
    Curve curve = Curves.easeOutCubic,
  ]) {
    final anim = CurvedAnimation(
      parent: _introCtrl,
      curve: Interval(start, end, curve: curve),
    );
    _curves.add(anim);
    return anim;
  }

  @override
  void initState() {
    super.initState();

    final headerC = _curve(0.0, 0.65);
    _headerFade = headerC;
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(headerC);

    final cardsC = _curve(0.24, 1.0);
    _cardsFade = cardsC;
    _cardsSlide = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(cardsC);

    _syncSelectedFys();
    _introCtrl.forward();

    if (widget.initialCompanies == null) {
      _loadData();
    }
  }

  @override
  void dispose() {
    for (final c in _curves) {
      c.dispose();
    }
    _introCtrl.dispose();
    _rootFocus.dispose();
    super.dispose();
  }

  FinancialYear? _defaultFy(List<FinancialYear> fys) {
    if (fys.isEmpty) return null;
    for (final fy in fys) {
      if (!fy.isTest) return fy;
    }
    return fys.first;
  }

  void _syncSelectedFys() {
    for (final c in _companies) {
      final fys = _fysByCompany[c.id] ?? const [];
      if (fys.isEmpty) {
        _selectedFyByCompany.remove(c.id);
        continue;
      }
      final prev = _selectedFyByCompany[c.id];
      final stillValid = prev != null && fys.any((fy) => fy.id == prev.id);
      if (!stillValid) {
        _selectedFyByCompany[c.id] = _defaultFy(fys)!;
      }
    }
  }

  Future<void> _loadData() async {
    final req = ++_loadReq;
    setState(() {
      _loading = true;
      _error = null;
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

      if (!mounted || req != _loadReq) return;
      setState(() {
        _companies = companies;
        _fysByCompany = fysMap;
        _syncSelectedFys();
        _loading = false;
      });
    } catch (e) {
      if (!mounted || req != _loadReq) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _openCompany(Company company) {
    final fys = _fysByCompany[company.id] ?? [];
    if (fys.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No financial year found for ${company.name}.')),
      );
      return;
    }

    final initialFy = _selectedFyByCompany[company.id] ?? _defaultFy(fys)!;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AppShell(
          company: company,
          financialYears: fys,
          initialFy: initialFy,
        ),
      ),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyR && !_loading) {
      _loadData();
      return KeyEventResult.handled;
    }

    if (_loading || _error != null) return KeyEventResult.ignored;

    final digitKeys = <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    final numpadKeys = <LogicalKeyboardKey>[
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad4,
      LogicalKeyboardKey.numpad5,
      LogicalKeyboardKey.numpad6,
      LogicalKeyboardKey.numpad7,
      LogicalKeyboardKey.numpad8,
      LogicalKeyboardKey.numpad9,
    ];

    int idx = digitKeys.indexOf(key);
    if (idx == -1) idx = numpadKeys.indexOf(key);
    if (idx != -1 && idx < _companies.length) {
      _openCompany(_companies[idx]);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = Responsive.isCompact(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    final bg = isDark ? const Color(0xFF121316) : const Color(0xFFFAF8F4);
    final mutedText = isDark
        ? const Color(0xFF9EA5B2)
        : const Color(0xFF636872);

    return Focus(
      focusNode: _rootFocus,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Soft unclipped ambient sunlit glow matching the splash screen
            IgnorePointer(
              child: RepaintBoundary(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.44),
                      radius: 0.78,
                      colors: [
                        const Color(0xFFFFC107)
                            .withValues(alpha: isDark ? 0.13 : 0.16),
                        const Color(0xFFFF7A00)
                            .withValues(alpha: isDark ? 0.05 : 0.06),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.36, 1.0],
                    ),
                  ),
                ),
              ),
            ),

            SafeArea(
              child: Stack(
                children: [
                  // Quiet top-right controls
                  Positioned(
                    top: 12,
                    right: 16,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: isCompact ? 'Refresh' : 'Refresh (R)',
                          onPressed: _loading ? null : _loadData,
                          icon: _loading && _companies.isNotEmpty
                              ? SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: scheme.primary,
                                  ),
                                )
                              : Icon(Icons.refresh_rounded, color: mutedText),
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          tooltip: isDark
                              ? 'Switch to Light Mode'
                              : 'Switch to Dark Mode',
                          onPressed: toggleThemeMode,
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            color: mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Main open-canvas layout
                  Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 18 : 32,
                        vertical: isCompact ? 28 : 32,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Borderless logo lockup floating directly on canvas
                            FadeTransition(
                              opacity: _headerFade,
                              child: SlideTransition(
                                position: _headerSlide,
                                child: Column(
                                  children: [
                                    RepaintBoundary(
                                      child: _UnboxedSunLockup(
                                        isDark: isDark,
                                        width: isCompact ? 210 : 260,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Select a workspace to begin billing',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: isCompact ? 13.5 : 14.5,
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: 0.2,
                                        color: mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            SizedBox(height: isCompact ? 28 : 38),

                            // State content
                            FadeTransition(
                              opacity: _cardsFade,
                              child: SlideTransition(
                                position: _cardsSlide,
                                child: _buildBody(
                                  context,
                                  isCompact: isCompact,
                                  isDark: isDark,
                                  mutedText: mutedText,
                                ),
                              ),
                            ),

                            if (!isCompact &&
                                !_loading &&
                                _error == null &&
                                _companies.isNotEmpty) ...[
                              const SizedBox(height: 26),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _KeycapHint(
                                    label: _companies.length >= 2
                                        ? '1–${_companies.length}'
                                        : '1',
                                    text: 'Open workspace',
                                    isDark: isDark,
                                    mutedText: mutedText,
                                  ),
                                  const SizedBox(width: 18),
                                  _KeycapHint(
                                    label: 'R',
                                    text: 'Refresh',
                                    isDark: isDark,
                                    mutedText: mutedText,
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required bool isCompact,
    required bool isDark,
    required Color mutedText,
  }) {
    final scheme = Theme.of(context).colorScheme;

    if (_loading && _companies.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1C1F26) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.cloud_off_rounded,
                      color: scheme.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Could not load companies',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SelectableText(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: mutedText),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _loadData,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_companies.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.apartment_rounded, size: 36, color: mutedText),
            const SizedBox(height: 10),
            Text(
              'No companies found in database',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: mutedText,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _loadData,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh'),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (_, constraints) {
        final twoColumn = !isCompact && constraints.maxWidth >= 640;

        if (!twoColumn) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(_companies.length, (i) {
              final c = _companies[i];
              final fys = _fysByCompany[c.id] ?? const [];
              return Padding(
                padding: EdgeInsets.only(
                  bottom: i == _companies.length - 1 ? 0 : 14,
                ),
                child: _WorkspaceTile(
                  company: c,
                  financialYears: fys,
                  selectedFy: _selectedFyByCompany[c.id] ?? _defaultFy(fys),
                  shortcutNumber: i < 9 && !isCompact ? i + 1 : null,
                  isDark: isDark,
                  onSelectFy: (fy) =>
                      setState(() => _selectedFyByCompany[c.id] = fy),
                  onOpen: () => _openCompany(c),
                ),
              );
            }),
          );
        }

        // Balanced side-by-side 2-column rows on desktop
        final rows = <Widget>[];
        for (int i = 0; i < _companies.length; i += 2) {
          final first = _companies[i];
          final firstFys = _fysByCompany[first.id] ?? const [];
          final hasSecond = i + 1 < _companies.length;
          final second = hasSecond ? _companies[i + 1] : null;
          final secondFys = second != null
              ? (_fysByCompany[second.id] ?? const [])
              : const <FinancialYear>[];

          if (i > 0) rows.add(const SizedBox(height: 18));

          if (!hasSecond && _companies.length == 1) {
            rows.add(
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: _WorkspaceTile(
                    company: first,
                    financialYears: firstFys,
                    selectedFy:
                        _selectedFyByCompany[first.id] ?? _defaultFy(firstFys),
                    shortcutNumber: 1,
                    isDark: isDark,
                    onSelectFy: (fy) =>
                        setState(() => _selectedFyByCompany[first.id] = fy),
                    onOpen: () => _openCompany(first),
                  ),
                ),
              ),
            );
          } else {
            rows.add(
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _WorkspaceTile(
                        company: first,
                        financialYears: firstFys,
                        selectedFy:
                            _selectedFyByCompany[first.id] ??
                            _defaultFy(firstFys),
                        shortcutNumber: i < 9 ? i + 1 : null,
                        isDark: isDark,
                        onSelectFy: (fy) =>
                            setState(() => _selectedFyByCompany[first.id] = fy),
                        onOpen: () => _openCompany(first),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: second != null
                          ? _WorkspaceTile(
                              company: second,
                              financialYears: secondFys,
                              selectedFy:
                                  _selectedFyByCompany[second.id] ??
                                  _defaultFy(secondFys),
                              shortcutNumber: (i + 1) < 9 ? i + 2 : null,
                              isDark: isDark,
                              onSelectFy: (fy) => setState(
                                () => _selectedFyByCompany[second.id] = fy,
                              ),
                              onOpen: () => _openCompany(second),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            );
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// UNBOXED SUN INDUSTRIES LOCKUP (exact splash proportions, zero border box)
// ─────────────────────────────────────────────────────────────────────────────
class _UnboxedSunLockup extends StatelessWidget {
  final bool isDark;
  final double width;

  const _UnboxedSunLockup({required this.isDark, required this.width});

  static const double _designW = 580.0;
  static const double _designH = 374.0;
  static const double _sunW = 540.0;
  static const double _sunH = 334.0;
  static const double _textTop = 250.0;
  static const double _swooshTop = 337.0;

  @override
  Widget build(BuildContext context) {
    final industriesColor = isDark
        ? const Color(0xFFF2F3F5)
        : const Color(0xFF1E1F22);

    return SizedBox(
      width: width,
      height: width * (_designH / _designW),
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: _designW,
          height: _designH,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 0,
                left: (_designW - _sunW) / 2,
                width: _sunW,
                height: _sunH,
                child: Image.asset(
                  'assets/sun_only.png',
                  width: _sunW,
                  height: _sunH,
                  cacheWidth: 640,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.wb_sunny_rounded,
                    size: 112,
                    color: Color(0xFFFF6D00),
                  ),
                ),
              ),
              Positioned(
                top: _textTop,
                left: 10,
                right: 10,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (bounds) => const LinearGradient(
                          begin: Alignment.bottomLeft,
                          end: Alignment.topRight,
                          colors: [
                            Color(0xFFFF3A00),
                            Color(0xFFFF7000),
                            Color(0xFFFFC800),
                          ],
                          stops: [0.0, 0.50, 1.0],
                        ).createShader(bounds),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'SUN',
                            style: TextStyle(
                              fontSize: 82,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              letterSpacing: 0,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 22),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'INDUSTRIES',
                          style: TextStyle(
                            fontSize: 51,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                            letterSpacing: 0.4,
                            color: industriesColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Positioned(
                top: _swooshTop,
                left: (_designW - 546) / 2,
                width: 546,
                height: 34,
                child: CustomPaint(painter: _HeaderSwooshPainter()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderSwooshPainter extends CustomPainter {
  const _HeaderSwooshPainter();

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
  bool shouldRepaint(covariant _HeaderSwooshPainter oldDelegate) => false;
}

// ─────────────────────────────────────────────────────────────────────────────
// CLEAN WORKSPACE TILE (hover lift, FY selector, tabular GSTIN, arrow slide)
// ─────────────────────────────────────────────────────────────────────────────
class _WorkspaceTile extends StatefulWidget {
  final Company company;
  final List<FinancialYear> financialYears;
  final FinancialYear? selectedFy;
  final int? shortcutNumber;
  final bool isDark;
  final ValueChanged<FinancialYear> onSelectFy;
  final VoidCallback onOpen;

  const _WorkspaceTile({
    required this.company,
    required this.financialYears,
    required this.selectedFy,
    required this.shortcutNumber,
    required this.isDark,
    required this.onSelectFy,
    required this.onOpen,
  });

  @override
  State<_WorkspaceTile> createState() => _WorkspaceTileState();
}

class _WorkspaceTileState extends State<_WorkspaceTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = widget.company;
    final isGuj = c.code == 'GUJ' || c.invoicePrefix == 'SIG';
    final accent = isGuj ? AppColors.crimson : AppColors.vermilion;
    final cardBg = widget.isDark ? const Color(0xFF1C1F26) : Colors.white;
    final muted = widget.isDark
        ? const Color(0xFF9EA5B2)
        : const Color(0xFF636872);
    final hairline = widget.isDark
        ? const Color(0xFF2B2F39)
        : const Color(0xFFE7E2D9);
    final fy = widget.selectedFy;
    final locationLabel = [
      if (c.stateCode.isNotEmpty) c.stateCode,
      c.stateName,
    ].join(' · ');

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -3 : 0, 0),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _hovered ? accent.withValues(alpha: 0.72) : hairline,
            width: _hovered ? 1.4 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: (_hovered ? accent : Colors.black).withValues(
                alpha: _hovered
                    ? (widget.isDark ? 0.18 : 0.11)
                    : (widget.isDark ? 0.22 : 0.045),
              ),
              blurRadius: _hovered ? 26 : 14,
              offset: Offset(0, _hovered ? 12 : 5),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onOpen,
            splashColor: accent.withValues(alpha: 0.08),
            highlightColor: accent.withValues(alpha: 0.04),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Top row: prefix monogram + FY badge / switcher
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: isGuj
                              ? const LinearGradient(
                                  colors: [
                                    AppColors.crimson,
                                    AppColors.vermilion,
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                )
                              : AppColors.accentBadgeGradient,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Text(
                          c.invoicePrefix,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (fy != null)
                        _FyBadge(
                          selectedFy: fy,
                          allFys: widget.financialYears,
                          scheme: scheme,
                          onSelectFy: widget.onSelectFy,
                        ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Identity block
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          height: 1.2,
                          color: widget.isDark
                              ? const Color(0xFFF3F4F6)
                              : const Color(0xFF17191D),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        locationLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: accent.withValues(
                            alpha: widget.isDark ? 0.92 : 0.88,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'GSTIN ${c.gstin}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.2,
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Subtle footer action strip
                  Container(
                    padding: const EdgeInsets.only(top: 14),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: hairline)),
                    ),
                    child: Row(
                      children: [
                        if (widget.shortcutNumber != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: widget.isDark
                                  ? const Color(0xFF252932)
                                  : const Color(0xFFF3F0EA),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '${widget.shortcutNumber}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: muted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          fy == null ? 'No financial year' : 'Open workspace',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _hovered ? accent : muted,
                          ),
                        ),
                        const Spacer(),
                        AnimatedSlide(
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          offset: _hovered
                              ? const Offset(0.22, 0)
                              : Offset.zero,
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 19,
                            color: _hovered ? accent : muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FyBadge extends StatelessWidget {
  final FinancialYear selectedFy;
  final List<FinancialYear> allFys;
  final ColorScheme scheme;
  final ValueChanged<FinancialYear> onSelectFy;

  const _FyBadge({
    required this.selectedFy,
    required this.allFys,
    required this.scheme,
    required this.onSelectFy,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selectedFy.isTest
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest.withValues(alpha: 0.7);
    final fg = selectedFy.isTest ? scheme.onPrimaryContainer : scheme.onSurface;
    final canSwitch = allFys.length > 1;

    final badgeContent = Container(
      padding: EdgeInsets.fromLTRB(10, 5, canSwitch ? 6 : 10, 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selectedFy.isTest) ...[
            Icon(Icons.science_outlined, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            selectedFy.isTest ? 'TEST' : 'FY ${selectedFy.label}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (canSwitch) ...[
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: fg),
          ],
        ],
      ),
    );

    if (!canSwitch) return badgeContent;

    return PopupMenuButton<FinancialYear>(
      tooltip: 'Choose financial year',
      onSelected: onSelectFy,
      itemBuilder: (_) => allFys
          .map(
            (fy) => PopupMenuItem<FinancialYear>(
              value: fy,
              child: Row(
                children: [
                  Icon(
                    fy.isTest
                        ? Icons.science_outlined
                        : Icons.calendar_today_outlined,
                    size: 15,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    fy.isTest ? 'TEST (Sandbox)' : 'FY ${fy.label}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (fy.id == selectedFy.id) ...[
                    const Spacer(),
                    Icon(Icons.check_rounded, size: 16, color: scheme.primary),
                  ],
                ],
              ),
            ),
          )
          .toList(),
      child: badgeContent,
    );
  }
}

class _KeycapHint extends StatelessWidget {
  final String label;
  final String text;
  final bool isDark;
  final Color mutedText;

  const _KeycapHint({
    required this.label,
    required this.text,
    required this.isDark,
    required this.mutedText,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E222A) : const Color(0xFFEFECE6),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: mutedText,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: mutedText,
          ),
        ),
      ],
    );
  }
}
