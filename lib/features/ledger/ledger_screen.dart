import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';
import '../../models/party.dart';
import '../printing/print_export_screen.dart';
import 'ledger_repository.dart';

class LedgerScreen extends StatefulWidget {
  final Company company;
  final FinancialYear fy;
  final Party? initialParty;

  const LedgerScreen({
    super.key,
    required this.company,
    required this.fy,
    this.initialParty,
  });

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  static const double _rowHeight = 44;

  final _entryFilterCtrl = TextEditingController();
  final _screenFocusNode = FocusNode(debugLabel: 'ledger_screen');
  final _filterFocusNode = FocusNode(debugLabel: 'ledger_filter');
  final _scrollCtrl = ScrollController();

  List<Party> _parties = [];
  Party? _selectedParty;
  LedgerSummary? _summary;

  late DateTime _fromDate = widget.fy.startDate;
  late DateTime _toDate = widget.fy.endDate;

  bool _loadingParties = true;
  bool _loadingLedger = false;
  int _ledgerLoadToken = 0;
  String? _error;
  int _activeIndex = 0;

  static String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  void initState() {
    super.initState();
    _initParties();
  }

  @override
  void dispose() {
    _entryFilterCtrl.dispose();
    _screenFocusNode.dispose();
    _filterFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  bool get _isTextInputFocused {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return false;
    final widget = focus.context?.widget;
    return widget is EditableText ||
        focus.context?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _setActiveIndex(int index, int totalCount, {bool scrollTo = true}) {
    if (totalCount <= 0) {
      setState(() => _activeIndex = 0);
      return;
    }
    final clamped = index.clamp(0, totalCount - 1);
    setState(() => _activeIndex = clamped);
    if (scrollTo) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureRowVisible(clamped),
      );
    }
  }

  void _ensureRowVisible(int index) {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final targetTop = index * _rowHeight;
    final targetBottom = targetTop + _rowHeight;
    final viewportTop = pos.pixels;
    final viewportBottom = viewportTop + pos.viewportDimension;

    double? nextOffset;
    if (targetTop < viewportTop) {
      nextOffset = targetTop;
    } else if (targetBottom > viewportBottom) {
      nextOffset = targetBottom - pos.viewportDimension;
    }
    if (nextOffset != null) {
      _scrollCtrl.animateTo(
        nextOffset.clamp(pos.minScrollExtent, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
      );
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final isKeyDown = event is KeyDownEvent;
    final key = event.logicalKey;
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final isCtrlOrMeta =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final isAlt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);

    if (isKeyDown && key == LogicalKeyboardKey.escape) {
      if (_isTextInputFocused) {
        if (_entryFilterCtrl.text.isNotEmpty) {
          _entryFilterCtrl.clear();
          _setActiveIndex(0, _filteredEntries.length, scrollTo: false);
        }
        _screenFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (isKeyDown && isCtrlOrMeta && key == LogicalKeyboardKey.keyF) {
      _filterFocusNode.requestFocus();
      return KeyEventResult.handled;
    }

    if (isKeyDown && isCtrlOrMeta && key == LogicalKeyboardKey.keyP) {
      if (_selectedParty != null && _summary != null && !_loadingLedger) {
        _exportLedgerPdf();
      }
      return KeyEventResult.handled;
    }

    if (_isTextInputFocused) {
      return KeyEventResult.ignored;
    }

    final entries = _filteredEntries;
    final count = entries.length;

    if (key == LogicalKeyboardKey.arrowDown) {
      if (count > 0) _setActiveIndex(_activeIndex + 1, count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (count > 0) _setActiveIndex(_activeIndex - 1, count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      if (count > 0) _setActiveIndex(0, count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      if (count > 0) _setActiveIndex(count - 1, count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      if (count > 0) {
        final step = _scrollCtrl.hasClients
            ? (_scrollCtrl.position.viewportDimension / _rowHeight)
                  .floor()
                  .clamp(1, 50)
            : 10;
        _setActiveIndex(_activeIndex + step, count);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      if (count > 0) {
        final step = _scrollCtrl.hasClients
            ? (_scrollCtrl.position.viewportDimension / _rowHeight)
                  .floor()
                  .clamp(1, 50)
            : 10;
        _setActiveIndex(_activeIndex - step, count);
      }
      return KeyEventResult.handled;
    }

    if (!isKeyDown || isCtrlOrMeta || isAlt) {
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.slash) {
      _filterFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f5) {
      _loadLedger();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR && _selectedParty != null) {
      _openPaymentDialog('receipt');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP && _selectedParty != null) {
      _openPaymentDialog('payment');
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace) &&
        count > 0) {
      final active = entries[_activeIndex.clamp(0, count - 1)];
      if (active.kind == LedgerEntryKind.receipt ||
          active.kind == LedgerEntryKind.payment) {
        _deleteEntry(active);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  Future<void> _initParties() async {
    setState(() {
      _loadingParties = true;
      _error = null;
    });
    try {
      final parties = await LedgerRepository.fetchParties(widget.company.id);
      if (!mounted) return;
      Party? chosen;
      if (widget.initialParty != null) {
        for (final p in parties) {
          if (p.id == widget.initialParty!.id) {
            chosen = p;
            break;
          }
        }
      }
      chosen ??= parties.isNotEmpty ? parties.first : null;
      setState(() {
        _parties = parties;
        _selectedParty = chosen;
        _loadingParties = false;
      });
      if (chosen != null) {
        await _loadLedger();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loadingParties = false;
      });
    }
  }

  Future<void> _loadLedger() async {
    final party = _selectedParty;
    if (party == null) return;
    final token = ++_ledgerLoadToken;
    setState(() {
      _loadingLedger = true;
      _summary = null;
      _error = null;
    });
    try {
      final summary = await LedgerRepository.fetchPartyLedger(
        companyId: widget.company.id,
        fyId: widget.fy.id,
        party: party,
        fromDate: _fromDate,
        toDate: _toDate,
      );
      if (!mounted || token != _ledgerLoadToken) return;
      setState(() {
        _summary = summary;
        _activeIndex = 0;
        _loadingLedger = false;
      });
    } catch (e) {
      if (!mounted || token != _ledgerLoadToken) return;
      setState(() {
        _error = e.toString();
        _loadingLedger = false;
      });
    }
  }

  List<LedgerEntry> get _filteredEntries {
    final summary = _summary;
    if (summary == null) return const [];
    final q = _entryFilterCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return summary.entries;

    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return summary.entries.where((e) {
      final hay = '${e.refNo} ${e.particulars}'.toLowerCase();
      return tokens.every(hay.contains);
    }).toList();
  }

  Future<void> _pickDateRange() async {
    final picked = await showDialog<DateTimeRange>(
      context: context,
      builder: (_) => _LedgerRangeDialog(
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
    await _loadLedger();
    if (mounted) _screenFocusNode.requestFocus();
  }

  Future<void> _openPaymentDialog(String paymentType) async {
    final party = _selectedParty;
    if (party == null) return;

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _PaymentDialog(
        party: party,
        paymentType: paymentType,
        onSubmit: (amount, date, mode, voucherNo, note) =>
            LedgerRepository.recordPayment(
              companyId: widget.company.id,
              fyId: widget.fy.id,
              partyId: party.id,
              paymentType: paymentType,
              amount: amount,
              paymentDate: date,
              mode: mode,
              voucherNo: voucherNo,
              note: note,
            ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            paymentType == 'receipt' ? 'Receipt recorded' : 'Payment recorded',
          ),
        ),
      );
      await _loadLedger();
    }
    if (mounted) _screenFocusNode.requestFocus();
  }

  Future<void> _exportLedgerPdf() async {
    if (_loadingLedger) return;
    final party = _selectedParty;
    final summary = _summary;
    if (party == null || summary == null) return;

    await openLedgerExport(
      context: context,
      company: widget.company,
      fy: widget.fy,
      party: party,
      fromDate: _fromDate,
      toDate: _toDate,
      summary: summary,
    );
    if (mounted) _screenFocusNode.requestFocus();
  }

  Future<void> _deleteEntry(LedgerEntry entry) async {
    if (entry.kind != LedgerEntryKind.receipt &&
        entry.kind != LedgerEntryKind.payment) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Edit or cancel invoices from Sales / Purchase.'),
        ),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${entry.refNo.isEmpty ? 'voucher' : entry.refNo}?'),
        content: Text(entry.particulars),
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
    if (ok != true || !mounted) {
      if (mounted) _screenFocusNode.requestFocus();
      return;
    }

    try {
      await LedgerRepository.deletePayment(entry.id);
      if (!mounted) return;
      await _loadLedger();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
    if (mounted) _screenFocusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = Responsive.isCompact(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = _filteredEntries;
    final activeEntry = entries.isEmpty
        ? null
        : entries[_activeIndex.clamp(0, entries.length - 1)];

    return Focus(
      focusNode: _screenFocusNode,
      autofocus: !isCompact,
      onKeyEvent: _handleKeyEvent,
      child: Padding(
        padding: EdgeInsets.all(isCompact ? 12 : 18),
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
                        'Ledger',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (_selectedParty != null)
                        Text(
                          [
                            _selectedParty!.name,
                            if ((_selectedParty!.city ?? '').isNotEmpty)
                              _selectedParty!.city!,
                            if ((_selectedParty!.gstin ?? '').isNotEmpty)
                              _selectedParty!.gstin!,
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Export / Print PDF (Ctrl+P)',
                  onPressed:
                      (_selectedParty == null ||
                          _summary == null ||
                          _loadingLedger)
                      ? null
                      : _exportLedgerPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                ),
                IconButton(
                  tooltip: 'Refresh (F5)',
                  onPressed: _loadLedger,
                  icon: const Icon(Icons.refresh),
                ),
                if (!isCompact) ...[
                  OutlinedButton.icon(
                    onPressed: _selectedParty == null
                        ? null
                        : () => _openPaymentDialog('receipt'),
                    icon: const Icon(Icons.south_west, size: 17),
                    label: const Text('Receipt (R)'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _selectedParty == null
                        ? null
                        : () => _openPaymentDialog('payment'),
                    icon: const Icon(Icons.north_east, size: 17),
                    label: const Text('Payment (P)'),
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
                  width: isCompact ? double.infinity : 310,
                  child: DropdownButtonFormField<Party>(
                    key: ValueKey(_selectedParty?.id),
                    initialValue: _parties.contains(_selectedParty)
                        ? _selectedParty
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Party Account',
                      prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                    ),
                    items: _parties
                        .map(
                          (p) => DropdownMenuItem<Party>(
                            value: p,
                            child: Text(
                              p.city == null || p.city!.isEmpty
                                  ? p.name
                                  : '${p.name} (${p.city})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (p) {
                      if (p == null || p.id == _selectedParty?.id) return;
                      setState(() => _selectedParty = p);
                      _loadLedger();
                    },
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.date_range, size: 16),
                  label: Text('${_fmtDate(_fromDate)} – ${_fmtDate(_toDate)}'),
                  onPressed: _pickDateRange,
                ),
                SizedBox(
                  width: isCompact ? double.infinity : 220,
                  child: TextField(
                    controller: _entryFilterCtrl,
                    focusNode: _filterFocusNode,
                    onChanged: (_) => setState(() => _activeIndex = 0),
                    decoration: InputDecoration(
                      hintText: 'Filter bill / voucher (/)',
                      prefixIcon: const Icon(Icons.search, size: 19),
                      suffixIcon: _entryFilterCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: () {
                                _entryFilterCtrl.clear();
                                setState(() => _activeIndex = 0);
                              },
                            ),
                    ),
                  ),
                ),
              ],
            ),
            if (_summary != null && !_loadingLedger) ...[
              const SizedBox(height: 12),
              _buildSummaryStrip(context, _summary!),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: _loadingParties || _loadingLedger
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(child: SelectableText(_error!))
                  : _selectedParty == null
                  ? const Center(child: Text('No parties found.'))
                  : entries.isEmpty
                  ? const Center(
                      child: Text('No ledger entries in selected period.'),
                    )
                  : isCompact
                  ? _buildMobileEntries(entries)
                  : _buildDesktopEntries(entries),
            ),
            if (!isCompact && !_loadingLedger && activeEntry != null) ...[
              const SizedBox(height: 8),
              _buildFooter(context, activeEntry),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryStrip(BuildContext context, LedgerSummary s) {
    final scheme = Theme.of(context).colorScheme;
    String fmtSigned(double v) =>
        '${AppFormat.rupee(v.abs())} ${v >= 0 ? 'DB' : 'CR'}';

    Widget tile(String label, String value, Color? color) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: AppTheme.moneyStyle(
                context,
                bold: true,
                fontSize: 13.5,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );

    return Row(
      children: [
        tile('Opening', fmtSigned(s.openingSigned), null),
        const SizedBox(width: 8),
        tile('Debit (Dr)', AppFormat.rupee(s.periodDebit), scheme.primary),
        const SizedBox(width: 8),
        tile('Credit (Cr)', AppFormat.rupee(s.periodCredit), scheme.secondary),
        const SizedBox(width: 8),
        tile(
          'Closing',
          fmtSigned(s.closingSigned),
          s.closingSigned >= 0 ? scheme.primary : scheme.error,
        ),
      ],
    );
  }

  Widget _buildDesktopEntries(List<LedgerEntry> entries) {
    final scheme = Theme.of(context).colorScheme;
    final activeIdx = _activeIndex.clamp(0, entries.length - 1);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: scheme.surfaceContainer,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: const Row(
              children: [
                SizedBox(
                  width: 104,
                  child: Text(
                    'Date',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(
                  width: 148,
                  child: Text(
                    'Ref No.',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Particulars',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: Text(
                    'Debit',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: Text(
                    'Credit',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: Text(
                    'Balance',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              itemExtent: _rowHeight,
              itemCount: entries.length,
              itemBuilder: (_, idx) {
                final e = entries[idx];
                final active = idx == activeIdx;
                return MouseRegion(
                  onHover: (_) {
                    if (_activeIndex != idx) setState(() => _activeIndex = idx);
                  },
                  child: GestureDetector(
                    onTap: () {
                      _setActiveIndex(idx, entries.length, scrollTo: false);
                      _screenFocusNode.requestFocus();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: active
                            ? scheme.primary.withValues(alpha: 0.14)
                            : null,
                        border: Border(
                          left: BorderSide(
                            width: active ? 4 : 0,
                            color: active ? scheme.primary : Colors.transparent,
                          ),
                          bottom: BorderSide(
                            color: scheme.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 104,
                            child: Text(
                              _fmtDate(e.date),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(
                            width: 148,
                            child: Text(
                              e.refNo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              e.particulars,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(
                            width: 120,
                            child: Text(
                              e.debit > 0 ? AppFormat.amount(e.debit) : '',
                              maxLines: 1,
                              textAlign: TextAlign.right,
                              style: AppTheme.moneyStyle(context),
                            ),
                          ),
                          SizedBox(
                            width: 120,
                            child: Text(
                              e.credit > 0 ? AppFormat.amount(e.credit) : '',
                              maxLines: 1,
                              textAlign: TextAlign.right,
                              style: AppTheme.moneyStyle(context),
                            ),
                          ),
                          SizedBox(
                            width: 140,
                            child: Text(
                              e.balanceLabel,
                              maxLines: 1,
                              textAlign: TextAlign.right,
                              style: AppTheme.moneyStyle(context, bold: true),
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
    );
  }

  Widget _buildMobileEntries(List<LedgerEntry> entries) {
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final e = entries[idx];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.refNo.isEmpty ? _fmtDate(e.date) : e.refNo,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      e.balanceLabel,
                      style: AppTheme.moneyStyle(context, bold: true),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  e.particulars,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    _fmtDate(e.date),
                    if (e.debit > 0) 'Dr ${AppFormat.rupee(e.debit)}',
                    if (e.credit > 0) 'Cr ${AppFormat.rupee(e.credit)}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFooter(BuildContext context, LedgerEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final canDelete =
        entry.kind == LedgerEntryKind.receipt ||
        entry.kind == LedgerEntryKind.payment;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${_fmtDate(entry.date)} · ${entry.refNo} · ${entry.particulars}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
          const Text(
            '↑/↓ · PgUp/PgDn · Ctrl+P · R · P · Del   ',
            style: TextStyle(fontSize: 11),
          ),
          if (canDelete)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => _deleteEntry(entry),
              icon: const Icon(Icons.delete_outline, size: 16),
              label: const Text('Delete Voucher'),
            ),
        ],
      ),
    );
  }
}

class _LedgerRangeDialog extends StatefulWidget {
  final DateTime initialStart;
  final DateTime initialEnd;
  final DateTime fyStart;
  final DateTime fyEnd;

  const _LedgerRangeDialog({
    required this.initialStart,
    required this.initialEnd,
    required this.fyStart,
    required this.fyEnd,
  });

  @override
  State<_LedgerRangeDialog> createState() => _LedgerRangeDialogState();
}

class _LedgerRangeDialogState extends State<_LedgerRangeDialog> {
  late final _fromCtrl = TextEditingController(
    text: _LedgerScreenState._fmtDate(widget.initialStart),
  );
  late final _toCtrl = TextEditingController(
    text: _LedgerScreenState._fmtDate(widget.initialEnd),
  );
  String? _error;

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  DateTime? _parse(String raw) {
    final p = raw.trim().split('/');
    if (p.length != 3) return null;
    final d = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    final y = int.tryParse(p[2]);
    if (d == null || m == null || y == null) return null;
    final dt = DateTime(y, m, d);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return dt;
  }

  void _apply() {
    final s = _parse(_fromCtrl.text);
    final e = _parse(_toCtrl.text);
    if (s == null || e == null) {
      setState(() => _error = 'Use dd/mm/yyyy format.');
      return;
    }
    if (e.isBefore(s)) {
      setState(() => _error = 'End date must be on or after start date.');
      return;
    }
    Navigator.pop(context, DateTimeRange(start: s, end: e));
  }

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
    },
    child: AlertDialog(
      title: const Text('Ledger Period (dd/mm/yyyy)'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _fromCtrl,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'From'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _toCtrl,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _apply(),
                    decoration: const InputDecoration(labelText: 'To'),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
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
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _apply, child: const Text('Apply')),
      ],
    ),
  );
}

class _PaymentDialog extends StatefulWidget {
  final Party party;
  final String paymentType;
  final Future<void> Function(
    double amount,
    DateTime date,
    String mode,
    String voucherNo,
    String note,
  )
  onSubmit;

  const _PaymentDialog({
    required this.party,
    required this.paymentType,
    required this.onSubmit,
  });

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _amountCtrl = TextEditingController();
  final _voucherCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _mode = 'bank';
  final DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _voucherCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amt =
        double.tryParse(_amountCtrl.text.trim().replaceAll(',', '')) ?? 0;
    if (amt <= 0) {
      setState(() => _error = 'Enter a valid amount greater than 0.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        amt,
        _date,
        _mode,
        _voucherCtrl.text,
        _noteCtrl.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReceipt = widget.paymentType == 'receipt';
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: AlertDialog(
        title: Text(
          '${isReceipt ? 'Record Receipt' : 'Record Payment'} · ${widget.party.name}',
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _amountCtrl,
                autofocus: true,
                textInputAction: TextInputAction.next,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount (₹)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _mode,
                decoration: const InputDecoration(labelText: 'Mode'),
                items: const [
                  DropdownMenuItem(
                    value: 'bank',
                    child: Text('Bank / NEFT / RTGS'),
                  ),
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
                ],
                onChanged: (v) => setState(() => _mode = v ?? 'bank'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _voucherCtrl,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Voucher / Ref No.',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!_saving) _save();
                },
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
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
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save'),
          ),
        ],
      ),
    );
  }
}
