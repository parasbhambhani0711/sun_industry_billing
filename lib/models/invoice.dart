import '../core/formatters.dart';

/// Formats a DateTime strictly using local year/month/day so IST (+05:30)
/// never shifts a Postgres `date` column backward by a day.
String sqlDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

class InvoiceItem {
  final String? id;
  final String? invoiceId;
  final String? productId;
  final int srNo;
  final String productNameSnap;
  final String? hsnSnap;
  final String? unitSnap;
  final double qty;
  final double rate;
  final double lineAmount;
  final double discountPct;
  final double discountAmount;
  final double gstPct;
  final double taxableAmount;
  final double taxAmount;

  const InvoiceItem({
    this.id,
    this.invoiceId,
    this.productId,
    required this.srNo,
    required this.productNameSnap,
    this.hsnSnap,
    this.unitSnap,
    required this.qty,
    required this.rate,
    required this.lineAmount,
    required this.discountPct,
    required this.discountAmount,
    required this.gstPct,
    required this.taxableAmount,
    required this.taxAmount,
  });

  InvoiceItem copyWith({
    String? id,
    String? invoiceId,
    int? srNo,
    double? lineAmount,
    double? discountAmount,
    double? taxableAmount,
    double? taxAmount,
  }) => InvoiceItem(
    id: id ?? this.id,
    invoiceId: invoiceId ?? this.invoiceId,
    productId: productId,
    srNo: srNo ?? this.srNo,
    productNameSnap: productNameSnap,
    hsnSnap: hsnSnap,
    unitSnap: unitSnap,
    qty: qty,
    rate: rate,
    lineAmount: lineAmount ?? this.lineAmount,
    discountPct: discountPct,
    discountAmount: discountAmount ?? this.discountAmount,
    gstPct: gstPct,
    taxableAmount: taxableAmount ?? this.taxableAmount,
    taxAmount: taxAmount ?? this.taxAmount,
  );

  factory InvoiceItem.fromJson(Map<String, dynamic> json) => InvoiceItem(
    id: json['id'] as String?,
    invoiceId: json['invoice_id'] as String?,
    productId: json['product_id'] as String?,
    srNo: (json['sr_no'] as num?)?.toInt() ?? 1,
    productNameSnap: (json['product_name_snap'] as String?) ?? '',
    hsnSnap: json['hsn_snap'] as String?,
    unitSnap: json['unit_snap'] as String?,
    qty: AppFormat.parseNum(json['qty']),
    rate: AppFormat.parseNum(json['rate']),
    lineAmount: AppFormat.parseNum(json['line_amount']),
    discountPct: AppFormat.parseNum(json['discount_pct']),
    discountAmount: AppFormat.parseNum(json['discount_amount']),
    gstPct: AppFormat.parseNum(json['gst_pct'], 18),
    taxableAmount: AppFormat.parseNum(json['taxable_amount']),
    taxAmount: AppFormat.parseNum(json['tax_amount']),
  );

  Map<String, dynamic> toInsertPayload(String targetInvoiceId) => {
    'invoice_id': targetInvoiceId,
    'product_id': productId,
    'sr_no': srNo,
    'product_name_snap': productNameSnap.trim(),
    'hsn_snap': hsnSnap,
    'unit_snap': unitSnap,
    'qty': InvoiceMath.round3(qty),
    'rate': InvoiceMath.round2(rate),
    'line_amount': InvoiceMath.round2(lineAmount),
    'discount_pct': InvoiceMath.round2(discountPct),
    'discount_amount': InvoiceMath.round2(discountAmount),
    'gst_pct': InvoiceMath.round2(gstPct),
    'taxable_amount': InvoiceMath.round2(taxableAmount),
    'tax_amount': InvoiceMath.round2(taxAmount),
  };
}

class Invoice {
  final String id;
  final String companyId;
  final String fyId;
  final String partyId;
  final String invoiceType; // 'sale' | 'purchase'
  final String paymentMode; // 'debit' | 'cash'
  final String docType; // 'Tax Invoice' | 'Bill of Supply'
  final String taxMode; // 'igst' | 'cgst_sgst'
  final String invoiceNo;
  final int? salesSeq;
  final DateTime invoiceDate;
  final String? docNo;
  final DateTime? docDate;
  final int? casesCount;
  final String partyNameSnap;
  final String? partyAddressSnap;
  final String? partyCitySnap;
  final String? partyGstinSnap;
  final String placeOfSupplySnap;
  final double subtotal;
  final double discountAmount;
  final double taxableAmount;
  final double cgstPct;
  final double sgstPct;
  final double igstPct;
  final double cgstAmount;
  final double sgstAmount;
  final double igstAmount;
  final double roundOff;
  final double grandTotal;
  final String? note;
  final bool isCancelled;

  const Invoice({
    required this.id,
    required this.companyId,
    required this.fyId,
    required this.partyId,
    required this.invoiceType,
    required this.paymentMode,
    required this.docType,
    required this.taxMode,
    required this.invoiceNo,
    this.salesSeq,
    required this.invoiceDate,
    this.docNo,
    this.docDate,
    this.casesCount,
    required this.partyNameSnap,
    this.partyAddressSnap,
    this.partyCitySnap,
    this.partyGstinSnap,
    required this.placeOfSupplySnap,
    required this.subtotal,
    required this.discountAmount,
    required this.taxableAmount,
    required this.cgstPct,
    required this.sgstPct,
    required this.igstPct,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.igstAmount,
    required this.roundOff,
    required this.grandTotal,
    this.note,
    required this.isCancelled,
  });

  bool get isSale => invoiceType == 'sale';
  bool get isIgst => taxMode == 'igst';
  double get totalTax =>
      InvoiceMath.round2(cgstAmount + sgstAmount + igstAmount);

  factory Invoice.fromJson(Map<String, dynamic> json) => Invoice(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    fyId: json['fy_id'] as String,
    partyId: json['party_id'] as String,
    invoiceType: (json['invoice_type'] as String?) ?? 'sale',
    paymentMode: (json['payment_mode'] as String?) ?? 'debit',
    docType: (json['doc_type'] as String?) ?? 'Tax Invoice',
    taxMode: (json['tax_mode'] as String?) ?? 'igst',
    invoiceNo: (json['invoice_no'] as String?) ?? '',
    salesSeq: (json['sales_seq'] as num?)?.toInt(),
    invoiceDate: DateTime.parse(json['invoice_date'] as String),
    docNo: json['doc_no'] as String?,
    docDate: json['doc_date'] != null
        ? DateTime.parse(json['doc_date'] as String)
        : null,
    casesCount: (json['cases_count'] as num?)?.toInt(),
    partyNameSnap: (json['party_name_snap'] as String?) ?? '',
    partyAddressSnap: json['party_address_snap'] as String?,
    partyCitySnap: json['party_city_snap'] as String?,
    partyGstinSnap: json['party_gstin_snap'] as String?,
    placeOfSupplySnap: (json['place_of_supply_snap'] as String?) ?? '',
    subtotal: AppFormat.parseNum(json['subtotal']),
    discountAmount: AppFormat.parseNum(json['discount_amount']),
    taxableAmount: AppFormat.parseNum(json['taxable_amount']),
    cgstPct: AppFormat.parseNum(json['cgst_pct']),
    sgstPct: AppFormat.parseNum(json['sgst_pct']),
    igstPct: AppFormat.parseNum(json['igst_pct']),
    cgstAmount: AppFormat.parseNum(json['cgst_amount']),
    sgstAmount: AppFormat.parseNum(json['sgst_amount']),
    igstAmount: AppFormat.parseNum(json['igst_amount']),
    roundOff: AppFormat.parseNum(json['round_off']),
    grandTotal: AppFormat.parseNum(json['grand_total']),
    note: json['note'] as String?,
    isCancelled: (json['is_cancelled'] as bool?) ?? false,
  );
}

class InvoiceTotals {
  final List<InvoiceItem> items;
  final double subtotal;
  final double discountAmount;
  final double taxableAmount;
  final double cgstPct;
  final double sgstPct;
  final double igstPct;
  final double cgstAmount;
  final double sgstAmount;
  final double igstAmount;
  final double rawTotal;
  final double roundOff;
  final double grandTotal;

  const InvoiceTotals({
    required this.items,
    required this.subtotal,
    required this.discountAmount,
    required this.taxableAmount,
    required this.cgstPct,
    required this.sgstPct,
    required this.igstPct,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.igstAmount,
    required this.rawTotal,
    required this.roundOff,
    required this.grandTotal,
  });

  double get totalTax =>
      InvoiceMath.round2(cgstAmount + sgstAmount + igstAmount);
}

class InvoiceMath {
  static double round2(double v) {
    final eps = v >= 0 ? 1e-9 : -1e-9;
    final r = double.parse((v + eps).toStringAsFixed(2));
    return r == 0 ? 0.0 : r;
  }

  static double round3(double v) {
    final eps = v >= 0 ? 1e-9 : -1e-9;
    final r = double.parse((v + eps).toStringAsFixed(3));
    return r == 0 ? 0.0 : r;
  }

  static InvoiceItem computeItem({
    String? id,
    String? invoiceId,
    String? productId,
    required int srNo,
    required String productNameSnap,
    String? hsnSnap,
    String? unitSnap,
    required double qty,
    required double rate,
    required double discountPct,
    required double gstPct,
    required String taxMode,
    required String docType,
  }) {
    final cleanQty = round3(qty);
    final cleanRate = round2(rate);
    final lineAmount = round2(cleanQty * cleanRate);
    final cleanDiscPct = round2(discountPct);
    final discountAmount = round2(lineAmount * cleanDiscPct / 100);
    final taxableAmount = round2(lineAmount - discountAmount);

    final effectiveGst = docType == 'Bill of Supply' ? 0.0 : round2(gstPct);
    final double taxAmount;
    if (effectiveGst <= 0) {
      taxAmount = 0.0;
    } else if (taxMode == 'cgst_sgst') {
      final halfTax = round2(taxableAmount * (effectiveGst / 2) / 100);
      taxAmount = round2(halfTax + halfTax);
    } else {
      taxAmount = round2(taxableAmount * effectiveGst / 100);
    }

    return InvoiceItem(
      id: id,
      invoiceId: invoiceId,
      productId: productId,
      srNo: srNo,
      productNameSnap: productNameSnap.trim(),
      hsnSnap: hsnSnap,
      unitSnap: unitSnap,
      qty: cleanQty,
      rate: cleanRate,
      lineAmount: lineAmount,
      discountPct: cleanDiscPct,
      discountAmount: discountAmount,
      gstPct: effectiveGst,
      taxableAmount: taxableAmount,
      taxAmount: taxAmount,
    );
  }

  /// Recomputes every line and bill total cleanly when switching party,
  /// doc type (Tax Invoice / Bill of Supply), or Round Off mode.
  static InvoiceTotals computeTotals({
    required List<InvoiceItem> items,
    required String taxMode,
    required String docType,
    required bool autoRoundOff,
    required double manualRoundOff,
  }) {
    final recalculated = <InvoiceItem>[];
    double subtotal = 0;
    double discountTotal = 0;
    double taxableTotal = 0;
    double cgstTotal = 0;
    double sgstTotal = 0;
    double igstTotal = 0;
    final gstRates = <double>{};

    for (int i = 0; i < items.length; i++) {
      final src = items[i];
      final item = computeItem(
        id: src.id,
        invoiceId: src.invoiceId,
        productId: src.productId,
        srNo: i + 1,
        productNameSnap: src.productNameSnap,
        hsnSnap: src.hsnSnap,
        unitSnap: src.unitSnap,
        qty: src.qty,
        rate: src.rate,
        discountPct: src.discountPct,
        gstPct: src.gstPct,
        taxMode: taxMode,
        docType: docType,
      );
      recalculated.add(item);

      subtotal += item.lineAmount;
      discountTotal += item.discountAmount;
      taxableTotal += item.taxableAmount;

      if (docType == 'Tax Invoice' && item.gstPct > 0) {
        gstRates.add(item.gstPct);
        if (taxMode == 'cgst_sgst') {
          final half = round2(item.taxableAmount * (item.gstPct / 2) / 100);
          cgstTotal += half;
          sgstTotal += half;
        } else {
          igstTotal += item.taxAmount;
        }
      }
    }

    subtotal = round2(subtotal);
    discountTotal = round2(discountTotal);
    taxableTotal = round2(taxableTotal);
    cgstTotal = round2(cgstTotal);
    sgstTotal = round2(sgstTotal);
    igstTotal = round2(igstTotal);

    final singleRate = gstRates.length == 1 ? gstRates.first : 0.0;
    final cgstPct =
        (docType == 'Tax Invoice' && taxMode == 'cgst_sgst' && singleRate > 0)
        ? round2(singleRate / 2)
        : 0.0;
    final sgstPct = cgstPct;
    final igstPct =
        (docType == 'Tax Invoice' && taxMode == 'igst' && singleRate > 0)
        ? singleRate
        : 0.0;

    final rawTotal = round2(taxableTotal + cgstTotal + sgstTotal + igstTotal);
    final roundOff = autoRoundOff
        ? round2(rawTotal.roundToDouble() - rawTotal)
        : round2(manualRoundOff);
    final grandTotal = round2(rawTotal + roundOff);

    return InvoiceTotals(
      items: recalculated,
      subtotal: subtotal,
      discountAmount: discountTotal,
      taxableAmount: taxableTotal,
      cgstPct: cgstPct,
      sgstPct: sgstPct,
      igstPct: igstPct,
      cgstAmount: cgstTotal,
      sgstAmount: sgstTotal,
      igstAmount: igstTotal,
      rawTotal: rawTotal,
      roundOff: roundOff,
      grandTotal: grandTotal,
    );
  }
}
