import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/formatters.dart';
import '../../models/party.dart';

enum LedgerEntryKind { opening, sale, purchase, receipt, payment }

class LedgerEntry {
  final String id;
  final DateTime date;
  final LedgerEntryKind kind;
  final String refNo;
  final String particulars;
  final double debit;
  final double credit;
  final double runningSigned;

  const LedgerEntry({
    required this.id,
    required this.date,
    required this.kind,
    required this.refNo,
    required this.particulars,
    required this.debit,
    required this.credit,
    required this.runningSigned,
  });

  String get balanceLabel =>
      '${AppFormat.amount(runningSigned.abs())} ${runningSigned >= 0 ? 'DB' : 'CR'}';
}

class LedgerSummary {
  final double openingSigned;
  final double periodDebit;
  final double periodCredit;
  final double closingSigned;
  final List<LedgerEntry> entries;

  const LedgerSummary({
    required this.openingSigned,
    required this.periodDebit,
    required this.periodCredit,
    required this.closingSigned,
    required this.entries,
  });
}

class LedgerRepository {
  static SupabaseClient get _client => Supabase.instance.client;

  static String _sqlDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static double _round2(double v) {
    final rounded = (v * 100).roundToDouble() / 100;
    return rounded == 0 ? 0.0 : rounded;
  }

  static Future<List<Party>> fetchParties(String companyId) async {
    final rows = await _client
        .from('parties')
        .select()
        .eq('company_id', companyId)
        .order('name', ascending: true);

    return (rows as List)
        .map((e) => Party.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  static Future<LedgerSummary> fetchPartyLedger({
    required String companyId,
    required String fyId,
    required Party party,
    required DateTime fromDate,
    required DateTime toDate,
  }) async {
    final toStr = _sqlDate(toDate);

    final results = await Future.wait<Object?>([
      _client
          .from('party_opening_balances')
          .select('amount, dc_type')
          .eq('company_id', companyId)
          .eq('fy_id', fyId)
          .eq('party_id', party.id)
          .maybeSingle(),
      _client
          .from('invoices')
          .select(
            'id, invoice_type, invoice_no, invoice_date, grand_total, note',
          )
          .eq('company_id', companyId)
          .eq('fy_id', fyId)
          .eq('party_id', party.id)
          .eq('is_cancelled', false)
          .lte('invoice_date', toStr)
          .order('invoice_date', ascending: true),
      _client
          .from('payments')
          .select(
            'id, payment_type, voucher_no, payment_date, amount, mode, note',
          )
          .eq('company_id', companyId)
          .eq('fy_id', fyId)
          .eq('party_id', party.id)
          .lte('payment_date', toStr)
          .order('payment_date', ascending: true),
    ]);

    double openingSigned = 0;
    final openingRow = results[0] as Map<String, dynamic>?;
    if (openingRow != null) {
      final amt = AppFormat.parseNum(openingRow['amount']);
      final dc = (openingRow['dc_type'] as String?) ?? 'DB';
      openingSigned = dc == 'CR' ? -amt : amt;
    }

    final rawTx = <_RawTx>[];

    for (final raw in (results[1] as List)) {
      final r = Map<String, dynamic>.from(raw as Map);
      final dt = DateTime.parse(r['invoice_date'].toString());
      final type = (r['invoice_type'] as String?) ?? 'sale';
      final amt = AppFormat.parseNum(r['grand_total']);
      final note = (r['note'] as String?)?.trim();
      final isSale = type == 'sale';
      rawTx.add(
        _RawTx(
          id: r['id'].toString(),
          date: DateTime(dt.year, dt.month, dt.day),
          kind: isSale ? LedgerEntryKind.sale : LedgerEntryKind.purchase,
          refNo: (r['invoice_no'] as String?) ?? '',
          particulars: note != null && note.isNotEmpty
              ? '${isSale ? 'Sales' : 'Purchase'} · $note'
              : (isSale ? 'Sales Invoice' : 'Purchase Bill'),
          debit: isSale ? amt : 0,
          credit: isSale ? 0 : amt,
          sortOrder: isSale ? 1 : 2,
        ),
      );
    }

    for (final raw in (results[2] as List)) {
      final r = Map<String, dynamic>.from(raw as Map);
      final dt = DateTime.parse(r['payment_date'].toString());
      final type = (r['payment_type'] as String?) ?? 'receipt';
      final amt = AppFormat.parseNum(r['amount']);
      final mode = (r['mode'] as String?)?.trim();
      final note = (r['note'] as String?)?.trim();
      final isReceipt = type == 'receipt';
      final parts = <String>[
        isReceipt ? 'Receipt' : 'Payment',
        if (mode != null && mode.isNotEmpty) mode.toUpperCase(),
        if (note != null && note.isNotEmpty) note,
      ];
      rawTx.add(
        _RawTx(
          id: r['id'].toString(),
          date: DateTime(dt.year, dt.month, dt.day),
          kind: isReceipt ? LedgerEntryKind.receipt : LedgerEntryKind.payment,
          refNo: (r['voucher_no'] as String?) ?? '',
          particulars: parts.join(' · '),
          debit: isReceipt ? 0 : amt,
          credit: isReceipt ? amt : 0,
          sortOrder: isReceipt ? 3 : 4,
        ),
      );
    }

    rawTx.sort((a, b) {
      final d = a.date.compareTo(b.date);
      if (d != 0) return d;
      final o = a.sortOrder.compareTo(b.sortOrder);
      if (o != 0) return o;
      return a.refNo.compareTo(b.refNo);
    });

    final startDay = DateTime(fromDate.year, fromDate.month, fromDate.day);
    final endDay = DateTime(toDate.year, toDate.month, toDate.day);

    double running = _round2(openingSigned);
    double periodDebit = 0;
    double periodCredit = 0;
    final entries = <LedgerEntry>[];

    for (final tx in rawTx) {
      if (tx.date.isBefore(startDay)) {
        running = _round2(running + tx.debit - tx.credit);
        continue;
      }
      if (tx.date.isAfter(endDay)) break;

      running = _round2(running + tx.debit - tx.credit);
      periodDebit = _round2(periodDebit + tx.debit);
      periodCredit = _round2(periodCredit + tx.credit);
      entries.add(
        LedgerEntry(
          id: tx.id,
          date: tx.date,
          kind: tx.kind,
          refNo: tx.refNo,
          particulars: tx.particulars,
          debit: tx.debit,
          credit: tx.credit,
          runningSigned: running,
        ),
      );
    }

    final carriedOpening = _round2(running - periodDebit + periodCredit);

    return LedgerSummary(
      openingSigned: carriedOpening,
      periodDebit: periodDebit,
      periodCredit: periodCredit,
      closingSigned: running,
      entries: entries,
    );
  }

  static Future<void> recordPayment({
    required String companyId,
    required String fyId,
    required String partyId,
    required String paymentType, // 'receipt' | 'payment'
    required double amount,
    required DateTime paymentDate,
    required String mode,
    String? voucherNo,
    String? note,
  }) async {
    await _client.from('payments').insert({
      'company_id': companyId,
      'fy_id': fyId,
      'party_id': partyId,
      'payment_type': paymentType,
      'amount': _round2(amount),
      'payment_date': _sqlDate(paymentDate),
      'mode': mode,
      'voucher_no': AppFormat.nullIfBlank(voucherNo ?? ''),
      'note': AppFormat.nullIfBlank(note ?? ''),
    });
  }

  static Future<void> deletePayment(String paymentId) async {
    await _client.from('payments').delete().eq('id', paymentId);
  }
}

class _RawTx {
  final String id;
  final DateTime date;
  final LedgerEntryKind kind;
  final String refNo;
  final String particulars;
  final double debit;
  final double credit;
  final int sortOrder;

  const _RawTx({
    required this.id,
    required this.date,
    required this.kind,
    required this.refNo,
    required this.particulars,
    required this.debit,
    required this.credit,
    required this.sortOrder,
  });
}
