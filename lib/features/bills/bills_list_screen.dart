import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';
import '../../models/invoice.dart';
import '../printing/print_export_screen.dart';
import 'bill_pickers.dart';
import 'bill_repository.dart';
import 'invoice_form_screen.dart';

class BillsListScreen extends StatefulWidget {
  final Company company;
  final FinancialYear fy;
  final String invoiceType; // 'sale' | 'purchase'

  const BillsListScreen({
    super.key,
    required this.company,
    required this.fy,
    required this.invoiceType,
  });

  @override
  State<BillsListScreen> createState() => _BillsListScreenState();
}

class _BillsListScreenState extends State<BillsListScreen> {
  static const double _desktopRowHeight = 46;

  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  late final FocusNode _searchFocus = FocusNode(onKeyEvent: _handleSearchKey);

  late DateTime _fromDate = widget.fy.startDate;
  late DateTime _toDate = widget.fy.endDate;
  bool _includeCancelled = true;
  bool _selectMode = false;

  bool _loading = true;
  String? _error;
  List<Invoice> _invoices = [];
  final Set<String> _selectedIds = {};
  int _activeIndex = 0;

  bool get _isSale => widget.invoiceType == 'sale';
  String get _title => _isSale ? 'Sales' : 'Purchase';

  static int _compareAscending(Invoice a, Invoice b) {
    final byDate = a.invoiceDate.compareTo(b.invoiceDate);
    if (byDate != 0) return byDate;
    final aSeq = a.salesSeq ?? 1 << 30;
    final bSeq = b.salesSeq ?? 1 << 30;
    if (aSeq != bSeq) return aSeq.compareTo(bSeq);
    final byNo = a.invoiceNo.compareTo(b.invoiceNo);
    if (byNo != 0) return byNo;
    return a.id.compareTo(b.id);
  }

  static String _ddMmYyyy(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final yyyy = d.year.toString().padLeft(4, '0');
    return '$dd/$mm/$yyyy';
  }

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !Responsive.isCompact(context)) {
        _searchFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await BillsRepository.fetchInvoices(
        companyId: widget.company.id,
        fyId: widget.fy.id,
        invoiceType: widget.invoiceType,
        fromDate: _fromDate,
        toDate: _toDate,
        includeCancelled: _includeCancelled,
      );
      list.sort(_compareAscending);
      if (!mounted) return;
      setState(() {
        _invoices = list;
        _selectedIds.removeWhere((id) => !list.any((i) => i.id == id));
        if (_selectedIds.isEmpty) _selectMode = false;
        _activeIndex = 0;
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

  List<Invoice> get _filtered {
    final q = _searchCtrl.text;
    if (q.trim().isEmpty) return _invoices;

    final matched = _invoices
        .where(
          (i) => smartSearchMatch([
            i.partyNameSnap,
            i.invoiceNo,
            i.partyCitySnap,
          ], q),
        )
        .toList();

    matched.sort((a, b) {
      final sa = smartSearchScore([
        a.partyNameSnap,
        a.invoiceNo,
        a.partyCitySnap,
      ], q);
      final sb = smartSearchScore([
        b.partyNameSnap,
        b.invoiceNo,
        b.partyCitySnap,
      ], q);
      if (sa != sb) return sa.compareTo(sb);
      return _compareAscending(a, b);
    });
    return matched;
  }

  void _scrollToActive() {
    if (!_scrollCtrl.hasClients || Responsive.isCompact(context)) return;
    final pos = _scrollCtrl.position;
    final top = _activeIndex * _desktopRowHeight;
    final bottom = top + _desktopRowHeight;
    if (top < pos.pixels) {
      _scrollCtrl.jumpTo(top.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _scrollCtrl.jumpTo(
        (bottom - pos.viewportDimension).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        ),
      );
    }
  }

  KeyEventResult _handleSearchKey(FocusNode node, KeyEvent event) {
    final isDownOrRepeat = event is KeyDownEvent || event is KeyRepeatEvent;
    if (!isDownOrRepeat) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final items = _filtered;

    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      if (_searchCtrl.text.isNotEmpty) {
        _searchCtrl.clear();
        setState(() => _activeIndex = 0);
        return KeyEventResult.handled;
      }
      if (_selectedIds.isNotEmpty || _selectMode) {
        setState(() {
          _selectedIds.clear();
          _selectMode = false;
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (items.isEmpty) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _activeIndex = (_activeIndex + 1).clamp(0, items.length - 1);
      });
      _scrollToActive();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _activeIndex = (_activeIndex - 1).clamp(0, items.length - 1);
      });
      _scrollToActive();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      setState(() {
        _activeIndex = (_activeIndex + 8).clamp(0, items.length - 1);
      });
      _scrollToActive();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      setState(() {
        _activeIndex = (_activeIndex - 8).clamp(0, items.length - 1);
      });
      _scrollToActive();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space &&
        HardwareKeyboard.instance.isControlPressed &&
        event is KeyDownEvent) {
      final inv = items[_activeIndex.clamp(0, items.length - 1)];
      setState(() {
        _selectMode = true;
        if (!_selectedIds.add(inv.id)) _selectedIds.remove(inv.id);
      });
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        event is KeyDownEvent) {
      final inv = items[_activeIndex.clamp(0, items.length - 1)];
      _openForm(existing: inv);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  double _sumActive(Iterable<Invoice> list) => InvoiceMath.round2(
    list
        .where((i) => !i.isCancelled)
        .fold<double>(0, (sum, i) => sum + i.grandTotal),
  );

  Future<void> _pickDateRange() async {
    final picked = await showDialog<DateTimeRange>(
      context: context,
      builder: (_) => _DdMmYyyyRangeDialog(
        initialStart: _fromDate,
        initialEnd: _toDate,
        fyStart: widget.fy.startDate,
        fyEnd: widget.fy.endDate,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _fromDate = picked.start;
      _toDate = picked.end;
    });
    await _load();
  }

  Future<void> _resetDates() async {
    setState(() {
      _fromDate = widget.fy.startDate;
      _toDate = widget.fy.endDate;
    });
    await _load();
  }

  Future<void> _openForm({Invoice? existing}) async {
    final res = await Navigator.of(context).push<InvoiceSaveResult>(
      MaterialPageRoute(
        builder: (_) => InvoiceFormScreen(
          company: widget.company,
          fy: widget.fy,
          invoiceType: widget.invoiceType,
          existing: existing,
        ),
      ),
    );
    if (!mounted) return;

    if (res != null) {
      await _load();
      if (!mounted) return;
      if (res.printRequested) {
        await _printBills([res.invoice]);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved ${res.invoice.invoiceNo}')),
        );
      }
    }

    if (!mounted) return;
    if (!Responsive.isCompact(context)) {
      _searchFocus.requestFocus();
    }
  }

  Future<void> _printBills(List<Invoice> bills) async {
    if (bills.isEmpty || !mounted) return;
    for (final bill in bills) {
      if (!mounted) return;
      await openInvoiceExport(
        context: context,
        company: widget.company,
        fy: widget.fy,
        invoice: bill,
      );
    }
    if (mounted && !Responsive.isCompact(context)) {
      _searchFocus.requestFocus();
    }
  }

  void _printSelectedOrActive(List<Invoice> items) {
    final selected = items.where((i) => _selectedIds.contains(i.id)).toList();
    if (selected.isNotEmpty) {
      _printBills(selected);
    } else if (items.isNotEmpty) {
      _printBills([items[_activeIndex.clamp(0, items.length - 1)]]);
    }
  }

  Future<void> _toggleCancel(Invoice invoice) async {
    final cancelling = !invoice.isCancelled;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          cancelling
              ? 'Cancel ${invoice.invoiceNo}?'
              : 'Restore ${invoice.invoiceNo}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(cancelling ? 'Cancel Bill' : 'Restore'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await BillsRepository.setCancelled(invoice.id, cancelling);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  Future<void> _cancelSelected(List<Invoice> selected) async {
    if (selected.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel ${selected.length} selected bills?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Bills'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      for (final inv in selected) {
        if (!inv.isCancelled) {
          await BillsRepository.setCancelled(inv.id, true);
        }
      }
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _selectMode = false;
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  Future<void> _deleteInvoice(Invoice invoice) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${invoice.invoiceNo}?'),
        content: Text(invoice.partyNameSnap),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      await BillsRepository.deleteInvoice(invoice.id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Deleted ${invoice.invoiceNo}')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  Future<void> _deleteSelected(List<Invoice> selected) async {
    if (selected.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${selected.length} selected bills?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    try {
      for (final inv in selected) {
        await BillsRepository.deleteInvoice(inv.id);
      }
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _selectMode = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted ${selected.length} bills')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  void _toggleSelectMode() {
    setState(() {
      if (_selectMode) {
        _selectMode = false;
        _selectedIds.clear();
      } else {
        _selectMode = true;
      }
    });
  }

  void _toggleSelectAll(List<Invoice> visible) {
    setState(() {
      _selectMode = true;
      final allSelected =
          visible.isNotEmpty &&
          visible.every((i) => _selectedIds.contains(i.id));
      if (allSelected) {
        for (final i in visible) {
          _selectedIds.remove(i.id);
        }
      } else {
        for (final i in visible) {
          _selectedIds.add(i.id);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = Responsive.isCompact(context);
    final scheme = Theme.of(context).colorScheme;
    final items = _filtered;
    final activeIdx = items.isEmpty
        ? 0
        : _activeIndex.clamp(0, items.length - 1);
    final activeBill = items.isEmpty ? null : items[activeIdx];
    final total = _sumActive(items);
    final selectedBills = items
        .where((i) => _selectedIds.contains(i.id))
        .toList();
    final showCheckboxes = _selectMode || _selectedIds.isNotEmpty;
    final isCustomRange =
        _fromDate != widget.fy.startDate || _toDate != widget.fy.endDate;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.keyN,
          control: true,
          includeRepeats: false,
        ): () =>
            _openForm(),
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          control: true,
          includeRepeats: false,
        ): () {
          _searchFocus.requestFocus();
          _searchCtrl.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _searchCtrl.text.length,
          );
        },
        const SingleActivator(
          LogicalKeyboardKey.keyP,
          control: true,
          includeRepeats: false,
        ): () =>
            _printSelectedOrActive(items),
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: isCompact && !showCheckboxes
            ? FloatingActionButton.extended(
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add),
                label: Text(_isSale ? 'New Sale' : 'New Purchase'),
              )
            : null,
        body: Column(
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  isCompact ? 12 : 18,
                  isCompact ? 12 : 18,
                  isCompact ? 12 : 18,
                  isCompact ? 0 : 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _title,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                '${items.length} bills · ${AppFormat.rupee(total)}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh',
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                        ),
                        if (!isCompact) ...[
                          const SizedBox(width: 6),
                          FilledButton.icon(
                            onPressed: () => _openForm(),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(_isSale ? 'New Sale' : 'New Purchase'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: isCompact ? double.infinity : 270,
                          child: TextField(
                            controller: _searchCtrl,
                            focusNode: _searchFocus,
                            onChanged: (_) => setState(() => _activeIndex = 0),
                            decoration: InputDecoration(
                              hintText: 'Search bills',
                              prefixIcon: const Icon(Icons.search, size: 20),
                              suffixIcon: _searchCtrl.text.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _activeIndex = 0);
                                        if (!isCompact) {
                                          _searchFocus.requestFocus();
                                        }
                                      },
                                    ),
                            ),
                          ),
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.date_range, size: 16),
                          label: Text(
                            '${_ddMmYyyy(_fromDate)} – ${_ddMmYyyy(_toDate)}',
                          ),
                          onPressed: _pickDateRange,
                        ),
                        if (isCustomRange)
                          TextButton(
                            onPressed: _resetDates,
                            child: const Text('Full FY'),
                          ),
                        FilterChip(
                          label: const Text('Cancelled'),
                          selected: _includeCancelled,
                          onSelected: (v) {
                            setState(() => _includeCancelled = v);
                            _load();
                          },
                        ),
                        if (items.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: _toggleSelectMode,
                            icon: Icon(
                              showCheckboxes
                                  ? Icons.check_box
                                  : Icons.check_box_outline_blank,
                              size: 17,
                            ),
                            label: Text(showCheckboxes ? 'Done' : 'Select'),
                          ),
                        if (showCheckboxes && items.isNotEmpty)
                          TextButton(
                            onPressed: () => _toggleSelectAll(items),
                            child: Text(
                              items.every((i) => _selectedIds.contains(i.id))
                                  ? 'Clear All'
                                  : 'Select All',
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _error != null
                          ? Center(
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SelectableText(_error!),
                                      const SizedBox(height: 12),
                                      FilledButton(
                                        onPressed: _load,
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : items.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _invoices.isEmpty
                                        ? 'No bills yet'
                                        : 'No matching bills',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  if (_invoices.isEmpty) ...[
                                    const SizedBox(height: 12),
                                    FilledButton.icon(
                                      onPressed: () => _openForm(),
                                      icon: const Icon(Icons.add, size: 18),
                                      label: Text(
                                        _isSale ? 'New Sale' : 'New Purchase',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          : isCompact
                          ? _buildMobileList(items, showCheckboxes)
                          : _buildDesktopList(items, activeIdx, showCheckboxes),
                    ),
                    if (!isCompact) ...[
                      const SizedBox(height: 10),
                      _buildActionsFooter(
                        context: context,
                        activeBill: activeBill,
                        selectedBills: selectedBills,
                      ),
                      const SizedBox(height: 7),
                      const Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          _KeyHint(keys: '↑↓', label: 'Move'),
                          _KeyHint(keys: 'Enter', label: 'Edit'),
                          _KeyHint(keys: 'Ctrl+Space', label: 'Select'),
                          _KeyHint(keys: 'Ctrl+N', label: 'New'),
                          _KeyHint(keys: 'Ctrl+F', label: 'Search'),
                          _KeyHint(keys: 'Ctrl+P', label: 'Print'),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (isCompact && showCheckboxes)
              _buildMobileSelectionBar(
                context: context,
                selectedBills: selectedBills,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileSelectionBar({
    required BuildContext context,
    required List<Invoice> selectedBills,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasSelection = selectedBills.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainer : scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
            blurRadius: 14,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    constraints: const BoxConstraints(minWidth: 28),
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: hasSelection
                          ? scheme.primary
                          : scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${selectedBills.length}',
                      style: TextStyle(
                        color: hasSelection
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          hasSelection
                              ? '${selectedBills.length} bill${selectedBills.length == 1 ? '' : 's'} selected'
                              : 'Tap bills to select',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (hasSelection)
                          Text(
                            'Active total · ${AppFormat.rupee(_sumActive(selectedBills))}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.moneyStyle(
                              context,
                              bold: true,
                              fontSize: 11.5,
                              color: scheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => setState(() {
                      _selectedIds.clear();
                      _selectMode = false;
                    }),
                    child: Text(hasSelection ? 'Clear' : 'Done'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _FooterActionButton(
                      label: 'Print',
                      icon: Icons.print_rounded,
                      compact: true,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2563EB), Color(0xFF1E40AF)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      foregroundColor: Colors.white,
                      shadowColor: const Color(0xFF2563EB),
                      onTap: hasSelection
                          ? () => _printBills(selectedBills)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _FooterActionButton(
                      label: 'Cancel',
                      icon: Icons.block_rounded,
                      compact: true,
                      backgroundColor: isDark
                          ? const Color(0xFF451A03).withValues(alpha: 0.7)
                          : const Color(0xFFFFFBEB),
                      foregroundColor: isDark
                          ? const Color(0xFFFCD34D)
                          : const Color(0xFFB45309),
                      borderColor: const Color(0xFFD97706)
                          .withValues(alpha: 0.4),
                      onTap: hasSelection
                          ? () => _cancelSelected(selectedBills)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _FooterActionButton(
                      label: 'Delete',
                      icon: Icons.delete_outline_rounded,
                      compact: true,
                      backgroundColor: isDark
                          ? const Color(0xFF450A0A).withValues(alpha: 0.75)
                          : const Color(0xFFFEF2F2),
                      foregroundColor: isDark
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFDC2626),
                      borderColor: const Color(0xFFEF4444)
                          .withValues(alpha: 0.4),
                      onTap: hasSelection
                          ? () => _deleteSelected(selectedBills)
                          : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionsFooter({
    required BuildContext context,
    required Invoice? activeBill,
    required List<Invoice> selectedBills,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasSelection = selectedBills.isNotEmpty;
    final isCancelled = activeBill?.isCancelled == true;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainer : scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          if (hasSelection) ...[
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${selectedBills.length}',
                style: TextStyle(
                  color: scheme.onPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${selectedBills.length} bill${selectedBills.length == 1 ? '' : 's'} selected',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  Text(
                    'Active total · ${AppFormat.rupee(_sumActive(selectedBills))}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.moneyStyle(
                      context,
                      bold: true,
                      fontSize: 12,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _FooterActionButton(
              label: 'Print',
              icon: Icons.print_rounded,
              gradient: const LinearGradient(
                colors: [Color(0xFF2563EB), Color(0xFF1E40AF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              foregroundColor: Colors.white,
              shadowColor: const Color(0xFF2563EB),
              onTap: () => _printBills(selectedBills),
            ),
            const SizedBox(width: 8),
            _FooterActionButton(
              label: 'Cancel',
              icon: Icons.block_rounded,
              backgroundColor: isDark
                  ? const Color(0xFF451A03).withValues(alpha: 0.7)
                  : const Color(0xFFFFFBEB),
              foregroundColor: isDark
                  ? const Color(0xFFFCD34D)
                  : const Color(0xFFB45309),
              borderColor: const Color(0xFFD97706).withValues(alpha: 0.4),
              onTap: () => _cancelSelected(selectedBills),
            ),
            const SizedBox(width: 8),
            _FooterActionButton(
              label: 'Delete',
              icon: Icons.delete_outline_rounded,
              backgroundColor: isDark
                  ? const Color(0xFF450A0A).withValues(alpha: 0.75)
                  : const Color(0xFFFEF2F2),
              foregroundColor: isDark
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFDC2626),
              borderColor: const Color(0xFFEF4444).withValues(alpha: 0.4),
              onTap: () => _deleteSelected(selectedBills),
            ),
            const SizedBox(width: 8),
            _FooterActionButton(
              label: 'Clear',
              icon: Icons.close_rounded,
              backgroundColor: Colors.transparent,
              foregroundColor: scheme.onSurfaceVariant,
              borderColor: scheme.outlineVariant,
              onTap: () => setState(() {
                _selectedIds.clear();
                _selectMode = false;
              }),
            ),
          ] else ...[
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isCancelled
                    ? (isDark
                          ? const Color(0xFF450A0A)
                          : const Color(0xFFFEF2F2))
                    : scheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                activeBill == null
                    ? Icons.receipt_long_outlined
                    : isCancelled
                    ? Icons.block_rounded
                    : Icons.receipt_long_rounded,
                size: 19,
                color: isCancelled
                    ? (isDark
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFFDC2626))
                    : scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: activeBill == null
                  ? Text(
                      'No bill selected',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                activeBill.invoiceNo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13.5,
                                  decoration: isCancelled
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            if (isCancelled) ...[
                              const SizedBox(width: 7),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF450A0A)
                                      : const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'CANCELLED',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.3,
                                    color: isDark
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFB91C1C),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            Text(
                              '·  ${AppFormat.rupee(activeBill.grandTotal)}',
                              style: AppTheme.moneyStyle(
                                context,
                                bold: true,
                                fontSize: 12.5,
                                color: isCancelled
                                    ? scheme.onSurfaceVariant
                                    : scheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          [
                            activeBill.partyNameSnap,
                            _ddMmYyyy(activeBill.invoiceDate),
                            if ((activeBill.partyCitySnap ?? '').isNotEmpty)
                              activeBill.partyCitySnap!,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 12),
            _FooterActionButton(
              label: 'Edit',
              icon: Icons.edit_rounded,
              backgroundColor: isDark
                  ? const Color(0xFF27272A)
                  : scheme.surfaceContainerHigh,
              foregroundColor: scheme.onSurface,
              borderColor: scheme.outlineVariant,
              onTap: activeBill == null
                  ? null
                  : () => _openForm(existing: activeBill),
            ),
            const SizedBox(width: 8),
            _FooterActionButton(
              label: 'Print',
              icon: Icons.print_rounded,
              gradient: const LinearGradient(
                colors: [Color(0xFF2563EB), Color(0xFF1E40AF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              foregroundColor: Colors.white,
              shadowColor: const Color(0xFF2563EB),
              onTap: activeBill == null
                  ? null
                  : () => _printBills([activeBill]),
            ),
            const SizedBox(width: 8),
            _FooterActionButton(
              label: isCancelled ? 'Restore' : 'Cancel',
              icon: isCancelled ? Icons.restore_rounded : Icons.block_rounded,
              backgroundColor: isCancelled
                  ? (isDark
                        ? const Color(0xFF052E16).withValues(alpha: 0.75)
                        : const Color(0xFFECFDF5))
                  : (isDark
                        ? const Color(0xFF451A03).withValues(alpha: 0.7)
                        : const Color(0xFFFFFBEB)),
              foregroundColor: isCancelled
                  ? (isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D))
                  : (isDark
                        ? const Color(0xFFFCD34D)
                        : const Color(0xFFB45309)),
              borderColor:
                  (isCancelled
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFD97706))
                      .withValues(alpha: 0.42),
              onTap: activeBill == null
                  ? null
                  : () => _toggleCancel(activeBill),
            ),
            const SizedBox(width: 8),
            _FooterActionButton(
              label: 'Delete',
              icon: Icons.delete_outline_rounded,
              backgroundColor: isDark
                  ? const Color(0xFF450A0A).withValues(alpha: 0.75)
                  : const Color(0xFFFEF2F2),
              foregroundColor: isDark
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFDC2626),
              borderColor: const Color(0xFFEF4444).withValues(alpha: 0.4),
              onTap: activeBill == null
                  ? null
                  : () => _deleteInvoice(activeBill),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileList(List<Invoice> items, bool showCheckboxes) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return ListView.separated(
      padding: EdgeInsets.only(
        bottom: showCheckboxes ? 12 : (84 + bottomInset),
      ),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final inv = items[idx];
        final selected = _selectedIds.contains(inv.id);

        return Card(
          child: InkWell(
            onTap: () {
              if (showCheckboxes) {
                setState(() {
                  if (!_selectedIds.add(inv.id)) _selectedIds.remove(inv.id);
                });
              } else {
                _openForm(existing: inv);
              }
            },
            onLongPress: () {
              setState(() {
                _selectMode = true;
                _selectedIds.add(inv.id);
              });
            },
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                showCheckboxes ? 6 : 12,
                10,
                showCheckboxes ? 12 : 4,
                10,
              ),
              child: Row(
                children: [
                  if (showCheckboxes) ...[
                    Checkbox(
                      visualDensity: VisualDensity.compact,
                      value: selected,
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _selectedIds.add(inv.id);
                        } else {
                          _selectedIds.remove(inv.id);
                        }
                      }),
                    ),
                    const SizedBox(width: 2),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                inv.invoiceNo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  decoration: inv.isCancelled
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              AppFormat.rupee(inv.grandTotal),
                              style: AppTheme.moneyStyle(
                                context,
                                bold: true,
                                fontSize: 14,
                                color: inv.isCancelled
                                    ? scheme.onSurfaceVariant
                                    : scheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          inv.partyNameSnap,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                [
                                  _ddMmYyyy(inv.invoiceDate),
                                  if ((inv.partyCitySnap ?? '').isNotEmpty)
                                    inv.partyCitySnap!,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (inv.isCancelled)
                              Text(
                                'CANCELLED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: scheme.error,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!showCheckboxes)
                    PopupMenuButton<String>(
                      tooltip: 'Bill actions',
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                      onSelected: (action) {
                        switch (action) {
                          case 'edit':
                            _openForm(existing: inv);
                            break;
                          case 'print':
                            _printBills([inv]);
                            break;
                          case 'toggle_cancel':
                            _toggleCancel(inv);
                            break;
                          case 'delete':
                            _deleteInvoice(inv);
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(Icons.edit_rounded, size: 18),
                              SizedBox(width: 10),
                              Text('Edit'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'print',
                          child: Row(
                            children: [
                              Icon(
                                Icons.print_rounded,
                                size: 18,
                                color: Color(0xFF2563EB),
                              ),
                              SizedBox(width: 10),
                              Text('Print / Share'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'toggle_cancel',
                          child: Row(
                            children: [
                              Icon(
                                inv.isCancelled
                                    ? Icons.restore_rounded
                                    : Icons.block_rounded,
                                size: 18,
                                color: inv.isCancelled
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFD97706),
                              ),
                              const SizedBox(width: 10),
                              Text(inv.isCancelled ? 'Restore' : 'Cancel Bill'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: scheme.error,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Delete',
                                style: TextStyle(color: scheme.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDesktopList(
    List<Invoice> items,
    int activeIdx,
    bool showCheckboxes,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final allSelected =
        items.isNotEmpty && items.every((i) => _selectedIds.contains(i.id));

    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (_, constraints) {
          final width = constraints.maxWidth < 780
              ? 780.0
              : constraints.maxWidth;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  Container(
                    color: scheme.surfaceContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        if (showCheckboxes)
                          SizedBox(
                            width: 40,
                            child: Checkbox(
                              value: allSelected,
                              onChanged: (_) => _toggleSelectAll(items),
                            ),
                          ),
                        const SizedBox(
                          width: 104,
                          child: Text('Date', style: _headerStyle),
                        ),
                        const SizedBox(
                          width: 68,
                          child: Text('Mode', style: _headerStyle),
                        ),
                        const SizedBox(
                          width: 152,
                          child: Text('Bill No.', style: _headerStyle),
                        ),
                        const SizedBox(
                          width: 114,
                          child: Text('Type', style: _headerStyle),
                        ),
                        const Expanded(
                          flex: 3,
                          child: Text('Party', style: _headerStyle),
                        ),
                        const Expanded(
                          flex: 2,
                          child: Text('City', style: _headerStyle),
                        ),
                        const SizedBox(
                          width: 124,
                          child: Text(
                            'Amount',
                            textAlign: TextAlign.right,
                            style: _headerStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      itemExtent: _desktopRowHeight,
                      itemCount: items.length,
                      itemBuilder: (_, idx) {
                        final inv = items[idx];
                        final selected = _selectedIds.contains(inv.id);
                        final active = idx == activeIdx;
                        final muted = inv.isCancelled
                            ? scheme.onSurfaceVariant
                            : null;
                        final accentText = active && !inv.isCancelled
                            ? scheme.primary
                            : muted;

                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onHover: (_) {
                            if (_activeIndex != idx) {
                              setState(() => _activeIndex = idx);
                            }
                          },
                          child: GestureDetector(
                            onTap: () {
                              setState(() => _activeIndex = idx);
                              if (showCheckboxes) {
                                setState(() {
                                  if (!_selectedIds.add(inv.id)) {
                                    _selectedIds.remove(inv.id);
                                  }
                                });
                              } else {
                                _openForm(existing: inv);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? scheme.primary.withValues(alpha: 0.16)
                                    : selected
                                    ? scheme.primary.withValues(alpha: 0.09)
                                    : null,
                                border: Border(
                                  left: BorderSide(
                                    width: active ? 4 : (selected ? 3 : 0),
                                    color: active
                                        ? scheme.primary
                                        : selected
                                        ? scheme.primary.withValues(alpha: 0.65)
                                        : Colors.transparent,
                                  ),
                                  top: active
                                      ? BorderSide(
                                          color: scheme.primary.withValues(
                                            alpha: 0.35,
                                          ),
                                        )
                                      : BorderSide.none,
                                  bottom: BorderSide(
                                    width: active ? 1.2 : 1,
                                    color: active
                                        ? scheme.primary.withValues(alpha: 0.45)
                                        : scheme.outlineVariant.withValues(
                                            alpha: 0.55,
                                          ),
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  if (showCheckboxes)
                                    SizedBox(
                                      width: 40,
                                      child: Checkbox(
                                        value: selected,
                                        onChanged: (v) => setState(() {
                                          if (v == true) {
                                            _selectedIds.add(inv.id);
                                          } else {
                                            _selectedIds.remove(inv.id);
                                          }
                                        }),
                                      ),
                                    ),
                                  SizedBox(
                                    width: 104,
                                    child: Text(
                                      _ddMmYyyy(inv.invoiceDate),
                                      style: TextStyle(color: muted),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 68,
                                    child: Text(
                                      inv.paymentMode == 'cash'
                                          ? 'Cash'
                                          : 'Debit',
                                      style: TextStyle(color: muted),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 152,
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            inv.invoiceNo,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: accentText,
                                              decoration: inv.isCancelled
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                            ),
                                          ),
                                        ),
                                        if (inv.isCancelled) ...[
                                          const SizedBox(width: 4),
                                          Text(
                                            'C',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                              color: scheme.error,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  SizedBox(
                                    width: 114,
                                    child: Text(
                                      inv.docType,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: muted),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      inv.partyNameSnap,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      inv.partyCitySnap ?? '',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: muted),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 124,
                                    child: Text(
                                      AppFormat.amount(inv.grandTotal),
                                      textAlign: TextAlign.right,
                                      style: AppTheme.moneyStyle(
                                        context,
                                        bold: !inv.isCancelled,
                                        color: accentText,
                                      ),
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
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static const _headerStyle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w700,
  );
}

class _FooterActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final Color foregroundColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? shadowColor;
  final Gradient? gradient;
  final bool compact;

  const _FooterActionButton({
    required this.label,
    required this.icon,
    required this.foregroundColor,
    required this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.shadowColor,
    this.gradient,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final radius = BorderRadius.circular(10);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        height: compact ? 42 : 38,
        decoration: BoxDecoration(
          color: gradient == null ? backgroundColor : null,
          gradient: gradient,
          borderRadius: radius,
          border: borderColor != null
              ? Border.all(color: borderColor!, width: 1.1)
              : null,
          boxShadow: enabled && shadowColor != null
              ? [
                  BoxShadow(
                    color: shadowColor!.withValues(alpha: 0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 14),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 17, color: foregroundColor),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: foregroundColor,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyHint extends StatelessWidget {
  final String keys;
  final String label;

  const _KeyHint({required this.keys, required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.85),
            ),
          ),
          child: Text(
            keys,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _DdMmYyyyRangeDialog extends StatefulWidget {
  final DateTime initialStart;
  final DateTime initialEnd;
  final DateTime fyStart;
  final DateTime fyEnd;

  const _DdMmYyyyRangeDialog({
    required this.initialStart,
    required this.initialEnd,
    required this.fyStart,
    required this.fyEnd,
  });

  @override
  State<_DdMmYyyyRangeDialog> createState() => _DdMmYyyyRangeDialogState();
}

class _DdMmYyyyRangeDialogState extends State<_DdMmYyyyRangeDialog> {
  late final TextEditingController _startCtrl = TextEditingController(
    text: _BillsListScreenState._ddMmYyyy(widget.initialStart),
  );
  late final TextEditingController _endCtrl = TextEditingController(
    text: _BillsListScreenState._ddMmYyyy(widget.initialEnd),
  );
  String? _error;

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    super.dispose();
  }

  DateTime? _parseDdMmYyyy(String raw) {
    final parts = raw.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    if (year < 2015 || year > 2040 || month < 1 || month > 12) return null;
    final candidate = DateTime(year, month, day);
    if (candidate.year != year ||
        candidate.month != month ||
        candidate.day != day) {
      return null;
    }
    return candidate;
  }

  void _applyRange(DateTime start, DateTime end) {
    _startCtrl.text = _BillsListScreenState._ddMmYyyy(start);
    _endCtrl.text = _BillsListScreenState._ddMmYyyy(end);
    setState(() => _error = null);
  }

  void _submit() {
    final start = _parseDdMmYyyy(_startCtrl.text);
    final end = _parseDdMmYyyy(_endCtrl.text);
    if (start == null || end == null) {
      setState(() => _error = 'Enter valid dates in dd/mm/yyyy format.');
      return;
    }
    if (end.isBefore(start)) {
      setState(() => _error = 'End date must be on or after start date.');
      return;
    }
    Navigator.pop(context, DateTimeRange(start: start, end: end));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    final isNarrow = MediaQuery.sizeOf(context).width < 420;

    final fromField = TextField(
      controller: _startCtrl,
      autofocus: !isNarrow,
      keyboardType: TextInputType.datetime,
      decoration: const InputDecoration(
        labelText: 'From',
        hintText: 'dd/mm/yyyy',
      ),
      onSubmitted: (_) => _submit(),
    );

    final toField = TextField(
      controller: _endCtrl,
      keyboardType: TextInputType.datetime,
      decoration: const InputDecoration(
        labelText: 'To',
        hintText: 'dd/mm/yyyy',
      ),
      onSubmitted: (_) => _submit(),
    );

    return AlertDialog(
      title: const Text('Select Date Range (dd/mm/yyyy)'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isNarrow) ...[
                fromField,
                const SizedBox(height: 10),
                toField,
              ] else
                Row(
                  children: [
                    Expanded(child: fromField),
                    const SizedBox(width: 10),
                    Expanded(child: toField),
                  ],
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('Full FY'),
                    onPressed: () => _applyRange(widget.fyStart, widget.fyEnd),
                  ),
                  ActionChip(
                    label: const Text('This Month'),
                    onPressed: () => _applyRange(monthStart, monthEnd),
                  ),
                  ActionChip(
                    label: const Text('Today'),
                    onPressed: () {
                      final today = DateTime(now.year, now.month, now.day);
                      _applyRange(today, today);
                    },
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Apply')),
      ],
    );
  }
}
