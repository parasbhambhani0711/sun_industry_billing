import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/indian_states.dart';
import '../../core/responsive.dart';
import '../../models/company.dart';
import '../../models/party.dart';

class PartySaveResult {
  final Party party;
  final OpeningBalance? openingBalance;

  const PartySaveResult(this.party, this.openingBalance);
}

class PartiesScreen extends StatefulWidget {
  final Company company;
  final FinancialYear fy;

  const PartiesScreen({super.key, required this.company, required this.fy});

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> {
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  String _groupFilter = 'all'; // 'all' | 'debtor' | 'creditor' | 'both'
  int _loadSeq = 0;

  List<Party> _parties = [];
  Map<String, OpeningBalance> _openingMap = {};

  @override
  void initState() {
    super.initState();
    _load(notifyStart: false);
  }

  @override
  void didUpdateWidget(covariant PartiesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.company.id != widget.company.id ||
        oldWidget.fy.id != widget.fy.id) {
      _parties = [];
      _openingMap = {};
      _loading = true;
      _error = null;
      _load(notifyStart: false);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool notifyStart = true}) async {
    final seq = ++_loadSeq;
    final companyId = widget.company.id;
    final fyId = widget.fy.id;

    if (notifyStart && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final client = Supabase.instance.client;
      final results = await Future.wait([
        client
            .from('parties')
            .select()
            .eq('company_id', companyId)
            .order('name'),
        client
            .from('party_opening_balances')
            .select()
            .eq('company_id', companyId)
            .eq('fy_id', fyId),
      ]);

      final parties = (results[0] as List)
          .map((e) => Party.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      final openMap = <String, OpeningBalance>{};
      for (final row in (results[1] as List)) {
        final ob = OpeningBalance.fromJson(
          Map<String, dynamic>.from(row as Map),
        );
        openMap[ob.partyId] = ob;
      }

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _parties = parties;
        _openingMap = openMap;
        _loading = false;
      });
    } on PostgrestException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      final msg = e.code == '42703'
          ? 'Missing company_id column on parties table. Run the Supabase SQL migration first.'
          : e.message;
      setState(() {
        _error = msg;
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
    final q = _searchCtrl.text.trim().toLowerCase();
    return _parties.where((p) {
      if (_groupFilter != 'all' && p.groupType != _groupFilter) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.alias ?? '').toLowerCase().contains(q) ||
          (p.city ?? '').toLowerCase().contains(q) ||
          (p.gstin ?? '').toLowerCase().contains(q) ||
          (p.bankName ?? '').toLowerCase().contains(q) ||
          (p.phone ?? '').toLowerCase().contains(q) ||
          p.stateName.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openForm([Party? party]) async {
    final result = await PartyFormSheet.show(
      context,
      company: widget.company,
      fy: widget.fy,
      party: party,
      initialBalance: party != null ? _openingMap[party.id] : null,
    );
    if (result == null || !mounted) return;

    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          party == null
              ? 'Added "${result.party.name}"'
              : 'Updated "${result.party.name}"',
        ),
      ),
    );
  }

  Future<void> _deleteParty(Party party) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Party?'),
        content: Text(
          'Delete "${party.name}" permanently?\n'
          'Opening balance entries for this party will also be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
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

    if (confirmed != true || !mounted) return;

    try {
      await Supabase.instance.client
          .from('parties')
          .delete()
          .eq('id', party.id)
          .eq('company_id', widget.company.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Deleted "${party.name}"')));
      await _load();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      final details = (e.details ?? '').toString().toLowerCase();
      final msg = e.code == '23503'
          ? (details.contains('opening')
                ? 'Cannot delete "${party.name}" because opening balance entries still reference it.'
                : 'Cannot delete "${party.name}" because invoices or payments exist for it.')
          : e.message;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  String _taxBadgeText(Party party) =>
      party.stateCode == widget.company.stateCode ? 'CGST+SGST' : 'IGST';

  @override
  Widget build(BuildContext context) {
    final isCompact = Responsive.isCompact(context);
    final scheme = Theme.of(context).colorScheme;
    final items = _filtered;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: isCompact
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add Party'),
            )
          : null,
      body: Padding(
        padding: EdgeInsets.all(isCompact ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header & Actions
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Parties',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${widget.company.name} · ${_parties.length} total · Opening balances for FY ${widget.fy.label}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh from Supabase',
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
                if (!isCompact) ...[
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _openForm(),
                    icon: const Icon(Icons.person_add_alt_1, size: 18),
                    label: const Text('Add Party'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            // Search + Group Filter
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: isCompact ? double.infinity : 320,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search party, city, GSTIN, or bank...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            ),
                    ),
                  ),
                ),
                for (final entry in const [
                  ('all', 'All'),
                  ('debtor', 'Debtors'),
                  ('creditor', 'Creditors'),
                  ('both', 'Both'),
                ])
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: _groupFilter == entry.$1,
                    onSelected: (_) => setState(() => _groupFilter = entry.$1),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            // Body
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? _ErrorState(message: _error!, onRetry: _load)
                  : items.isEmpty
                  ? _EmptyState(
                      icon: Icons.people_outline,
                      title: _parties.isEmpty
                          ? 'No parties added yet'
                          : 'No matching parties',
                      subtitle: _parties.isEmpty
                          ? 'Add buyers, suppliers, or bank accounts like Axis Bank for ${widget.company.name}.'
                          : 'Try a different search or filter.',
                      actionLabel: _parties.isEmpty ? 'Add First Party' : null,
                      onAction: _parties.isEmpty ? () => _openForm() : null,
                    )
                  : isCompact
                  ? _buildMobileList(items)
                  : _buildDesktopTable(items),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileList(List<Party> items) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return ListView.separated(
      padding: EdgeInsets.only(bottom: 84 + bottomInset),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final party = items[index];
        final ob = _openingMap[party.id];
        final sameState = party.stateCode == widget.company.stateCode;

        return Card(
          child: InkWell(
            onTap: () => _openForm(party),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          party.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'edit') _openForm(party);
                          if (v == 'delete') _deleteParty(party);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ],
                  ),
                  Text(
                    [
                      if ((party.city ?? '').isNotEmpty) party.city!,
                      party.stateName,
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if ((party.gstin ?? '').isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'GSTIN: ${party.gstin}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (party.hasBankDetails) ...[
                    const SizedBox(height: 3),
                    Text(
                      [
                        party.bankName,
                        if ((party.bankAccountNo ?? '').isNotEmpty)
                          'A/c ${party.bankAccountNo}',
                      ].whereType<String>().join(' · '),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _SmallPill(label: party.groupShort),
                      const SizedBox(width: 6),
                      _SmallPill(
                        label: _taxBadgeText(party),
                        accent: !sameState,
                      ),
                      const Spacer(),
                      Text(
                        ob != null && ob.amount > 0
                            ? 'Op: ${AppFormat.balance(ob.amount, ob.dcType)}'
                            : 'Op: 0.00',
                        style: AppTheme.moneyStyle(
                          context,
                          bold: ob != null && ob.amount > 0,
                          fontSize: 12.5,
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

  Widget _buildDesktopTable(List<Party> items) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.vertical,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                columnSpacing: 20,
                columns: [
                  const DataColumn(label: Text('Party Name')),
                  const DataColumn(label: Text('Group')),
                  const DataColumn(label: Text('City / State')),
                  const DataColumn(label: Text('GSTIN')),
                  const DataColumn(label: Text('Tax')),
                  const DataColumn(label: Text('Bank Details')),
                  DataColumn(
                    numeric: true,
                    label: Text('Opening (${widget.fy.label})'),
                  ),
                  const DataColumn(label: Text('Actions')),
                ],
                rows: items.map((party) {
                  final ob = _openingMap[party.id];
                  final sameState = party.stateCode == widget.company.stateCode;

                  return DataRow(
                    cells: [
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              party.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if ((party.phone ?? '').isNotEmpty)
                              Text(
                                party.phone!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                        onTap: () => _openForm(party),
                      ),
                      DataCell(Text(party.groupShort)),
                      DataCell(
                        Text(
                          [
                            if ((party.city ?? '').isNotEmpty) party.city!,
                            '${party.stateCode}-${party.stateName}',
                          ].join(', '),
                        ),
                      ),
                      DataCell(Text(party.gstin ?? '—')),
                      DataCell(
                        _SmallPill(
                          label: _taxBadgeText(party),
                          accent: !sameState,
                        ),
                      ),
                      DataCell(
                        Text(
                          party.hasBankDetails
                              ? [party.bankName, party.bankAccountNo]
                                    .where((e) => e != null && e.isNotEmpty)
                                    .join(' · ')
                              : '—',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DataCell(
                        Text(
                          ob != null && ob.amount > 0
                              ? AppFormat.balance(ob.amount, ob.dcType)
                              : '0.00',
                          style: AppTheme.moneyStyle(
                            context,
                            bold: ob != null && ob.amount > 0,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit Party',
                              icon: const Icon(Icons.edit_outlined, size: 19),
                              onPressed: () => _openForm(party),
                            ),
                            IconButton(
                              tooltip: 'Delete Party',
                              icon: Icon(
                                Icons.delete_outline,
                                size: 19,
                                color: scheme.error,
                              ),
                              onPressed: () => _deleteParty(party),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable Add/Edit Party form — opens as a Dialog on desktop/tablet
/// and a full-height Bottom Sheet on mobile.
class PartyFormSheet extends StatefulWidget {
  final Company company;
  final FinancialYear fy;
  final Party? party;
  final OpeningBalance? initialBalance;

  const PartyFormSheet({
    super.key,
    required this.company,
    required this.fy,
    this.party,
    this.initialBalance,
  });

  static Future<PartySaveResult?> show(
    BuildContext context, {
    required Company company,
    required FinancialYear fy,
    Party? party,
    OpeningBalance? initialBalance,
  }) {
    final isCompact = Responsive.isCompact(context);
    if (isCompact) {
      return showModalBottomSheet<PartySaveResult>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => PartyFormSheet(
          company: company,
          fy: fy,
          party: party,
          initialBalance: initialBalance,
        ),
      );
    }

    return showDialog<PartySaveResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660, maxHeight: 740),
          child: PartyFormSheet(
            company: company,
            fy: fy,
            party: party,
            initialBalance: initialBalance,
          ),
        ),
      ),
    );
  }

  @override
  State<PartyFormSheet> createState() => _PartyFormSheetState();
}

class _PartyFormSheetState extends State<PartyFormSheet> {
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  // Prevents duplicate party inserts if opening-balance save fails and user retries.
  Party? _persistedParty;

  late final _nameCtrl = TextEditingController(text: widget.party?.name ?? '');
  late final _aliasCtrl = TextEditingController(
    text: widget.party?.alias ?? '',
  );
  late final _cityCtrl = TextEditingController(text: widget.party?.city ?? '');
  late final _addressCtrl = TextEditingController(
    text: widget.party?.address ?? '',
  );
  late final _phoneCtrl = TextEditingController(
    text: widget.party?.phone ?? '',
  );
  late final _gstinCtrl = TextEditingController(
    text: widget.party?.gstin ?? '',
  );
  late final _panCtrl = TextEditingController(text: widget.party?.pan ?? '');

  late final _bankNameCtrl = TextEditingController(
    text: widget.party?.bankName ?? '',
  );
  late final _bankAccCtrl = TextEditingController(
    text: widget.party?.bankAccountNo ?? '',
  );
  late final _bankIfscCtrl = TextEditingController(
    text: widget.party?.bankIfsc ?? '',
  );
  late final _bankBranchCtrl = TextEditingController(
    text: widget.party?.bankBranch ?? '',
  );

  late final _openingCtrl = TextEditingController(
    text: (widget.initialBalance != null && widget.initialBalance!.amount > 0)
        ? AppFormat.plain2(widget.initialBalance!.amount)
        : '',
  );

  late String _groupType = widget.party?.groupType ?? 'debtor';
  late String _stateCode = widget.party?.stateCode ?? widget.company.stateCode;
  late String _dcType = widget.initialBalance?.dcType ?? 'DB';

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _aliasCtrl,
      _cityCtrl,
      _addressCtrl,
      _phoneCtrl,
      _gstinCtrl,
      _panCtrl,
      _bankNameCtrl,
      _bankAccCtrl,
      _bankIfscCtrl,
      _bankBranchCtrl,
      _openingCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onGstinChanged(String value) {
    final trimmed = value.trim();
    if (trimmed.length >= 2) {
      final matched = IndianStates.tryByCode(trimmed.substring(0, 2));
      if (matched != null && matched.code != _stateCode) {
        setState(() => _stateCode = matched.code);
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final client = Supabase.instance.client;
      final state = IndianStates.byCode(_stateCode);
      final existingPartyId = widget.party?.id ?? _persistedParty?.id;

      final draft = Party(
        id: existingPartyId ?? '',
        name: _nameCtrl.text.trim(),
        alias: AppFormat.nullIfBlank(_aliasCtrl.text),
        groupType: _groupType,
        address: AppFormat.nullIfBlank(_addressCtrl.text),
        city: AppFormat.nullIfBlank(_cityCtrl.text)?.toUpperCase(),
        stateName: state.name,
        stateCode: state.code,
        gstin: AppFormat.nullIfBlank(_gstinCtrl.text)?.toUpperCase(),
        pan: AppFormat.nullIfBlank(_panCtrl.text)?.toUpperCase(),
        phone: AppFormat.nullIfBlank(_phoneCtrl.text),
        bankName: AppFormat.nullIfBlank(_bankNameCtrl.text)?.toUpperCase(),
        bankAccountNo: AppFormat.nullIfBlank(_bankAccCtrl.text),
        bankIfsc: AppFormat.nullIfBlank(_bankIfscCtrl.text)?.toUpperCase(),
        bankBranch: AppFormat.nullIfBlank(_bankBranchCtrl.text),
      );

      final Map<String, dynamic> savedPartyRow;
      if (existingPartyId == null) {
        final insertPayload = <String, dynamic>{
          ...draft.toPayload(),
          'company_id': widget.company.id,
        };
        savedPartyRow = await client
            .from('parties')
            .insert(insertPayload)
            .select()
            .single();
      } else {
        final updatePayload = <String, dynamic>{
          ...draft.toPayload(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }..remove('company_id');
        savedPartyRow = await client
            .from('parties')
            .update(updatePayload)
            .eq('id', existingPartyId)
            .eq('company_id', widget.company.id)
            .select()
            .single();
      }

      final savedParty = Party.fromJson(
        Map<String, dynamic>.from(savedPartyRow),
      );
      _persistedParty = savedParty;

      // Save opening balance for active company + FY (version-safe select -> update/insert)
      final openingAmount = double.tryParse(_openingCtrl.text.trim()) ?? 0.0;
      OpeningBalance? savedOb;

      final existingOb = await client
          .from('party_opening_balances')
          .select('id')
          .eq('company_id', widget.company.id)
          .eq('fy_id', widget.fy.id)
          .eq('party_id', savedParty.id)
          .maybeSingle();

      if (openingAmount > 0) {
        final payload = {
          'company_id': widget.company.id,
          'fy_id': widget.fy.id,
          'party_id': savedParty.id,
          'amount': double.parse(openingAmount.toStringAsFixed(2)),
          'dc_type': _dcType,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };

        final Map<String, dynamic> obRow;
        if (existingOb != null) {
          obRow = await client
              .from('party_opening_balances')
              .update(payload)
              .eq('id', existingOb['id'] as String)
              .select()
              .single();
        } else {
          obRow = await client
              .from('party_opening_balances')
              .insert(payload)
              .select()
              .single();
        }
        savedOb = OpeningBalance.fromJson(Map<String, dynamic>.from(obRow));
      } else if (existingOb != null) {
        await client
            .from('party_opening_balances')
            .delete()
            .eq('id', existingOb['id'] as String);
      }

      if (!mounted) return;
      Navigator.pop(context, PartySaveResult(savedParty, savedOb));
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = switch (e.code) {
        '42703' => 'Missing company_id column on parties table. Run the Supabase SQL migration first.',
        '23505' => 'A party with the same unique name or GSTIN already exists. Check your table unique constraints include company_id.',
        _ => 'Could not save party: ${e.message}',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save party: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sameState = _stateCode == widget.company.stateCode;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.party == null ? 'Add New Party' : 'Edit Party',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${widget.company.name} · FY ${widget.fy.label}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Scrollable Form
          Flexible(
            child: Form(
              key: _formKey,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(20),
                children: [
                  const _SectionLabel('Basic Details'),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _nameCtrl,
                    autofocus: widget.party == null,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Party / Account Name *',
                      hintText: 'e.g. S.K ELECTRICALS or AXIS BANK',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter party name'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _aliasCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Alias / Short',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _groupType,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Account Group',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'debtor',
                              child: Text('Sundry Debtors'),
                            ),
                            DropdownMenuItem(
                              value: 'creditor',
                              child: Text('Sundry Creditors'),
                            ),
                            DropdownMenuItem(
                              value: 'both',
                              child: Text('Debtor & Creditor'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _groupType = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _cityCtrl,
                          inputFormatters: [UpperCaseTextFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'City',
                            hintText: 'e.g. RAIPUR',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(labelText: 'Phone'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _gstinCtrl,
                    inputFormatters: [
                      UpperCaseTextFormatter(),
                      LengthLimitingTextInputFormatter(15),
                    ],
                    onChanged: _onGstinChanged,
                    decoration: const InputDecoration(
                      labelText: 'GSTIN No.',
                      hintText: '15-char GSTIN (auto-picks State)',
                    ),
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isNotEmpty && t.length != 15) {
                        return 'GSTIN must be 15 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('state_$_stateCode'),
                    initialValue: _stateCode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'State (Place of Supply)',
                    ),
                    items: IndianStates.all
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.code,
                            child: Text(
                              s.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _stateCode = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _SmallPill(
                      label: sameState
                          ? 'Same state as ${widget.company.code} → CGST + SGST'
                          : 'Inter-state from ${widget.company.code} → IGST',
                      accent: !sameState,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _panCtrl,
                          inputFormatters: [
                            UpperCaseTextFormatter(),
                            LengthLimitingTextInputFormatter(10),
                          ],
                          decoration: const InputDecoration(labelText: 'PAN'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Address'),
                  ),
                  const SizedBox(height: 20),
                  const _SectionLabel('Bank Account Details (Optional)'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _bankNameCtrl,
                          inputFormatters: [UpperCaseTextFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Bank Name',
                            hintText: 'e.g. AXIS BANK',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _bankBranchCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Branch',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _bankAccCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Account No.',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _bankIfscCtrl,
                          inputFormatters: [
                            UpperCaseTextFormatter(),
                            LengthLimitingTextInputFormatter(11),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'IFSC Code',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _SectionLabel('Opening Balance (FY ${widget.fy.label})'),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _openingCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,2}'),
                            ),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Amount',
                            prefixText: '₹ ',
                            hintText: '0.00',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'DB', label: Text('DB')),
                          ButtonSegment(value: 'CR', label: Text('CR')),
                        ],
                        selected: {_dcType},
                        onSelectionChanged: (s) =>
                            setState(() => _dcType = s.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'DB = amount receivable from party · CR = amount payable to party',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          // Footer Actions
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check, size: 18),
                  label: Text(_saving ? 'Saving...' : 'Save Party'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11.5,
        letterSpacing: 0.9,
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

class _SmallPill extends StatelessWidget {
  final String label;
  final bool accent;

  const _SmallPill({required this.label, this.accent = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: accent ? scheme.primaryContainer : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: accent
              ? scheme.primary.withValues(alpha: 0.35)
              : scheme.outlineVariant,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: accent ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Failed to load data',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                SelectableText(message, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: scheme.primary.withValues(alpha: 0.7)),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
