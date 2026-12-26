import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/formatters.dart';
import '../../models/company.dart';
import '../../models/invoice.dart';
import '../../models/party.dart';

class BillsRepository {
  static SupabaseClient get _client => Supabase.instance.client;

  static Future<List<Invoice>> fetchInvoices({
    required String companyId,
    required String fyId,
    required String invoiceType,
    DateTime? fromDate,
    DateTime? toDate,
    bool includeCancelled = true,
  }) async {
    var query = _client
        .from('invoices')
        .select()
        .eq('company_id', companyId)
        .eq('fy_id', fyId)
        .eq('invoice_type', invoiceType);

    if (fromDate != null) {
      query = query.gte('invoice_date', sqlDate(fromDate));
    }
    if (toDate != null) {
      query = query.lte('invoice_date', sqlDate(toDate));
    }
    if (!includeCancelled) {
      query = query.eq('is_cancelled', false);
    }

    final rows = await query
        .order('invoice_date', ascending: true)
        .order('sales_seq', ascending: true, nullsFirst: true);

    final list = (rows as List)
        .map((e) => Invoice.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    list.sort((a, b) {
      final byDate = a.invoiceDate.compareTo(b.invoiceDate);
      if (byDate != 0) return byDate;
      final aSeq = a.salesSeq ?? 1 << 30;
      final bSeq = b.salesSeq ?? 1 << 30;
      if (aSeq != bSeq) return aSeq.compareTo(bSeq);
      final byNo = a.invoiceNo.compareTo(b.invoiceNo);
      if (byNo != 0) return byNo;
      return a.id.compareTo(b.id);
    });

    return list;
  }

  static Future<List<InvoiceItem>> fetchInvoiceItems(String invoiceId) async {
    final rows = await _client
        .from('invoice_items')
        .select()
        .eq('invoice_id', invoiceId)
        .order('sr_no');

    return (rows as List)
        .map((e) => InvoiceItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  static Future<Party?> fetchPartyById(String partyId) async {
    final row = await _client
        .from('parties')
        .select()
        .eq('id', partyId)
        .maybeSingle();
    if (row == null) return null;
    return Party.fromJson(Map<String, dynamic>.from(row));
  }

  static Future<int> fetchNextSalesSeq(String fyId) async {
    final row = await _client
        .from('financial_years')
        .select('next_sales_seq')
        .eq('id', fyId)
        .single();
    return (row['next_sales_seq'] as num?)?.toInt() ?? 1;
  }

  /// Computes signed running balance for a party in the active company & FY:
  /// opening_signed + sales - purchases - receipts + payments_made
  /// Positive = DB (receivable), Negative = CR (payable).
  static Future<double> fetchPartyBalance({
    required String companyId,
    required String fyId,
    required String partyId,
    String? excludeInvoiceId,
  }) async {
    final results = await Future.wait<Object?>([
      _client
          .from('party_opening_balances')
          .select('amount, dc_type')
          .eq('company_id', companyId)
          .eq('fy_id', fyId)
          .eq('party_id', partyId)
          .maybeSingle(),
      _client
          .from('invoices')
          .select('id, invoice_type, grand_total, is_cancelled')
          .eq('company_id', companyId)
          .eq('fy_id', fyId)
          .eq('party_id', partyId)
          .eq('is_cancelled', false),
      _client
          .from('payments')
          .select('payment_type, amount')
          .eq('company_id', companyId)
          .eq('fy_id', fyId)
          .eq('party_id', partyId),
    ]);

    double signed = 0;

    final opening = results[0] as Map<String, dynamic>?;
    if (opening != null) {
      final amt = AppFormat.parseNum(opening['amount']);
      final dc = (opening['dc_type'] as String?) ?? 'DB';
      signed += dc == 'CR' ? -amt : amt;
    }

    for (final raw in (results[1] as List)) {
      final row = Map<String, dynamic>.from(raw as Map);
      if (excludeInvoiceId != null && row['id'] == excludeInvoiceId) continue;
      final amt = AppFormat.parseNum(row['grand_total']);
      final type = (row['invoice_type'] as String?) ?? 'sale';
      signed += type == 'sale' ? amt : -amt;
    }

    for (final raw in (results[2] as List)) {
      final row = Map<String, dynamic>.from(raw as Map);
      final amt = AppFormat.parseNum(row['amount']);
      final type = (row['payment_type'] as String?) ?? 'receipt';
      signed += type == 'receipt' ? -amt : amt;
    }

    return InvoiceMath.round2(signed);
  }

  /// Creates or updates an invoice and its line items safely.
  /// For new sales, calls `next_sales_invoice_number` atomically on save
  /// so cancelling a draft never wastes a bill number.
  static Future<Invoice> saveInvoice({
    Invoice? existing,
    required Company company,
    required FinancialYear fy,
    required Party party,
    required String invoiceType,
    required String paymentMode,
    required String docType,
    required String taxMode,
    required String manualInvoiceNo,
    required DateTime invoiceDate,
    String? docNo,
    DateTime? docDate,
    int? casesCount,
    String? note,
    required InvoiceTotals totals,
  }) async {
    final isNew = existing == null;
    final isSale = invoiceType == 'sale';

    String invoiceNo = existing?.invoiceNo ?? manualInvoiceNo.trim();
    int? salesSeq = existing?.salesSeq;

    if (isNew && isSale) {
      final rpcRes = await _client.rpc(
        'next_sales_invoice_number',
        params: {'p_fy_id': fy.id},
      );
      final Map<String, dynamic> seqRow;
      if (rpcRes is List && rpcRes.isNotEmpty) {
        seqRow = Map<String, dynamic>.from(rpcRes.first as Map);
      } else if (rpcRes is Map) {
        seqRow = Map<String, dynamic>.from(rpcRes);
      } else {
        throw Exception('Failed to allocate next sales bill number.');
      }
      invoiceNo = seqRow['invoice_no'] as String;
      salesSeq = (seqRow['seq'] as num?)?.toInt();
    }

    final headerPayload = <String, dynamic>{
      'company_id': company.id,
      'fy_id': fy.id,
      'party_id': party.id,
      'invoice_type': invoiceType,
      'payment_mode': paymentMode,
      'doc_type': docType,
      'tax_mode': taxMode,
      'invoice_no': invoiceNo,
      'sales_seq': isSale ? salesSeq : null,
      'invoice_date': sqlDate(invoiceDate),
      'doc_no': AppFormat.nullIfBlank(docNo ?? ''),
      'doc_date': docDate != null ? sqlDate(docDate) : null,
      'cases_count': (isSale && company.showCasesField) ? casesCount : null,
      'party_name_snap': party.name.trim(),
      'party_address_snap': party.address,
      'party_city_snap': party.city,
      'party_gstin_snap': party.gstin,
      'place_of_supply_snap': party.placeOfSupply,
      'subtotal': totals.subtotal,
      'discount_amount': totals.discountAmount,
      'taxable_amount': totals.taxableAmount,
      'cgst_pct': totals.cgstPct,
      'sgst_pct': totals.sgstPct,
      'igst_pct': totals.igstPct,
      'cgst_amount': totals.cgstAmount,
      'sgst_amount': totals.sgstAmount,
      'igst_amount': totals.igstAmount,
      'round_off': totals.roundOff,
      'grand_total': totals.grandTotal,
      'note': AppFormat.nullIfBlank(note ?? ''),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    if (isNew) {
      final createdHeader = await _client
          .from('invoices')
          .insert(headerPayload)
          .select()
          .single();
      final invoiceId = createdHeader['id'] as String;

      try {
        final itemRows = totals.items
            .map((it) => it.toInsertPayload(invoiceId))
            .toList();
        await _client.from('invoice_items').insert(itemRows);
      } catch (_) {
        await _client.from('invoices').delete().eq('id', invoiceId);
        rethrow;
      }

      return Invoice.fromJson(Map<String, dynamic>.from(createdHeader));
    } else {
      final updatedHeader = await _client
          .from('invoices')
          .update(headerPayload)
          .eq('id', existing.id)
          .select()
          .single();

      final newRows = totals.items
          .map((it) => it.toInsertPayload(existing.id))
          .toList();
      await _client
          .from('invoice_items')
          .delete()
          .eq('invoice_id', existing.id);
      await _client.from('invoice_items').insert(newRows);

      return Invoice.fromJson(Map<String, dynamic>.from(updatedHeader));
    }
  }

  static Future<void> setCancelled(String invoiceId, bool cancelled) async {
    await _client
        .from('invoices')
        .update({
          'is_cancelled': cancelled,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', invoiceId);
  }

  static Future<void> deleteInvoice(String invoiceId) async {
    await _client.from('invoices').delete().eq('id', invoiceId);
  }
}
