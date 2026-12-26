import 'package:flutter/material.dart';

import '../features/bills/bills_list_screen.dart';
import '../features/company/company_picker_screen.dart';
import '../features/ledger/ledger_screen.dart';
import '../features/parties/parties_screen.dart';
import '../features/products/products_screen.dart';
import '../models/company.dart';
import '../widgets/sun_logo.dart';
import 'app_theme.dart';
import 'responsive.dart';

class AppShell extends StatefulWidget {
  final Company company;
  final List<FinancialYear> financialYears;
  final FinancialYear initialFy;

  const AppShell({
    super.key,
    required this.company,
    required this.financialYears,
    required this.initialFy,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  late String _selectedFyId = widget.initialFy.id;

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final stillValid = widget.financialYears.any((f) => f.id == _selectedFyId);
    if (!stillValid || oldWidget.company.id != widget.company.id) {
      _selectedFyId = widget.initialFy.id;
    }
  }

  FinancialYear get _activeFy {
    for (final fy in widget.financialYears) {
      if (fy.id == _selectedFyId) return fy;
    }
    return widget.financialYears.isNotEmpty
        ? widget.financialYears.first
        : widget.initialFy;
  }

  static const _navItems = <({String label, IconData icon})>[
    (label: 'Sales', icon: Icons.receipt_long),
    (label: 'Purchase', icon: Icons.shopping_cart_outlined),
    (label: 'Parties', icon: Icons.people_outline),
    (label: 'Products', icon: Icons.inventory_2_outlined),
    (label: 'Ledger', icon: Icons.menu_book_outlined),
  ];

  void _switchCompany() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const CompanyPickerScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = Responsive.of(context);
    final isCompact = size == ScreenSize.compact;
    final isExpanded = size == ScreenSize.expanded;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final activeFy = _activeFy;
    final dropdownYears = widget.financialYears.isNotEmpty
        ? widget.financialYears
        : [activeFy];
    final dropdownValue = dropdownYears.any((f) => f.id == activeFy.id)
        ? activeFy.id
        : dropdownYears.first.id;

    final content = IndexedStack(
      index: _selectedIndex,
      children: [
        BillsListScreen(
          key: ValueKey('sales_${widget.company.id}_${activeFy.id}'),
          company: widget.company,
          fy: activeFy,
          invoiceType: 'sale',
        ),
        BillsListScreen(
          key: ValueKey('purchase_${widget.company.id}_${activeFy.id}'),
          company: widget.company,
          fy: activeFy,
          invoiceType: 'purchase',
        ),
        PartiesScreen(
          key: ValueKey('parties_${widget.company.id}_${activeFy.id}'),
          company: widget.company,
          fy: activeFy,
        ),
        ProductsScreen(
          key: ValueKey('products_${widget.company.id}'),
          company: widget.company,
        ),
        LedgerScreen(
          key: ValueKey('ledger_${widget.company.id}_${activeFy.id}'),
          company: widget.company,
          fy: activeFy,
        ),
      ],
    );

    final fySelector = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: activeFy.isTest
            ? scheme.primaryContainer
            : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: dropdownValue,
          isDense: true,
          borderRadius: BorderRadius.circular(10),
          items: dropdownYears
              .map(
                (fy) => DropdownMenuItem<String>(
                  value: fy.id,
                  child: Text(
                    fy.isTest
                        ? (isCompact ? 'TEST' : 'TEST (Sandbox)')
                        : 'FY ${fy.label}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: fy.isTest
                          ? scheme.onPrimaryContainer
                          : scheme.onSurface,
                    ),
                  ),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) setState(() => _selectedFyId = value);
          },
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (!isCompact) ...[
              const SunLogo(height: 26, padding: 5, borderRadius: 8),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.company.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (!isCompact)
                    Text(
                      'Prefix: ${widget.company.invoicePrefix} · GSTIN: ${widget.company.gstin}',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Center(child: fySelector),
          IconButton(
            tooltip: isDark ? 'Light Mode' : 'Dark Mode',
            onPressed: toggleThemeMode,
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Switch Company',
            onPressed: _switchCompany,
            icon: const Icon(Icons.swap_horiz),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          if (activeFy.isTest)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                border: Border(
                  bottom: BorderSide(
                    color: scheme.primary.withValues(alpha: 0.25),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.science_outlined,
                    size: 15,
                    color: scheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'TEST MODE — Practice bills created here stay isolated from live financial years.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: isCompact
                ? SafeArea(top: false, child: content)
                : Row(
                    children: [
                      NavigationRail(
                        extended: isExpanded,
                        selectedIndex: _selectedIndex,
                        onDestinationSelected: (i) =>
                            setState(() => _selectedIndex = i),
                        destinations: _navItems
                            .map(
                              (item) => NavigationRailDestination(
                                icon: Icon(item.icon),
                                label: Text(item.label),
                              ),
                            )
                            .toList(),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: content),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: isCompact
          ? Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              child: NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (i) =>
                    setState(() => _selectedIndex = i),
                destinations: _navItems
                    .map(
                      (item) => NavigationDestination(
                        icon: Icon(item.icon),
                        label: item.label,
                      ),
                    )
                    .toList(),
              ),
            )
          : null,
    );
  }
}
