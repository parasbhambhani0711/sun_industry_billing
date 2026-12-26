import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_shell.dart';
import '../../core/app_theme.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';
import '../../widgets/sun_logo.dart';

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

class _CompanyPickerScreenState extends State<CompanyPickerScreen> {
  late bool _loading = widget.initialCompanies == null;
  String? _error;
  late List<Company> _companies = widget.initialCompanies ?? [];
  late Map<String, List<FinancialYear>> _fysByCompany =
      widget.initialFysByCompany ?? {};

  @override
  void initState() {
    super.initState();
    if (widget.initialCompanies == null) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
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

      if (!mounted) return;
      setState(() {
        _companies = companies;
        _fysByCompany = fysMap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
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

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AppShell(
          company: company,
          financialYears: fys,
          initialFy: fys.first,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = Responsive.isCompact(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            // Subtle top-right theme switcher
            Positioned(
              top: 12,
              right: 12,
              child: IconButton.outlined(
                tooltip: isDark
                    ? 'Switch to Light Mode'
                    : 'Switch to Dark Mode',
                onPressed: toggleThemeMode,
                icon: Icon(
                  isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                ),
              ),
            ),
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(isCompact ? 18 : 36),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 660),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: SunLogo(
                          height: isCompact ? 76 : 92,
                          padding: 14,
                          borderRadius: 20,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Select company to open billing workspace',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 26),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Could not load companies from Supabase',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 8),
                                SelectableText(
                                  _error!,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: _loadData,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        ..._companies.map((c) {
                          final fys = _fysByCompany[c.id] ?? [];
                          final latestFy = fys.isNotEmpty ? fys.first : null;
                          final isGuj = c.code == 'GUJ';

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Card(
                              child: InkWell(
                                onTap: () => _openCompany(c),
                                child: Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 52,
                                        height: 52,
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
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Text(
                                          c.invoicePrefix,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              c.name,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              'GSTIN: ${c.gstin} · ${c.stateName}',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (latestFy != null)
                                        Chip(
                                          label: Text('FY: ${latestFy.label}'),
                                          backgroundColor: latestFy.isTest
                                              ? scheme.primaryContainer
                                              : null,
                                          labelStyle: TextStyle(
                                            color: latestFy.isTest
                                                ? scheme.onPrimaryContainer
                                                : scheme.onSurface,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      const SizedBox(width: 6),
                                      Icon(
                                        Icons.chevron_right,
                                        color: scheme.primary,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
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
