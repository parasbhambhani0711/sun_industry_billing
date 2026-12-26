import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';
import '../../models/invoice.dart';
import '../../models/party.dart';
import '../../models/product.dart';
import '../parties/parties_screen.dart';
import '../products/products_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DOT & CASE-INSENSITIVE SEARCH HELPERS (reused by bills_list_screen.dart)
// ─────────────────────────────────────────────────────────────────────────────
String _compact(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool smartSearchMatch(List<String?> fields, String rawQuery) {
  final trimmed = rawQuery.trim();
  if (trimmed.isEmpty) return true;

  final queryCompact = _compact(trimmed);
  if (queryCompact.isEmpty) return true;

  final compactFields = fields
      .whereType<String>()
      .map(_compact)
      .where((f) => f.isNotEmpty)
      .toList();
  if (compactFields.any((f) => f.contains(queryCompact))) return true;

  final tokens = trimmed
      .split(RegExp(r'\s+'))
      .map(_compact)
      .where((t) => t.isNotEmpty)
      .toList();
  return tokens.length > 1 &&
      tokens.every((t) => compactFields.any((f) => f.contains(t)));
}

/// Lower score ranks higher:
/// 0 = primary field starts with query, 1 = a word in primary starts with query,
/// 2 = primary contains query, 3 = matched in secondary fields.
int smartSearchScore(List<String?> fields, String rawQuery) {
  final trimmed = rawQuery.trim();
  if (trimmed.isEmpty) return 0;

  final q = _compact(trimmed);
  if (q.isEmpty) return 0;

  final primaryRaw = fields.isNotEmpty ? (fields.first ?? '') : '';
  final primaryCompact = _compact(primaryRaw);

  if (primaryCompact.startsWith(q)) return 0;

  final words = primaryRaw
      .split(RegExp(r'[\s/\-]+'))
      .map(_compact)
      .where((w) => w.isNotEmpty);
  if (words.any((w) => w.startsWith(q))) return 1;

  if (primaryCompact.contains(q)) return 2;
  return 3;
}

void _scrollListToIndex(ScrollController ctrl, int index, double rowHeight) {
  if (!ctrl.hasClients) return;
  final pos = ctrl.position;
  final top = index * rowHeight;
  final bottom = top + rowHeight;
  if (top < pos.pixels) {
    ctrl.jumpTo(top.clamp(pos.minScrollExtent, pos.maxScrollExtent));
  } else if (bottom > pos.pixels + pos.viewportDimension) {
    ctrl.jumpTo(
      (bottom - pos.viewportDimension).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PARTY PICKER
// ─────────────────────────────────────────────────────────────────────────────
class PartyPickerSheet extends StatefulWidget {
  final Company company;
  final FinancialYear fy;
  final String invoiceType;

  const PartyPickerSheet({
    super.key,
    required this.company,
    required this.fy,
    required this.invoiceType,
  });

  static Future<Party?> show(
    BuildContext context, {
    required Company company,
    required FinancialYear fy,
    required String invoiceType,
  }) {
    final content = PartyPickerSheet(
      company: company,
      fy: fy,
      invoiceType: invoiceType,
    );

    if (Responsive.isCompact(context)) {
      return showModalBottomSheet<Party>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (sheetCtx) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: FractionallySizedBox(heightFactor: 0.88, child: content),
        ),
      );
    }

    return showDialog<Party>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 600),
          child: content,
        ),
      ),
    );
  }

  @override
  State<PartyPickerSheet> createState() => _PartyPickerSheetState();
}

class _PartyPickerSheetState extends State<PartyPickerSheet> {
  static const double _rowHeight = 56;

  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  late final FocusNode _searchFocus = FocusNode(onKeyEvent: _handleSearchKey);

  bool _loading = true;
  bool _openingForm = false;
  bool _closing = false;
  String? _error;
  List<Party> _parties = [];
  int _activeIndex = 0;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _load(notifyStart: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant PartyPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.company.id != widget.company.id) {
      _parties = [];
      _activeIndex = 0;
      _loading = true;
      _error = null;
      _load(notifyStart: false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _close([Party? selected]) {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.pop(context, selected);
  }

  Future<void> _load({bool notifyStart = true}) async {
    final seq = ++_loadSeq;
    final companyId = widget.company.id;

    if (notifyStart && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final rows = await Supabase.instance.client
          .from('parties')
          .select()
          .eq('company_id', companyId)
          .order('name');

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _parties = (rows as List)
            .map((e) => Party.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _activeIndex = 0;
        _loading = false;
      });
    } on PostgrestException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e.code == '42703'
            ? 'Missing company_id column on parties table. Run the Supabase SQL migration first.'
            : e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<Party> get _filtered {
    final q = _searchCtrl.text;
    final list = _parties
        .where(
          (p) => smartSearchMatch([p.name, p.city, p.gstin, p.stateName], q),
        )
        .toList();

    final preferred = widget.invoiceType == 'sale' ? 'debtor' : 'creditor';
    final hasQuery = q.trim().isNotEmpty;

    list.sort((a, b) {
      if (hasQuery) {
        final sa = smartSearchScore([a.name, a.city, a.gstin, a.stateName], q);
        final sb = smartSearchScore([b.name, b.city, b.gstin, b.stateName], q);
        if (sa != sb) return sa.compareTo(sb);
      }
      final aMatch = a.groupType == preferred || a.groupType == 'both' ? 0 : 1;
      final bMatch = b.groupType == preferred || b.groupType == 'both' ? 0 : 1;
      if (aMatch != bMatch) return aMatch.compareTo(bMatch);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  KeyEventResult _handleSearchKey(FocusNode node, KeyEvent event) {
    final isDownOrRepeat = event is KeyDownEvent || event is KeyRepeatEvent;
    if (!isDownOrRepeat) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final items = _filtered;

    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      _close();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyN &&
        HardwareKeyboard.instance.isAltPressed &&
        event is KeyDownEvent) {
      _addParty();
      return KeyEventResult.handled;
    }

    if (items.isEmpty) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _activeIndex = (_activeIndex + 1).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _activeIndex = (_activeIndex - 1).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      setState(() {
        _activeIndex = (_activeIndex + 6).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      setState(() {
        _activeIndex = (_activeIndex - 6).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        event is KeyDownEvent) {
      final safeIdx = _activeIndex.clamp(0, items.length - 1);
      _close(items[safeIdx]);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  Future<void> _addParty() async {
    if (_openingForm || _closing) return;
    _openingForm = true;
    try {
      final res = await PartyFormSheet.show(
        context,
        company: widget.company,
        fy: widget.fy,
      );
      if (res == null || !mounted) return;
      _close(res.party);
    } finally {
      _openingForm = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _filtered;
    final activeIdx = items.isEmpty
        ? 0
        : _activeIndex.clamp(0, items.length - 1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.invoiceType == 'sale'
                          ? 'Select Buyer'
                          : 'Select Supplier',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      widget.company.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _addParty,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New Party'),
              ),
              IconButton(
                onPressed: _close,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _searchCtrl,
            focusNode: _searchFocus,
            onChanged: (_) => setState(() => _activeIndex = 0),
            decoration: InputDecoration(
              hintText: 'Search party',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _activeIndex = 0);
                        _searchFocus.requestFocus();
                      },
                    ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SelectableText(_error!),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No party found'),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _addParty,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Party'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  itemExtent: _rowHeight,
                  itemCount: items.length,
                  itemBuilder: (_, idx) {
                    final p = items[idx];
                    final sameState = p.stateCode == widget.company.stateCode;
                    final isActive = idx == activeIdx;

                    return MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onHover: (_) {
                        if (_activeIndex != idx) {
                          setState(() => _activeIndex = idx);
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _close(p),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isActive
                                ? scheme.primaryContainer.withValues(
                                    alpha: 0.65,
                                  )
                                : null,
                            border: Border(
                              left: BorderSide(
                                width: 3,
                                color: isActive
                                    ? scheme.primary
                                    : Colors.transparent,
                              ),
                              bottom: BorderSide(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: isActive
                                            ? FontWeight.w800
                                            : FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        if ((p.city ?? '').isNotEmpty) p.city!,
                                        p.stateName,
                                        if ((p.gstin ?? '').isNotEmpty)
                                          p.gstin!,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                sameState ? 'CGST+SGST' : 'IGST',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: sameState
                                      ? scheme.onSurfaceVariant
                                      : scheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (!Responsive.isCompact(context))
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Text(
              '↑↓ Move   Enter Select   Alt+N New   Esc Close',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PRODUCT PICKER
// ─────────────────────────────────────────────────────────────────────────────
class ProductPickerSheet extends StatefulWidget {
  final Company company;

  const ProductPickerSheet({super.key, required this.company});

  static Future<Product?> show(
    BuildContext context, {
    required Company company,
  }) {
    final content = ProductPickerSheet(company: company);

    if (Responsive.isCompact(context)) {
      return showModalBottomSheet<Product>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (sheetCtx) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: FractionallySizedBox(heightFactor: 0.85, child: content),
        ),
      );
    }

    return showDialog<Product>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 560),
          child: content,
        ),
      ),
    );
  }

  @override
  State<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<ProductPickerSheet> {
  static const double _rowHeight = 56;

  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  late final FocusNode _searchFocus = FocusNode(onKeyEvent: _handleSearchKey);

  bool _loading = true;
  bool _openingForm = false;
  bool _closing = false;
  String? _error;
  List<Product> _products = [];
  int _activeIndex = 0;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _load(notifyStart: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant ProductPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.company.id != widget.company.id) {
      _products = [];
      _activeIndex = 0;
      _loading = true;
      _error = null;
      _load(notifyStart: false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _close([Product? selected]) {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.pop(context, selected);
  }

  Future<void> _load({bool notifyStart = true}) async {
    final seq = ++_loadSeq;
    final companyId = widget.company.id;

    if (notifyStart && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final rows = await Supabase.instance.client
          .from('products')
          .select()
          .eq('company_id', companyId)
          .order('name');

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _products = (rows as List)
            .map((e) => Product.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _activeIndex = 0;
        _loading = false;
      });
    } on PostgrestException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e.code == '42703'
            ? 'Missing company_id column on products table. Run the Supabase SQL migration first.'
            : e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<Product> get _filtered {
    final q = _searchCtrl.text;
    final list = _products
        .where((p) => smartSearchMatch([p.name, p.hsnCode, p.unit], q))
        .toList();

    if (q.trim().isNotEmpty) {
      list.sort((a, b) {
        final sa = smartSearchScore([a.name, a.hsnCode, a.unit], q);
        final sb = smartSearchScore([b.name, b.hsnCode, b.unit], q);
        if (sa != sb) return sa.compareTo(sb);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }
    return list;
  }

  KeyEventResult _handleSearchKey(FocusNode node, KeyEvent event) {
    final isDownOrRepeat = event is KeyDownEvent || event is KeyRepeatEvent;
    if (!isDownOrRepeat) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final items = _filtered;

    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      _close();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyN &&
        HardwareKeyboard.instance.isAltPressed &&
        event is KeyDownEvent) {
      _addProduct();
      return KeyEventResult.handled;
    }

    if (items.isEmpty) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _activeIndex = (_activeIndex + 1).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _activeIndex = (_activeIndex - 1).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      setState(() {
        _activeIndex = (_activeIndex + 6).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      setState(() {
        _activeIndex = (_activeIndex - 6).clamp(0, items.length - 1);
      });
      _scrollListToIndex(_scrollCtrl, _activeIndex, _rowHeight);
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        event is KeyDownEvent) {
      final safeIdx = _activeIndex.clamp(0, items.length - 1);
      _close(items[safeIdx]);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  Future<void> _addProduct() async {
    if (_openingForm || _closing) return;
    _openingForm = true;
    try {
      final created = await ProductFormSheet.show(
        context,
        company: widget.company,
      );
      if (created == null || !mounted) return;
      _close(created);
    } finally {
      _openingForm = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _filtered;
    final activeIdx = items.isEmpty
        ? 0
        : _activeIndex.clamp(0, items.length - 1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select Product',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      widget.company.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _addProduct,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New Product'),
              ),
              IconButton(
                onPressed: _close,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _searchCtrl,
            focusNode: _searchFocus,
            onChanged: (_) => setState(() => _activeIndex = 0),
            decoration: InputDecoration(
              hintText: 'Search product',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _activeIndex = 0);
                        _searchFocus.requestFocus();
                      },
                    ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SelectableText(_error!),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No product found'),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _addProduct,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Product'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  itemExtent: _rowHeight,
                  itemCount: items.length,
                  itemBuilder: (_, idx) {
                    final p = items[idx];
                    final isActive = idx == activeIdx;

                    return MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onHover: (_) {
                        if (_activeIndex != idx) {
                          setState(() => _activeIndex = idx);
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _close(p),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isActive
                                ? scheme.primaryContainer.withValues(
                                    alpha: 0.65,
                                  )
                                : null,
                            border: Border(
                              left: BorderSide(
                                width: 3,
                                color: isActive
                                    ? scheme.primary
                                    : Colors.transparent,
                              ),
                              bottom: BorderSide(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: isActive
                                            ? FontWeight.w800
                                            : FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        if ((p.hsnCode ?? '').isNotEmpty)
                                          'HSN ${p.hsnCode}',
                                        if ((p.unit ?? '').isNotEmpty) p.unit!,
                                        'GST ${p.defaultGstPct.toStringAsFixed(1)}%',
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                AppFormat.rupee(p.defaultRate),
                                style: AppTheme.moneyStyle(
                                  context,
                                  bold: true,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (!Responsive.isCompact(context))
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Text(
              '↑↓ Move   Enter Select   Alt+N New   Esc Close',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// LINE ITEM EDITOR
// ─────────────────────────────────────────────────────────────────────────────
class LineItemSheet extends StatefulWidget {
  final Product? product;
  final InvoiceItem? existing;
  final String taxMode;
  final String docType;

  const LineItemSheet({
    super.key,
    this.product,
    this.existing,
    required this.taxMode,
    required this.docType,
  });

  static Future<InvoiceItem?> show(
    BuildContext context, {
    Product? product,
    InvoiceItem? existing,
    required String taxMode,
    required String docType,
  }) {
    final sheet = LineItemSheet(
      product: product,
      existing: existing,
      taxMode: taxMode,
      docType: docType,
    );

    if (Responsive.isCompact(context)) {
      return showModalBottomSheet<InvoiceItem>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (_) => sheet,
      );
    }

    return showDialog<InvoiceItem>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: sheet,
        ),
      ),
    );
  }

  @override
  State<LineItemSheet> createState() => _LineItemSheetState();
}

class _LineItemSheetState extends State<LineItemSheet> {
  final _formKey = GlobalKey<FormState>();
  bool _closing = false;

  late final _nameCtrl = TextEditingController(
    text: widget.existing?.productNameSnap ?? widget.product?.name ?? '',
  );
  late final _hsnCtrl = TextEditingController(
    text: widget.existing?.hsnSnap ?? widget.product?.hsnCode ?? '',
  );
  late final _unitCtrl = TextEditingController(
    text: widget.existing?.unitSnap ?? widget.product?.unit ?? '',
  );
  late final _qtyCtrl = TextEditingController(
    text: widget.existing != null ? AppFormat.qty3(widget.existing!.qty) : '',
  );
  late final _rateCtrl = TextEditingController(
    text: widget.existing != null
        ? AppFormat.plain2(widget.existing!.rate)
        : (widget.product != null && widget.product!.defaultRate > 0)
        ? AppFormat.plain2(widget.product!.defaultRate)
        : '',
  );
  late final _discCtrl = TextEditingController(
    text: widget.existing != null && widget.existing!.discountPct > 0
        ? AppFormat.plain2(widget.existing!.discountPct)
        : '0',
  );
  late final _gstCtrl = TextEditingController(
    text: _cleanGst(
      widget.existing?.gstPct ?? widget.product?.defaultGstPct ?? 18,
    ),
  );

  late final FocusNode _nameFocus = _makeFocus();
  late final FocusNode _hsnFocus = _makeFocus();
  late final FocusNode _unitFocus = _makeFocus();
  late final FocusNode _qtyFocus = _makeFocus(selectAllCtrl: _qtyCtrl);
  late final FocusNode _rateFocus = _makeFocus(selectAllCtrl: _rateCtrl);
  late final FocusNode _discFocus = _makeFocus(selectAllCtrl: _discCtrl);
  late final FocusNode _gstFocus = _makeFocus(selectAllCtrl: _gstCtrl);

  bool get _isBos => widget.docType == 'Bill of Supply';

  static String _cleanGst(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  List<FocusNode> get _orderedNodes => [
    _nameFocus,
    _hsnFocus,
    _unitFocus,
    _qtyFocus,
    _rateFocus,
    _discFocus,
    if (!_isBos) _gstFocus,
  ];

  FocusNode _makeFocus({TextEditingController? selectAllCtrl}) {
    final node = FocusNode(onKeyEvent: _handleFieldKey);
    if (selectAllCtrl != null) {
      node.addListener(() {
        if (node.hasFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && node.hasFocus) {
              selectAllCtrl.selection = TextSelection(
                baseOffset: 0,
                extentOffset: selectAllCtrl.text.length,
              );
            }
          });
        }
      });
    }
    return node;
  }

  KeyEventResult _handleFieldKey(FocusNode current, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final nodes = _orderedNodes;
    final idx = nodes.indexOf(current);

    if (key == LogicalKeyboardKey.escape) {
      _cancel();
      return KeyEventResult.handled;
    }

    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        HardwareKeyboard.instance.isControlPressed) {
      _confirm();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown) {
      if (idx >= 0 && idx < nodes.length - 1) {
        nodes[idx + 1].requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      if (idx > 0) {
        nodes[idx - 1].requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (idx >= 0 && idx < nodes.length - 1) {
        nodes[idx + 1].requestFocus();
      } else {
        _confirm();
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_nameCtrl.text.trim().isEmpty) {
        _nameFocus.requestFocus();
      } else {
        _qtyFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hsnCtrl.dispose();
    _unitCtrl.dispose();
    _qtyCtrl.dispose();
    _rateCtrl.dispose();
    _discCtrl.dispose();
    _gstCtrl.dispose();
    _nameFocus.dispose();
    _hsnFocus.dispose();
    _unitFocus.dispose();
    _qtyFocus.dispose();
    _rateFocus.dispose();
    _discFocus.dispose();
    _gstFocus.dispose();
    super.dispose();
  }

  void _cancel() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.pop(context);
  }

  InvoiceItem _buildPreview() {
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0;
    final disc = double.tryParse(_discCtrl.text.trim()) ?? 0;
    final gst = _isBos ? 0.0 : (double.tryParse(_gstCtrl.text.trim()) ?? 0.0);

    return InvoiceMath.computeItem(
      id: widget.existing?.id,
      invoiceId: widget.existing?.invoiceId,
      productId: widget.existing?.productId ?? widget.product?.id,
      srNo: widget.existing?.srNo ?? 1,
      productNameSnap: _nameCtrl.text.trim(),
      hsnSnap: AppFormat.nullIfBlank(_hsnCtrl.text),
      unitSnap: AppFormat.nullIfBlank(_unitCtrl.text)?.toUpperCase(),
      qty: qty,
      rate: rate,
      discountPct: disc,
      gstPct: gst,
      taxMode: widget.taxMode,
      docType: widget.docType,
    );
  }

  void _confirm() {
    if (_closing || !_formKey.currentState!.validate()) return;
    _closing = true;
    Navigator.pop(context, _buildPreview());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final preview = _buildPreview();
    final currentGst = double.tryParse(_gstCtrl.text.trim());

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.keyS,
          control: true,
          includeRepeats: false,
        ): _confirm,
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            _cancel,
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? 'Add Item' : 'Edit Item',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    onPressed: _cancel,
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: Form(
                key: _formKey,
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(16),
                  children: [
                    TextFormField(
                      controller: _nameCtrl,
                      focusNode: _nameFocus,
                      inputFormatters: [UpperCaseTextFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Product Name',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _hsnCtrl,
                            focusNode: _hsnFocus,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'HSN / SAC',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _unitCtrl,
                            focusNode: _unitFocus,
                            inputFormatters: [UpperCaseTextFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Unit',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _qtyCtrl,
                            focusNode: _qtyFocus,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,3}'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Quantity',
                            ),
                            validator: (v) {
                              final n = double.tryParse((v ?? '').trim()) ?? 0;
                              return n <= 0 ? 'Required' : null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _rateCtrl,
                            focusNode: _rateFocus,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,2}'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Rate',
                              prefixText: '₹ ',
                            ),
                            validator: (v) {
                              final n = double.tryParse((v ?? '').trim());
                              return (n == null || n < 0) ? 'Invalid' : null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _discCtrl,
                            focusNode: _discFocus,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,2}'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Discount %',
                              suffixText: '%',
                            ),
                            validator: (v) {
                              final n = double.tryParse((v ?? '').trim()) ?? 0;
                              return (n < 0 || n > 100) ? '0–100' : null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _gstCtrl,
                            focusNode: _gstFocus,
                            enabled: !_isBos,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,2}'),
                              ),
                            ],
                            decoration: InputDecoration(
                              labelText: _isBos ? 'GST' : 'GST %',
                              suffixText: _isBos ? null : '%',
                            ),
                            validator: _isBos
                                ? null
                                : (v) {
                                    final t = (v ?? '').trim();
                                    if (t.isEmpty) return '0–100';
                                    final n = double.tryParse(t);
                                    if (n == null || n < 0 || n > 100) {
                                      return '0–100';
                                    }
                                    return null;
                                  },
                          ),
                        ),
                      ],
                    ),
                    if (!_isBos) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [0, 5, 12, 18, 28].map((r) {
                          return ChoiceChip(
                            label: Text('$r%'),
                            selected: currentGst == r.toDouble(),
                            onSelected: (_) =>
                                setState(() => _gstCtrl.text = '$r'),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Column(
                        children: [
                          _previewRow(
                            context,
                            'Amount',
                            AppFormat.amount(preview.lineAmount),
                          ),
                          if (preview.discountAmount > 0)
                            _previewRow(
                              context,
                              'Discount',
                              '- ${AppFormat.amount(preview.discountAmount)}',
                            ),
                          _previewRow(
                            context,
                            'Taxable',
                            AppFormat.amount(preview.taxableAmount),
                          ),
                          if (!_isBos)
                            if (widget.taxMode == 'cgst_sgst') ...[
                              _previewRow(
                                context,
                                'CGST (${(preview.gstPct / 2).toStringAsFixed(1)}%)',
                                AppFormat.amount(
                                  InvoiceMath.round2(preview.taxAmount / 2),
                                ),
                              ),
                              _previewRow(
                                context,
                                'SGST (${(preview.gstPct / 2).toStringAsFixed(1)}%)',
                                AppFormat.amount(
                                  InvoiceMath.round2(preview.taxAmount / 2),
                                ),
                              ),
                            ] else
                              _previewRow(
                                context,
                                'IGST (${preview.gstPct.toStringAsFixed(1)}%)',
                                AppFormat.amount(preview.taxAmount),
                              ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 6),
                            child: Divider(height: 1),
                          ),
                          _previewRow(
                            context,
                            'Line Total',
                            AppFormat.rupee(
                              preview.taxableAmount + preview.taxAmount,
                            ),
                            bold: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  if (!Responsive.isCompact(context))
                    Expanded(
                      child: Text(
                        '↑↓ Move   Enter Next/Add   Esc Cancel',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  TextButton(onPressed: _cancel, child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _confirm,
                    child: Text(widget.existing == null ? 'Add' : 'Update'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _previewRow(
    BuildContext context,
    String label,
    String value, {
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 13 : 12,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: AppTheme.moneyStyle(
              context,
              bold: bold,
              fontSize: bold ? 13.5 : 12,
              color: bold ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
        ],
      ),
    );
  }
}
