import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/responsive.dart';
import '../../models/product.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  List<Product> _products = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await Supabase.instance.client
          .from('products')
          .select()
          .order('name');

      if (!mounted) return;
      setState(() {
        _products = (rows as List)
            .map((e) => Product.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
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

  List<Product> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _products;
    return _products
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              (p.hsnCode ?? '').toLowerCase().contains(q),
        )
        .toList();
  }

  Future<void> _openForm([Product? product]) async {
    final saved = await ProductFormSheet.show(context, product: product);
    if (saved == null || !mounted) return;

    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          product == null ? 'Added "${saved.name}"' : 'Updated "${saved.name}"',
        ),
      ),
    );
  }

  Future<void> _deleteProduct(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Product?'),
        content: Text(
          'Delete "${product.name}" from the catalog?\n'
          'Existing saved invoices will keep their item text unchanged.',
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
          .from('products')
          .delete()
          .eq('id', product.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Deleted "${product.name}"')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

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
              icon: const Icon(Icons.add),
              label: const Text('Add Product'),
            )
          : null,
      body: Padding(
        padding: EdgeInsets.all(isCompact ? 12 : 20),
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
                        'Products',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${_products.length} catalog items · Quick-pick master for billing (no stock tracking)',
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
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Product'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: isCompact ? double.infinity : 320,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: isCompact ? double.infinity : 320,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search product name or HSN...',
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
              ),
            ),
            const SizedBox(height: 14),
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
                              FilledButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry'),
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
                          Icon(
                            Icons.inventory_2_outlined,
                            size: 46,
                            color: scheme.primary.withValues(alpha: 0.7),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _products.isEmpty
                                ? 'No products added yet'
                                : 'No matching products',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _products.isEmpty
                                ? 'Add items like CEILING ROSE or SKP to auto-fill HSN, rate & GST while billing.'
                                : 'Try a different keyword.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          if (_products.isEmpty) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => _openForm(),
                              icon: const Icon(Icons.add),
                              label: const Text('Add First Product'),
                            ),
                          ],
                        ],
                      ),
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

  Widget _buildMobileList(List<Product> items) {
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 84),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final p = items[index];
        return Card(
          child: InkWell(
            onTap: () => _openForm(p),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if ((p.hsnCode ?? '').isNotEmpty)
                              'HSN: ${p.hsnCode}',
                            if ((p.unit ?? '').isNotEmpty) 'Unit: ${p.unit}',
                            'GST: ${p.defaultGstPct.toStringAsFixed(1)}%',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    AppFormat.rupee(p.defaultRate),
                    style: AppTheme.moneyStyle(
                      context,
                      bold: true,
                      fontSize: 14,
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'edit') _openForm(p);
                      if (v == 'delete') _deleteProduct(p);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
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

  Widget _buildDesktopTable(List<Product> items) {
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
                columnSpacing: 24,
                columns: const [
                  DataColumn(label: Text('Product Name')),
                  DataColumn(label: Text('HSN / SAC')),
                  DataColumn(label: Text('Unit')),
                  DataColumn(numeric: true, label: Text('Default Rate')),
                  DataColumn(numeric: true, label: Text('GST %')),
                  DataColumn(label: Text('Actions')),
                ],
                rows: items.map((p) {
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          p.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        onTap: () => _openForm(p),
                      ),
                      DataCell(Text(p.hsnCode ?? '—')),
                      DataCell(Text(p.unit ?? '—')),
                      DataCell(
                        Text(
                          AppFormat.amount(p.defaultRate),
                          style: AppTheme.moneyStyle(context, bold: true),
                        ),
                      ),
                      DataCell(
                        Text(
                          '${p.defaultGstPct.toStringAsFixed(1)}%',
                          style: AppTheme.moneyStyle(context),
                        ),
                      ),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit Product',
                              icon: const Icon(Icons.edit_outlined, size: 19),
                              onPressed: () => _openForm(p),
                            ),
                            IconButton(
                              tooltip: 'Delete Product',
                              icon: Icon(
                                Icons.delete_outline,
                                size: 19,
                                color: scheme.error,
                              ),
                              onPressed: () => _deleteProduct(p),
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

/// Reusable Add/Edit Product form — Dialog on desktop, Bottom Sheet on mobile.
class ProductFormSheet extends StatefulWidget {
  final Product? product;

  const ProductFormSheet({super.key, this.product});

  static Future<Product?> show(BuildContext context, {Product? product}) {
    final isCompact = Responsive.isCompact(context);
    if (isCompact) {
      return showModalBottomSheet<Product>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => ProductFormSheet(product: product),
      );
    }

    return showDialog<Product>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: ProductFormSheet(product: product),
        ),
      ),
    );
  }

  @override
  State<ProductFormSheet> createState() => _ProductFormSheetState();
}

class _ProductFormSheetState extends State<ProductFormSheet> {
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;

  late final _nameCtrl = TextEditingController(
    text: widget.product?.name ?? '',
  );
  late final _hsnCtrl = TextEditingController(
    text: widget.product?.hsnCode ?? '',
  );
  late final _unitCtrl = TextEditingController(
    text: widget.product?.unit ?? '',
  );
  late final _rateCtrl = TextEditingController(
    text: (widget.product != null && widget.product!.defaultRate > 0)
        ? AppFormat.plain2(widget.product!.defaultRate)
        : '',
  );
  late final _gstCtrl = TextEditingController(
    text: _formatGst(widget.product?.defaultGstPct ?? 18),
  );

  static String _formatGst(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hsnCtrl.dispose();
    _unitCtrl.dispose();
    _rateCtrl.dispose();
    _gstCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final client = Supabase.instance.client;
      final draft = Product(
        id: widget.product?.id ?? '',
        name: _nameCtrl.text,
        hsnCode: AppFormat.nullIfBlank(_hsnCtrl.text),
        unit: AppFormat.nullIfBlank(_unitCtrl.text)?.toUpperCase(),
        defaultRate: double.tryParse(_rateCtrl.text.trim()) ?? 0,
        defaultGstPct: double.tryParse(_gstCtrl.text.trim()) ?? 18,
      );

      final Map<String, dynamic> row;
      if (widget.product == null) {
        row = await client
            .from('products')
            .insert(draft.toPayload())
            .select()
            .single();
      } else {
        row = await client
            .from('products')
            .update(draft.toPayload())
            .eq('id', widget.product!.id)
            .select()
            .single();
      }

      if (!mounted) return;
      Navigator.pop(context, Product.fromJson(Map<String, dynamic>.from(row)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save product: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final currentGst = double.tryParse(_gstCtrl.text.trim());

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.product == null ? 'Add New Product' : 'Edit Product',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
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
          Flexible(
            child: Form(
              key: _formKey,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(20),
                children: [
                  TextFormField(
                    controller: _nameCtrl,
                    autofocus: widget.product == null,
                    inputFormatters: [UpperCaseTextFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Product Name *',
                      hintText: 'e.g. CEILING ROSE',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter product name'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _hsnCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'HSN / SAC Code',
                            hintText: 'e.g. 8536',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _unitCtrl,
                          inputFormatters: [UpperCaseTextFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Unit',
                            hintText: 'e.g. PCS, NOS, BOX',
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
                          controller: _rateCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,2}'),
                            ),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Default Rate',
                            prefixText: '₹ ',
                            hintText: '0.00',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _gstCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,2}'),
                            ),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Default GST %',
                            suffixText: '%',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [0, 5, 12, 18, 28].map((rate) {
                      return ChoiceChip(
                        label: Text('$rate%'),
                        selected: currentGst == rate.toDouble(),
                        onSelected: (_) => setState(() {
                          _gstCtrl.text = '$rate';
                        }),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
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
                  label: Text(_saving ? 'Saving...' : 'Save Product'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
