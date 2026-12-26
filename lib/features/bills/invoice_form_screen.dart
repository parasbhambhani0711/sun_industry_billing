import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';
import '../../models/invoice.dart';
import '../../models/party.dart';
import '../printing/print_export_screen.dart';
import 'bill_pickers.dart';
import 'bill_repository.dart';

class InvoiceSaveResult {
  final Invoice invoice;
  final bool printRequested;

  const InvoiceSaveResult({
    required this.invoice,
    required this.printRequested,
  });
}

class InvoiceFormScreen extends StatefulWidget {
  final Company company;
  final FinancialYear fy;
  final String invoiceType; // 'sale' | 'purchase'
  final Invoice? existing;
  final Invoice? copyFrom;

  const InvoiceFormScreen({
    super.key,
    required this.company,
    required this.fy,
    required this.invoiceType,
    this.existing,
    this.copyFrom,
  });

  @override
  State<InvoiceFormScreen> createState() => _InvoiceFormScreenState();
}

class _InvoiceFormScreenState extends State<InvoiceFormScreen> {
  bool _loadingInit = false;
  bool _saving = false;
  bool _dirty = false;

  late String _paymentMode =
      widget.existing?.paymentMode ?? widget.copyFrom?.paymentMode ?? 'debit';
  late String _docType =
      widget.existing?.docType ?? widget.copyFrom?.docType ?? 'Tax Invoice';
  late DateTime _invoiceDate = widget.existing?.invoiceDate ?? _defaultDate();
  DateTime? _docDate;

  late final _billNoCtrl = TextEditingController(
    text: widget.existing?.invoiceNo ?? '',
  );
  late final _docNoCtrl = TextEditingController(
    text: widget.existing?.docNo ?? '',
  );
  late final _casesCtrl = TextEditingController(
    text:
        widget.existing?.casesCount?.toString() ??
        widget.copyFrom?.casesCount?.toString() ??
        '',
  );
  late final _noteCtrl = TextEditingController(
    text: widget.existing?.note ?? widget.copyFrom?.note ?? '',
  );
  late final _roundOffCtrl = TextEditingController(
    text: widget.existing != null
        ? AppFormat.plain2(widget.existing!.roundOff)
        : '0.00',
  );

  // Focus nodes for complete arrow-key + Tab + Enter traversal
  late final FocusNode _partyFocus = _makeControlFocus(onActivate: _pickParty);
  late final FocusNode _billNoFocus = _makeTextFocus();
  late final FocusNode _dateFocus = _makeControlFocus(
    onActivate: () => _pickDate(isDocDate: false),
  );
  late final FocusNode _modeFocus = _makeControlFocus(
    onActivate: _togglePaymentMode,
  );
  late final FocusNode _docTypeFocus = _makeControlFocus(
    onActivate: _toggleDocType,
  );
  late final FocusNode _casesFocus = _makeTextFocus();
  late final FocusNode _docNoFocus = _makeTextFocus();
  late final FocusNode _docDateFocus = _makeControlFocus(
    onActivate: () => _pickDate(isDocDate: true),
    onDelete: () {
      if (_docDate != null) {
        setState(() {
          _docDate = null;
          _dirty = true;
        });
      }
    },
  );
  late final FocusNode _addItemFocus = _makeButtonFocus();
  final List<FocusNode> _itemFocusNodes = [];
  late final FocusNode _roundOffToggleFocus = _makeControlFocus(
    onActivate: _toggleRoundOffMode,
  );
  late final FocusNode _roundOffInputFocus = _makeTextFocus(
    selectAllCtrl: _roundOffCtrl,
  );
  late final FocusNode _noteFocus = _makeNoteFocus();
  late final FocusNode _saveFocus = _makeButtonFocus();
  late final FocusNode _savePrintFocus = _makeButtonFocus();

  bool _autoRoundOff = true;
  int? _previewSeq;

  Party? _party;
  double? _partyBalance;
  bool _loadingBalance = false;
  List<InvoiceItem> _items = [];

  bool get _isSale => widget.invoiceType == 'sale';
  bool get _isEdit => widget.existing != null;
  bool get _showCases => _isSale && widget.company.showCasesField;

  String get _taxMode {
    if (_party == null) return 'igst';
    return _party!.stateCode == widget.company.stateCode ? 'cgst_sgst' : 'igst';
  }

  InvoiceTotals get _totals => InvoiceMath.computeTotals(
    items: _items,
    taxMode: _taxMode,
    docType: _docType,
    autoRoundOff: _autoRoundOff,
    manualRoundOff: double.tryParse(_roundOffCtrl.text.trim()) ?? 0,
  );

  DateTime _defaultDate() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (today.isBefore(widget.fy.startDate)) return widget.fy.startDate;
    if (today.isAfter(widget.fy.endDate)) return widget.fy.endDate;
    return today;
  }

  List<FocusNode> _orderedNodes() => [
    _partyFocus,
    if (!_isSale) _billNoFocus,
    _dateFocus,
    _modeFocus,
    _docTypeFocus,
    if (_showCases) _casesFocus,
    _docNoFocus,
    _docDateFocus,
    _addItemFocus,
    ..._itemFocusNodes,
    _roundOffToggleFocus,
    if (!_autoRoundOff) _roundOffInputFocus,
    _noteFocus,
    _saveFocus,
    _savePrintFocus,
  ].where((n) => n.context != null && n.canRequestFocus).toList();

  void _stepFocus(FocusNode current, int delta) {
    final nodes = _orderedNodes();
    final idx = nodes.indexOf(current);
    if (idx == -1 || nodes.isEmpty) return;
    final nextIdx = (idx + delta).clamp(0, nodes.length - 1);
    if (nextIdx != idx) {
      nodes[nextIdx].requestFocus();
    }
  }

  void _attachEnsureVisible(FocusNode node) {
    node.addListener(() {
      if (node.hasFocus && node.context != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = node.context;
          if (ctx != null && ctx.mounted) {
            Scrollable.ensureVisible(
              ctx,
              alignment: 0.35,
              duration: const Duration(milliseconds: 110),
            );
          }
        });
      }
    });
  }

  FocusNode _makeControlFocus({
    required VoidCallback onActivate,
    VoidCallback? onDelete,
  }) {
    late final FocusNode node;
    node = FocusNode(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.arrowRight) {
          _stepFocus(node, 1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowLeft) {
          _stepFocus(node, -1);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter ||
                key == LogicalKeyboardKey.space)) {
          onActivate();
          return KeyEventResult.handled;
        }
        if (onDelete != null &&
            event is KeyDownEvent &&
            (key == LogicalKeyboardKey.delete ||
                key == LogicalKeyboardKey.backspace)) {
          onDelete();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    _attachEnsureVisible(node);
    return node;
  }

  FocusNode _makeButtonFocus() {
    late final FocusNode node;
    node = FocusNode(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.arrowRight) {
          _stepFocus(node, 1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowLeft) {
          _stepFocus(node, -1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    _attachEnsureVisible(node);
    return node;
  }

  FocusNode _makeTextFocus({TextEditingController? selectAllCtrl}) {
    late final FocusNode node;
    node = FocusNode(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowDown) {
          _stepFocus(node, 1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          _stepFocus(node, -1);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter)) {
          _stepFocus(node, 1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    _attachEnsureVisible(node);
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

  FocusNode _makeNoteFocus() {
    late final FocusNode node;
    node = FocusNode(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
            HardwareKeyboard.instance.isControlPressed) {
          _save(printAfter: false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    _attachEnsureVisible(node);
    return node;
  }

  FocusNode _createItemFocusNode() {
    late final FocusNode node;
    node = FocusNode(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final currentIdx = _itemFocusNodes.indexOf(node);
        if (currentIdx == -1) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.arrowRight) {
          _stepFocus(node, 1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowLeft) {
          _stepFocus(node, -1);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter ||
                key == LogicalKeyboardKey.space)) {
          _editItem(currentIdx);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent &&
            (key == LogicalKeyboardKey.delete ||
                key == LogicalKeyboardKey.backspace)) {
          _removeItem(currentIdx);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    _attachEnsureVisible(node);
    return node;
  }

  void _syncItemFocusNodes() {
    while (_itemFocusNodes.length < _items.length) {
      _itemFocusNodes.add(_createItemFocusNode());
    }
    while (_itemFocusNodes.length > _items.length) {
      _itemFocusNodes.removeLast().dispose();
    }
  }

  void _focusPartyInitial() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_loadingInit) {
        _partyFocus.requestFocus();
      }
    });
  }

  void _togglePaymentMode() {
    setState(() {
      _paymentMode = _paymentMode == 'debit' ? 'cash' : 'debit';
      _dirty = true;
    });
  }

  void _toggleDocType() {
    setState(() {
      _docType = _docType == 'Tax Invoice' ? 'Bill of Supply' : 'Tax Invoice';
      _dirty = true;
    });
  }

  void _toggleRoundOffMode() {
    final currentRoundOff = _totals.roundOff;
    setState(() {
      _autoRoundOff = !_autoRoundOff;
      if (!_autoRoundOff) {
        _roundOffCtrl.text = AppFormat.plain2(currentRoundOff);
      }
      _dirty = true;
    });
    if (!_autoRoundOff) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _roundOffInputFocus.requestFocus();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _docDate = widget.existing?.docDate;
    final source = widget.existing ?? widget.copyFrom;
    if (source != null || _isSale) {
      _loadingInit = true;
    }
    _initData();
  }

  @override
  void dispose() {
    _billNoCtrl.dispose();
    _docNoCtrl.dispose();
    _casesCtrl.dispose();
    _noteCtrl.dispose();
    _roundOffCtrl.dispose();
    _partyFocus.dispose();
    _billNoFocus.dispose();
    _dateFocus.dispose();
    _modeFocus.dispose();
    _docTypeFocus.dispose();
    _casesFocus.dispose();
    _docNoFocus.dispose();
    _docDateFocus.dispose();
    _addItemFocus.dispose();
    for (final n in _itemFocusNodes) {
      n.dispose();
    }
    _roundOffToggleFocus.dispose();
    _roundOffInputFocus.dispose();
    _noteFocus.dispose();
    _saveFocus.dispose();
    _savePrintFocus.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final source = widget.existing ?? widget.copyFrom;

    try {
      if (_isSale && !_isEdit) {
        final seq = await BillsRepository.fetchNextSalesSeq(widget.fy.id);
        if (mounted) _previewSeq = seq;
      }

      if (source != null) {
        final results = await Future.wait<Object?>([
          BillsRepository.fetchPartyById(source.partyId),
          BillsRepository.fetchInvoiceItems(source.id),
        ]);
        if (!mounted) return;
        _party = results[0] as Party?;
        _items = results[1] as List<InvoiceItem>;
        _syncItemFocusNodes();
        if (_isEdit) {
          _autoRoundOff = false;
          _roundOffCtrl.text = AppFormat.plain2(source.roundOff);
        }
        if (_party != null) {
          _loadPartyBalance(_party!.id);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error loading bill: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _loadingInit = false);
        _focusPartyInitial();
      }
    }
  }

  Future<void> _loadPartyBalance(String partyId) async {
    setState(() => _loadingBalance = true);
    try {
      final bal = await BillsRepository.fetchPartyBalance(
        companyId: widget.company.id,
        fyId: widget.fy.id,
        partyId: partyId,
        excludeInvoiceId: widget.existing?.id,
      );
      if (!mounted) return;
      setState(() {
        _partyBalance = bal;
        _loadingBalance = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingBalance = false);
    }
  }

  Future<void> _pickParty() async {
    final selected = await PartyPickerSheet.show(
      context,
      company: widget.company,
      fy: widget.fy,
      invoiceType: widget.invoiceType,
    );
    if (selected == null || !mounted) {
      if (mounted) _partyFocus.requestFocus();
      return;
    }
    setState(() {
      _party = selected;
      _partyBalance = null;
      _dirty = true;
    });
    _loadPartyBalance(selected.id);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_isSale && _billNoCtrl.text.trim().isEmpty) {
        _billNoFocus.requestFocus();
      } else if (_items.isEmpty) {
        _addItemFocus.requestFocus();
      } else {
        _dateFocus.requestFocus();
      }
    });
  }

  Future<void> _addItem() async {
    final product = await ProductPickerSheet.show(context);
    if (product == null || !mounted) {
      if (mounted) _addItemFocus.requestFocus();
      return;
    }

    final item = await LineItemSheet.show(
      context,
      product: product,
      taxMode: _taxMode,
      docType: _docType,
    );
    if (item == null || !mounted) {
      if (mounted) _addItemFocus.requestFocus();
      return;
    }

    setState(() {
      _items = [..._items, item];
      _dirty = true;
      _syncItemFocusNodes();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _addItemFocus.requestFocus();
    });
  }

  Future<void> _editItem(int index) async {
    final updated = await LineItemSheet.show(
      context,
      existing: _items[index],
      taxMode: _taxMode,
      docType: _docType,
    );
    if (!mounted) return;
    if (updated != null) {
      final copy = [..._items];
      copy[index] = updated;
      setState(() {
        _items = copy;
        _dirty = true;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && index < _itemFocusNodes.length) {
        _itemFocusNodes[index].requestFocus();
      }
    });
  }

  void _removeItem(int index) {
    final copy = [..._items]..removeAt(index);
    setState(() {
      _items = copy;
      _dirty = true;
      _syncItemFocusNodes();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_items.isEmpty) {
        _addItemFocus.requestFocus();
      } else {
        final target = index.clamp(0, _items.length - 1);
        _itemFocusNodes[target].requestFocus();
      }
    });
  }

  Future<void> _pickDate({required bool isDocDate}) async {
    final initial = isDocDate ? (_docDate ?? _invoiceDate) : _invoiceDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: DateTime(2040),
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        if (isDocDate) {
          _docDate = picked;
        } else {
          _invoiceDate = picked;
        }
        _dirty = true;
      });
    }
    (isDocDate ? _docDateFocus : _dateFocus).requestFocus();
  }

  Future<void> _openExistingExport() async {
    final existing = widget.existing;
    if (existing == null || _loadingInit || _saving) return;
    await openInvoiceExport(
      context: context,
      company: widget.company,
      fy: widget.fy,
      invoice: existing,
      party: _party?.id == existing.partyId ? _party : null,
    );
  }

  Future<void> _save({required bool printAfter}) async {
    if (_saving) return;

    if (_party == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Select a party')));
      _partyFocus.requestFocus();
      return;
    }
    if (!_isSale && _billNoCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter supplier bill number')),
      );
      _billNoFocus.requestFocus();
      return;
    }
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Add at least one item')));
      _addItemFocus.requestFocus();
      return;
    }

    setState(() => _saving = true);

    try {
      final saved = await BillsRepository.saveInvoice(
        existing: widget.existing,
        company: widget.company,
        fy: widget.fy,
        party: _party!,
        invoiceType: widget.invoiceType,
        paymentMode: _paymentMode,
        docType: _docType,
        taxMode: _taxMode,
        manualInvoiceNo: _billNoCtrl.text.trim(),
        invoiceDate: _invoiceDate,
        docNo: _docNoCtrl.text,
        docDate: _docDate,
        casesCount: int.tryParse(_casesCtrl.text.trim()),
        note: _noteCtrl.text,
        totals: _totals,
      );

      if (!mounted) return;
      _dirty = false;
      if (printAfter) {
        setState(() => _saving = false);
        await openInvoiceExport(
          context: context,
          company: widget.company,
          fy: widget.fy,
          invoice: saved,
          party: _party,
        );
        if (!mounted) return;
      }
      Navigator.pop(
        context,
        InvoiceSaveResult(invoice: saved, printRequested: false),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final text = e.toString().contains('23505')
          ? 'Duplicate bill number in FY ${widget.fy.label}'
          : 'Save failed: $e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  String get _displayTitle {
    final noun = _isSale ? 'Sales Bill' : 'Purchase Bill';
    if (_isEdit) return '$noun · ${widget.existing!.invoiceNo}';
    if (widget.copyFrom != null) return 'Copy $noun';
    return 'New $noun';
  }

  String get _billNoPreview => _isEdit
      ? widget.existing!.invoiceNo
      : '${widget.company.invoicePrefix}/${_previewSeq ?? widget.fy.nextSalesSeq}/${widget.fy.shortCode}';

  @override
  Widget build(BuildContext context) {
    final isCompact = Responsive.isCompact(context);
    final isExpanded = Responsive.isExpanded(context);
    final scheme = Theme.of(context).colorScheme;
    final totals = _totals;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(
            LogicalKeyboardKey.keyS,
            control: true,
            includeRepeats: false,
          ): () =>
              _save(printAfter: false),
          const SingleActivator(
            LogicalKeyboardKey.keyP,
            control: true,
            includeRepeats: false,
          ): () =>
              _save(printAfter: true),
          const SingleActivator(LogicalKeyboardKey.f2, includeRepeats: false):
              _addItem,
          const SingleActivator(LogicalKeyboardKey.f4, includeRepeats: false):
              _pickParty,
          const SingleActivator(
            LogicalKeyboardKey.escape,
            includeRepeats: false,
          ): () =>
              Navigator.maybePop(context),
        },
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 62,
            actions: [
              if (_isEdit)
                IconButton(
                  tooltip: 'Export / Print PDF',
                  onPressed: (_loadingInit || _saving)
                      ? null
                      : _openExistingExport,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                ),
            ],
            title: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _displayTitle,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        '${widget.company.name} · ${widget.fy.isTest ? "TEST MODE" : "FY ${widget.fy.label}"}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Total',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        AppFormat.rupee(totals.grandTotal),
                        style: AppTheme.moneyStyle(
                          context,
                          bold: true,
                          fontSize: 16,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              if (widget.fy.isTest)
                Container(
                  width: double.infinity,
                  color: scheme.primaryContainer,
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(
                    'TEST MODE — Practice bills stay isolated from live financial years',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              Expanded(
                child: _loadingInit
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          isCompact ? 12 : 16,
                          isCompact ? 12 : 14,
                          isCompact ? 12 : 16,
                          18,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildHeaderCard(),
                            const SizedBox(height: 12),
                            _buildItemsCard(isCompact, totals),
                            const SizedBox(height: 12),
                            if (isExpanded)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 5, child: _buildNoteCard()),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 5,
                                    child: _buildTotalsCard(totals),
                                  ),
                                ],
                              )
                            else ...[
                              _buildTotalsCard(totals),
                              const SizedBox(height: 12),
                              _buildNoteCard(),
                            ],
                          ],
                        ),
                      ),
              ),
              _buildBottomActionBar(context, isCompact, totals),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionBar(
    BuildContext context,
    bool isCompact,
    InvoiceTotals totals,
  ) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 12 : 16,
                10,
                isCompact ? 12 : 16,
                10,
              ),
              child: isCompact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Grand Total',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              AppFormat.rupee(totals.grandTotal),
                              style: AppTheme.moneyStyle(
                                context,
                                bold: true,
                                fontSize: 19,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: OutlinedButton.icon(
                                  focusNode: _saveFocus,
                                  onPressed: _saving
                                      ? null
                                      : () => _save(printAfter: false),
                                  icon: const Icon(
                                    Icons.save_outlined,
                                    size: 19,
                                  ),
                                  label: Text(
                                    _saving ? 'Saving...' : 'Save',
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: SizedBox(
                                height: 46,
                                child: FilledButton.icon(
                                  focusNode: _savePrintFocus,
                                  onPressed: _saving
                                      ? null
                                      : () => _save(printAfter: true),
                                  icon: const Icon(
                                    Icons.print_outlined,
                                    size: 19,
                                  ),
                                  label: const Text(
                                    'Save & Print',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  'Grand Total',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  AppFormat.rupee(totals.grandTotal),
                                  style: AppTheme.moneyStyle(
                                    context,
                                    bold: true,
                                    fontSize: 19,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              focusNode: _saveFocus,
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _saving
                                  ? null
                                  : () => _save(printAfter: false),
                              icon: const Icon(Icons.save_outlined, size: 19),
                              label: Text(
                                _saving ? 'Saving...' : 'Save  (Ctrl+S)',
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 4,
                          child: SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              focusNode: _savePrintFocus,
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _saving
                                  ? null
                                  : () => _save(printAfter: true),
                              icon: const Icon(Icons.print_outlined, size: 19),
                              label: const Text(
                                'Save & Print  (Ctrl+P)',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            if (!isCompact)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  border: Border(top: BorderSide(color: scheme.outlineVariant)),
                ),
                child: Text(
                  '↑↓←→ Move   Enter Select   F2 Add Item   F4 Party   Ctrl+S Save   Ctrl+P Save & Print   Esc Back',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderCard() {
    final scheme = Theme.of(context).colorScheme;

    final partyBox = _FocusableFieldBox(
      focusNode: _partyFocus,
      label: _isSale ? 'Party (Buyer)' : 'Party (Supplier)',
      onTap: _pickParty,
      suffix: const Icon(Icons.arrow_drop_down, size: 22),
      child: Text(
        _party?.name ?? 'Select party',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          fontWeight: _party != null ? FontWeight.w800 : FontWeight.w500,
          color: _party != null ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
      ),
    );

    final partyInfoStrip = _party == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8, left: 2),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  [
                    if ((_party!.city ?? '').isNotEmpty) _party!.city!,
                    _party!.placeOfSupply,
                    _docType == 'Bill of Supply'
                        ? '0%'
                        : (_taxMode == 'igst' ? 'IGST' : 'CGST + SGST'),
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_loadingBalance)
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  )
                else if (_partyBalance != null)
                  Text(
                    'Bal ${AppFormat.signedBalance(_partyBalance!)}',
                    style: AppTheme.moneyStyle(
                      context,
                      bold: true,
                      fontSize: 12.5,
                      color: scheme.primary,
                    ),
                  ),
              ],
            ),
          );

    final billNoField = _isSale
        ? InputDecorator(
            decoration: const InputDecoration(labelText: 'Bill No.'),
            child: Text(
              _billNoPreview,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          )
        : TextFormField(
            controller: _billNoCtrl,
            focusNode: _billNoFocus,
            onChanged: (_) => _dirty = true,
            inputFormatters: [UpperCaseTextFormatter()],
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(labelText: 'Supplier Bill No.'),
          );

    final dateField = _FocusableFieldBox(
      focusNode: _dateFocus,
      label: 'Date',
      onTap: () => _pickDate(isDocDate: false),
      suffix: const Icon(Icons.calendar_today_outlined, size: 17),
      child: Text(
        AppFormat.date(_invoiceDate),
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      ),
    );

    final modeField = _BinaryToggleField(
      focusNode: _modeFocus,
      label: 'Mode',
      firstLabel: 'Debit',
      secondLabel: 'Cash',
      firstSelected: _paymentMode == 'debit',
      onSelectFirst: () => setState(() {
        _paymentMode = 'debit';
        _dirty = true;
        _modeFocus.requestFocus();
      }),
      onSelectSecond: () => setState(() {
        _paymentMode = 'cash';
        _dirty = true;
        _modeFocus.requestFocus();
      }),
    );

    final docTypeField = _BinaryToggleField(
      focusNode: _docTypeFocus,
      label: 'Bill Type',
      firstLabel: 'Tax Invoice',
      secondLabel: 'Bill of Supply',
      firstSelected: _docType == 'Tax Invoice',
      onSelectFirst: () => setState(() {
        _docType = 'Tax Invoice';
        _dirty = true;
        _docTypeFocus.requestFocus();
      }),
      onSelectSecond: () => setState(() {
        _docType = 'Bill of Supply';
        _dirty = true;
        _docTypeFocus.requestFocus();
      }),
    );

    final casesField = _showCases
        ? TextFormField(
            controller: _casesCtrl,
            focusNode: _casesFocus,
            onChanged: (_) => _dirty = true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(labelText: 'Cases'),
          )
        : null;

    final docNoField = TextFormField(
      controller: _docNoCtrl,
      focusNode: _docNoFocus,
      onChanged: (_) => _dirty = true,
      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      decoration: const InputDecoration(labelText: 'Doc. No.'),
    );

    final docDateField = _FocusableFieldBox(
      focusNode: _docDateFocus,
      label: 'Doc. Date',
      onTap: () => _pickDate(isDocDate: true),
      suffix: _docDate != null
          ? ExcludeFocus(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() {
                  _docDate = null;
                  _dirty = true;
                }),
                child: const Icon(Icons.close, size: 17),
              ),
            )
          : const Icon(Icons.calendar_today_outlined, size: 17),
      child: Text(
        _docDate != null ? AppFormat.date(_docDate!) : '',
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (_, constraints) {
            final wide = constraints.maxWidth >= 860;
            if (wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: partyBox),
                      const SizedBox(width: 12),
                      Expanded(flex: 2, child: billNoField),
                      const SizedBox(width: 12),
                      Expanded(flex: 2, child: dateField),
                    ],
                  ),
                  partyInfoStrip,
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 156, child: modeField),
                      const SizedBox(width: 12),
                      SizedBox(width: 224, child: docTypeField),
                      const SizedBox(width: 12),
                      if (casesField != null) ...[
                        SizedBox(width: 96, child: casesField),
                        const SizedBox(width: 12),
                      ],
                      Expanded(child: docNoField),
                      const SizedBox(width: 12),
                      SizedBox(width: 158, child: docDateField),
                    ],
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                partyBox,
                partyInfoStrip,
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: billNoField),
                    const SizedBox(width: 10),
                    Expanded(child: dateField),
                  ],
                ),
                const SizedBox(height: 14),
                modeField,
                const SizedBox(height: 14),
                docTypeField,
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (casesField != null) ...[
                      SizedBox(width: 92, child: casesField),
                      const SizedBox(width: 10),
                    ],
                    Expanded(child: docNoField),
                    const SizedBox(width: 10),
                    Expanded(child: docDateField),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildItemsCard(bool isCompact, InvoiceTotals totals) {
    final scheme = Theme.of(context).colorScheme;
    final items = totals.items;
    final isBos = _docType == 'Bill of Supply';

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Text(
                  items.isEmpty ? 'Line Items' : 'Line Items (${items.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                FilledButton.icon(
                  focusNode: _addItemFocus,
                  onPressed: _addItem,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(
                    'Add Item',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
              child: Center(
                child: Text(
                  'No items added yet. Press F2 or tap Add Item.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else if (isCompact)
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              itemBuilder: (_, idx) {
                final it = items[idx];
                final node = _itemFocusNodes[idx];
                return ListenableBuilder(
                  listenable: node,
                  builder: (_, _) {
                    final focused = node.hasFocus;
                    return Focus(
                      focusNode: node,
                      child: InkWell(
                        canRequestFocus: false,
                        onTap: () => _editItem(idx),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: focused
                                ? scheme.primaryContainer.withValues(alpha: 0.4)
                                : null,
                            border: Border(
                              bottom: BorderSide(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${it.srNo}. ${it.productNameSnap}',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${AppFormat.qty3(it.qty)}${it.unitSnap != null ? " ${it.unitSnap}" : ""} × ${AppFormat.plain2(it.rate)}'
                                      '${it.discountPct > 0 ? " · -${it.discountPct}%" : ""}'
                                      '${!isBos ? " · ${it.gstPct.toStringAsFixed(1)}%" : ""}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                AppFormat.amount(it.taxableAmount),
                                style: AppTheme.moneyStyle(
                                  context,
                                  bold: true,
                                  fontSize: 14,
                                ),
                              ),
                              ExcludeFocus(
                                child: IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: scheme.error,
                                  ),
                                  onPressed: () => _removeItem(idx),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            )
          else
            LayoutBuilder(
              builder: (_, constraints) {
                final tableWidth = constraints.maxWidth < 780
                    ? 780.0
                    : constraints.maxWidth;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: [
                        Container(
                          color: scheme.surfaceContainer,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 9,
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 34,
                                child: Text('#', style: _headerStyle),
                              ),
                              const Expanded(
                                flex: 4,
                                child: Text('Product', style: _headerStyle),
                              ),
                              const SizedBox(
                                width: 86,
                                child: Text('HSN', style: _headerStyle),
                              ),
                              const SizedBox(
                                width: 60,
                                child: Text('Unit', style: _headerStyle),
                              ),
                              const SizedBox(
                                width: 90,
                                child: Text(
                                  'Qty',
                                  textAlign: TextAlign.right,
                                  style: _headerStyle,
                                ),
                              ),
                              const SizedBox(
                                width: 86,
                                child: Text(
                                  'Rate',
                                  textAlign: TextAlign.right,
                                  style: _headerStyle,
                                ),
                              ),
                              const SizedBox(
                                width: 66,
                                child: Text(
                                  'Disc %',
                                  textAlign: TextAlign.right,
                                  style: _headerStyle,
                                ),
                              ),
                              SizedBox(
                                width: 66,
                                child: Text(
                                  _taxMode == 'igst' ? 'IGST' : 'GST',
                                  textAlign: TextAlign.right,
                                  style: _headerStyle,
                                ),
                              ),
                              const SizedBox(
                                width: 114,
                                child: Text(
                                  'Amount',
                                  textAlign: TextAlign.right,
                                  style: _headerStyle,
                                ),
                              ),
                              const SizedBox(width: 74),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        ...List.generate(items.length, (idx) {
                          final it = items[idx];
                          final node = _itemFocusNodes[idx];
                          return ListenableBuilder(
                            listenable: node,
                            builder: (_, _) {
                              final focused = node.hasFocus;
                              return Focus(
                                focusNode: node,
                                child: InkWell(
                                  canRequestFocus: false,
                                  onTap: () => _editItem(idx),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? scheme.primaryContainer.withValues(
                                              alpha: 0.45,
                                            )
                                          : null,
                                      border: Border(
                                        left: BorderSide(
                                          width: 3,
                                          color: focused
                                              ? scheme.primary
                                              : Colors.transparent,
                                        ),
                                        bottom: BorderSide(
                                          color: scheme.outlineVariant
                                              .withValues(alpha: 0.55),
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 31,
                                          child: Text(
                                            '${it.srNo}',
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 4,
                                          child: Text(
                                            it.productNameSnap,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 86,
                                          child: Text(
                                            it.hsnSnap ?? '',
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 60,
                                          child: Text(
                                            it.unitSnap ?? '',
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 90,
                                          child: Text(
                                            AppFormat.qty3(it.qty),
                                            textAlign: TextAlign.right,
                                            style: AppTheme.moneyStyle(
                                              context,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 86,
                                          child: Text(
                                            AppFormat.plain2(it.rate),
                                            textAlign: TextAlign.right,
                                            style: AppTheme.moneyStyle(
                                              context,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 66,
                                          child: Text(
                                            it.discountPct > 0
                                                ? '${it.discountPct.toStringAsFixed(1)}%'
                                                : '',
                                            textAlign: TextAlign.right,
                                            style: AppTheme.moneyStyle(
                                              context,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 66,
                                          child: Text(
                                            isBos
                                                ? ''
                                                : '${it.gstPct.toStringAsFixed(1)}%',
                                            textAlign: TextAlign.right,
                                            style: AppTheme.moneyStyle(
                                              context,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 114,
                                          child: Text(
                                            AppFormat.amount(it.taxableAmount),
                                            textAlign: TextAlign.right,
                                            style: AppTheme.moneyStyle(
                                              context,
                                              bold: true,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 74,
                                          child: ExcludeFocus(
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.end,
                                              children: [
                                                IconButton(
                                                  tooltip: 'Edit',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints.tightFor(
                                                        width: 32,
                                                        height: 32,
                                                      ),
                                                  icon: const Icon(
                                                    Icons.edit_outlined,
                                                    size: 18,
                                                  ),
                                                  onPressed: () =>
                                                      _editItem(idx),
                                                ),
                                                IconButton(
                                                  tooltip: 'Delete',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints.tightFor(
                                                        width: 32,
                                                        height: 32,
                                                      ),
                                                  icon: Icon(
                                                    Icons.delete_outline,
                                                    size: 18,
                                                    color: scheme.error,
                                                  ),
                                                  onPressed: () =>
                                                      _removeItem(idx),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        }),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  static const _headerStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w800,
  );

  Widget _buildNoteCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Remarks / Note',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _noteCtrl,
              focusNode: _noteFocus,
              onChanged: (_) => _dirty = true,
              maxLines: 4,
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(
                hintText: 'Add delivery, vehicle, or payment remarks...',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotalsCard(InvoiceTotals totals) {
    final scheme = Theme.of(context).colorScheme;
    final isBos = _docType == 'Bill of Supply';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Summary',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            _totalRow('Sub Total', AppFormat.amount(totals.subtotal)),
            if (totals.discountAmount > 0)
              _totalRow(
                'Discount',
                '- ${AppFormat.amount(totals.discountAmount)}',
              ),
            _totalRow('Taxable', AppFormat.amount(totals.taxableAmount)),
            if (!isBos)
              if (_taxMode == 'cgst_sgst') ...[
                _totalRow(
                  totals.cgstPct > 0
                      ? 'CGST (${totals.cgstPct.toStringAsFixed(1)}%)'
                      : 'CGST',
                  AppFormat.amount(totals.cgstAmount),
                ),
                _totalRow(
                  totals.sgstPct > 0
                      ? 'SGST (${totals.sgstPct.toStringAsFixed(1)}%)'
                      : 'SGST',
                  AppFormat.amount(totals.sgstAmount),
                ),
              ] else
                _totalRow(
                  totals.igstPct > 0
                      ? 'IGST (${totals.igstPct.toStringAsFixed(1)}%)'
                      : 'IGST',
                  AppFormat.amount(totals.igstAmount),
                ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text(
                  'Round Off',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                ListenableBuilder(
                  listenable: _roundOffToggleFocus,
                  builder: (_, _) {
                    final focused = _roundOffToggleFocus.hasFocus;
                    return Focus(
                      focusNode: _roundOffToggleFocus,
                      child: InkWell(
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(10),
                        onTap: _toggleRoundOffMode,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _autoRoundOff
                                ? scheme.primaryContainer
                                : scheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: focused
                                  ? scheme.primary
                                  : Colors.transparent,
                              width: focused ? 1.8 : 1,
                            ),
                          ),
                          child: Text(
                            _autoRoundOff ? 'AUTO' : 'MANUAL',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _autoRoundOff
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const Spacer(),
                if (_autoRoundOff)
                  Text(
                    AppFormat.plain2(totals.roundOff),
                    style: AppTheme.moneyStyle(context, fontSize: 14),
                  )
                else
                  SizedBox(
                    width: 92,
                    child: TextFormField(
                      controller: _roundOffCtrl,
                      focusNode: _roundOffInputFocus,
                      textAlign: TextAlign.right,
                      onChanged: (_) => setState(() => _dirty = true),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^-?\d*\.?\d{0,2}'),
                        ),
                      ],
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1),
            ),
            Row(
              children: [
                const Text(
                  'Grand Total',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                ),
                const Spacer(),
                Text(
                  AppFormat.rupee(totals.grandTotal),
                  style: AppTheme.moneyStyle(
                    context,
                    bold: true,
                    fontSize: 21,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _totalRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 14)),
          const Spacer(),
          Text(value, style: AppTheme.moneyStyle(context, fontSize: 14)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FOCUSABLE INPUT BOX & 1-CLICK BINARY TOGGLE
// ─────────────────────────────────────────────────────────────────────────────
class _FocusableFieldBox extends StatelessWidget {
  final FocusNode focusNode;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final Widget? suffix;

  const _FocusableFieldBox({
    required this.focusNode,
    required this.label,
    required this.onTap,
    required this.child,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: focusNode,
      builder: (_, _) {
        final focused = focusNode.hasFocus;
        return Focus(
          focusNode: focusNode,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () {
                focusNode.requestFocus();
                onTap();
              },
              child: InputDecorator(
                isFocused: focused,
                decoration: InputDecoration(
                  labelText: label,
                  labelStyle: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  filled: focused,
                  fillColor: focused
                      ? scheme.primaryContainer.withValues(alpha: 0.25)
                      : null,
                  suffixIcon: suffix,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BinaryToggleField extends StatelessWidget {
  final FocusNode focusNode;
  final String label;
  final String firstLabel;
  final String secondLabel;
  final bool firstSelected;
  final VoidCallback onSelectFirst;
  final VoidCallback onSelectSecond;

  const _BinaryToggleField({
    required this.focusNode,
    required this.label,
    required this.firstLabel,
    required this.secondLabel,
    required this.firstSelected,
    required this.onSelectFirst,
    required this.onSelectSecond,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: focusNode,
      builder: (_, _) {
        final focused = focusNode.hasFocus;
        return Focus(
          focusNode: focusNode,
          child: InputDecorator(
            isFocused: focused,
            decoration: InputDecoration(
              labelText: label,
              labelStyle: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
              floatingLabelBehavior: FloatingLabelBehavior.always,
              contentPadding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
              constraints: const BoxConstraints(minHeight: 48),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _segment(
                    context,
                    label: firstLabel,
                    selected: firstSelected,
                    onTap: onSelectFirst,
                    scheme: scheme,
                  ),
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: _segment(
                    context,
                    label: secondLabel,
                    selected: !firstSelected,
                    onTap: onSelectSecond,
                    scheme: scheme,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _segment(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
    required ColorScheme scheme,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: selected
                  ? scheme.onPrimaryContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
