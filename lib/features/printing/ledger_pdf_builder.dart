import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/formatters.dart';
import '../../models/company.dart';
import '../../models/party.dart';
import '../ledger/ledger_repository.dart';
import 'company_bank_profile.dart';

class LedgerPdfBuilder {
  static final PdfColor _headerGrey = PdfColor.fromHex('#E5E7EB');
  static final PdfColor _subHeaderGrey = PdfColor.fromHex('#F3F4F6');
  static final PdfColor _zebraGrey = PdfColor.fromHex('#F9FAFB');
  static final PdfColor _mutedText = PdfColor.fromHex('#4B5563');

  static Future<Uint8List> build({
    required Company company,
    required FinancialYear fy,
    required Party party,
    required DateTime fromDate,
    required DateTime toDate,
    required LedgerSummary summary,
  }) async {
    final doc = pw.Document();
    final bank = CompanyBankProfile.forCompany(company);

    final companyName = _safeText(company.name).toUpperCase();
    final companyGstin = _safeText(company.gstin);
    final partyName = _safeText(party.name);
    final partyCity = _safeText(party.city);
    final partyGstin = _safeText(party.gstin);
    final partyPhone = _safeText(party.phone);

    final fromStr = AppFormat.date(fromDate);
    final toStr = AppFormat.date(toDate);

    final openingSigned = _cleanZero(summary.openingSigned);
    final periodDebit = _cleanZero(summary.periodDebit);
    final periodCredit = _cleanZero(summary.periodCredit);
    final closingSigned = _cleanZero(summary.closingSigned);

    // Build chronological statement rows with running balance
    final tableRows = <pw.TableRow>[
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(color: _headerGrey),
        children: [
          _th('Date'),
          _th('Ref / Bill No'),
          _th('Particulars'),
          _th('Debit (Dr)', align: pw.TextAlign.right),
          _th('Credit (Cr)', align: pw.TextAlign.right),
          _th('Balance', align: pw.TextAlign.right),
        ],
      ),
      // Opening Balance row
      pw.TableRow(
        decoration: pw.BoxDecoration(color: _subHeaderGrey),
        children: [
          _td(fromStr),
          _td('-'),
          _td('Opening Balance', bold: true),
          _td(
            openingSigned > 0 ? _fmt(openingSigned) : '',
            align: pw.TextAlign.right,
            bold: openingSigned > 0,
          ),
          _td(
            openingSigned < 0 ? _fmt(openingSigned.abs()) : '',
            align: pw.TextAlign.right,
            bold: openingSigned < 0,
          ),
          _td(_fmtSigned(openingSigned), align: pw.TextAlign.right, bold: true),
        ],
      ),
    ];

    double running = openingSigned;

    if (summary.entries.isEmpty) {
      tableRows.add(
        pw.TableRow(
          children: [
            _td(''),
            _td(''),
            _td('No transactions during this period.', color: _mutedText),
            _td(''),
            _td(''),
            _td(''),
          ],
        ),
      );
    } else {
      for (int i = 0; i < summary.entries.length; i++) {
        final e = summary.entries[i];
        final debit = _cleanZero(e.debit);
        final credit = _cleanZero(e.credit);
        running = _cleanZero(running + debit - credit);

        final refNo = _safeText(e.refNo);
        final rawParticulars = _safeText(e.particulars);
        final particulars = rawParticulars.isNotEmpty
            ? rawParticulars
            : (debit > 0 && credit == 0
                  ? 'Sale'
                  : (credit > 0 && debit == 0 ? 'Receipt' : 'Entry'));

        tableRows.add(
          pw.TableRow(
            decoration: i.isOdd ? pw.BoxDecoration(color: _zebraGrey) : null,
            children: [
              _td(AppFormat.date(e.date)),
              _td(refNo.isNotEmpty ? refNo : '-'),
              _td(particulars),
              _td(debit > 0 ? _fmt(debit) : '', align: pw.TextAlign.right),
              _td(credit > 0 ? _fmt(credit) : '', align: pw.TextAlign.right),
              _td(_fmtSigned(running), align: pw.TextAlign.right, bold: true),
            ],
          ),
        );
      }
    }

    // Period Totals row
    tableRows.add(
      pw.TableRow(
        decoration: pw.BoxDecoration(color: _subHeaderGrey),
        children: [
          _td(''),
          _td(''),
          _td('Period Totals', bold: true),
          _td(_fmt(periodDebit), align: pw.TextAlign.right, bold: true),
          _td(_fmt(periodCredit), align: pw.TextAlign.right, bold: true),
          _td(_fmtSigned(closingSigned), align: pw.TextAlign.right, bold: true),
        ],
      ),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(18, 18, 18, 20),
        header: (ctx) => _buildHeader(
          companyName: companyName,
          bank: bank,
          partyName: partyName,
          partyCity: partyCity,
          partyGstin: partyGstin,
          partyPhone: partyPhone,
          fromStr: fromStr,
          toStr: toStr,
          pageNumber: ctx.pageNumber,
          pagesCount: ctx.pagesCount,
        ),
        footer: (ctx) => _buildFooter(
          bank: bank,
          companyGstin: companyGstin,
          pageNumber: ctx.pageNumber,
          pagesCount: ctx.pagesCount,
        ),
        build: (_) => [
          // Compact 4-Box Classic Summary Strip
          _buildSummaryStrip(
            openingSigned: openingSigned,
            periodDebit: periodDebit,
            periodCredit: periodCredit,
            closingSigned: closingSigned,
          ),
          pw.SizedBox(height: 8),

          // Main Chronological Ledger Table
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
            columnWidths: {
              0: const pw.FixedColumnWidth(58),
              1: const pw.FixedColumnWidth(84),
              2: const pw.FlexColumnWidth(3.2),
              3: const pw.FixedColumnWidth(68),
              4: const pw.FixedColumnWidth(68),
              5: const pw.FixedColumnWidth(84),
            },
            children: tableRows,
          ),
          pw.SizedBox(height: 10),

          // Closing Balance & Bank / Signatory Footer Block
          _buildClosingAndSignatoryBlock(
            companyName: companyName,
            bank: bank,
            closingSigned: closingSigned,
          ),
        ],
      ),
    );

    return doc.save();
  }

  /// Matches the exact SUN INDUSTRY invoice header:
  /// Grey company banner + bordered centered address + title bar + Party/Period box
  static pw.Widget _buildHeader({
    required String companyName,
    required CompanyBankProfile bank,
    required String partyName,
    required String partyCity,
    required String partyGstin,
    required String partyPhone,
    required String fromStr,
    required String toStr,
    required int pageNumber,
    required int pagesCount,
  }) {
    final isFirstPage = pageNumber == 1;

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 1),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // 1. Grey Company Name Banner
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  vertical: 7,
                  horizontal: 8,
                ),
                decoration: pw.BoxDecoration(
                  color: _headerGrey,
                  border: const pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                  ),
                ),
                alignment: pw.Alignment.center,
                child: pw.Text(
                  companyName,
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.black,
                  ),
                ),
              ),

              // 2. Centered Address Box
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  vertical: 5,
                  horizontal: 10,
                ),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                  ),
                ),
                alignment: pw.Alignment.center,
                child: pw.Column(
                  children: [
                    pw.Text(
                      bank.addressLine1,
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(
                        fontSize: 8.2,
                        color: PdfColors.black,
                      ),
                    ),
                    if (bank.addressLine2.trim().isNotEmpty) ...[
                      pw.SizedBox(height: 1.5),
                      pw.Text(
                        bank.addressLine2,
                        textAlign: pw.TextAlign.center,
                        style: const pw.TextStyle(
                          fontSize: 8.2,
                          color: PdfColors.black,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // 3. Title Bar (matches Debit Memo | TAX INVOICE | Original)
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    bottom: pw.BorderSide(color: PdfColors.black, width: 1),
                  ),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'From $fromStr To $toStr',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                    pw.Text(
                      'ACCOUNT STATEMENT',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      'Page : $pageNumber / $pagesCount',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                  ],
                ),
              ),

              // 4. Party Info Strip
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 5,
                ),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'M/s :  $partyName${partyCity.isNotEmpty ? ' ($partyCity)' : ''}',
                            style: pw.TextStyle(
                              fontSize: 9.2,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          if (isFirstPage &&
                              (partyGstin.isNotEmpty ||
                                  partyPhone.isNotEmpty)) ...[
                            pw.SizedBox(height: 2),
                            pw.Text(
                              [
                                if (partyGstin.isNotEmpty)
                                  'GSTIN No. : $partyGstin',
                                if (partyPhone.isNotEmpty) 'Ph : $partyPhone',
                              ].join('    |    '),
                              style: const pw.TextStyle(fontSize: 8),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 8),
      ],
    );
  }

  static pw.Widget _buildSummaryStrip({
    required double openingSigned,
    required double periodDebit,
    required double periodCredit,
    required double closingSigned,
  }) {
    final closingNote = closingSigned > 0
        ? 'Receivable (Dr)'
        : (closingSigned < 0 ? 'Advance / Credit (Cr)' : 'Settled');

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
      children: [
        pw.TableRow(
          children: [
            _summaryCell(
              label: 'Opening Balance',
              value: _fmtSigned(openingSigned),
            ),
            _summaryCell(label: 'Total Debit (Dr)', value: _fmt(periodDebit)),
            _summaryCell(label: 'Total Credit (Cr)', value: _fmt(periodCredit)),
            _summaryCell(
              label: 'Closing Balance',
              value: _fmtSigned(closingSigned),
              subLabel: closingNote,
              highlight: true,
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _summaryCell({
    required String label,
    required String value,
    String? subLabel,
    bool highlight = false,
  }) {
    return pw.Container(
      color: highlight ? _headerGrey : PdfColors.white,
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 7.2,
              fontWeight: pw.FontWeight.bold,
              color: _mutedText,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.black,
            ),
          ),
          if (subLabel != null) ...[
            pw.SizedBox(height: 1),
            pw.Text(
              subLabel,
              style: const pw.TextStyle(fontSize: 7, color: PdfColors.black),
            ),
          ],
        ],
      ),
    );
  }

  static pw.Widget _buildClosingAndSignatoryBlock({
    required String companyName,
    required CompanyBankProfile bank,
    required double closingSigned,
  }) {
    final closingText = closingSigned > 0
        ? 'Net Balance Receivable : ${_fmt(closingSigned)} Dr'
        : (closingSigned < 0
              ? 'Net Credit Balance : ${_fmt(closingSigned.abs())} Cr'
              : 'Net Balance : 0.00 (Account Settled)');

    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.black, width: 0.8),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 6,
            child: pw.Container(
              padding: const pw.EdgeInsets.all(6),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    closingText,
                    style: pw.TextStyle(
                      fontSize: 8.8,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    'Bank Name      : ${bank.bankName}',
                    style: const pw.TextStyle(fontSize: 7.8),
                  ),
                  pw.Text(
                    'Bank A/c No    : ${bank.accountNo}',
                    style: const pw.TextStyle(fontSize: 7.8),
                  ),
                  pw.Text(
                    'RTGS/IFSC Code : ${bank.ifsc}',
                    style: const pw.TextStyle(fontSize: 7.8),
                  ),
                ],
              ),
            ),
          ),
          pw.Expanded(
            flex: 4,
            child: pw.Container(
              padding: const pw.EdgeInsets.all(6),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'For, $companyName',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 24),
                  pw.Text(
                    '(Authorised Signatory)',
                    style: const pw.TextStyle(fontSize: 7.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFooter({
    required CompanyBankProfile bank,
    required String companyGstin,
    required int pageNumber,
    required int pagesCount,
  }) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 6),
      padding: const pw.EdgeInsets.only(top: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: PdfColors.black, width: 0.6),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            "Subject to '${bank.jurisdiction}' Jurisdiction only.  E & O E",
            style: const pw.TextStyle(fontSize: 7.2),
          ),
          if (companyGstin.isNotEmpty)
            pw.Text(
              'GSTIN : $companyGstin',
              style: const pw.TextStyle(fontSize: 7.2),
            ),
          pw.Text(
            'Page $pageNumber of $pagesCount',
            style: const pw.TextStyle(fontSize: 7.2),
          ),
        ],
      ),
    );
  }

  static pw.Widget _th(String text, {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.black,
        ),
      ),
    );
  }

  static pw.Widget _td(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    PdfColor? color,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 7.8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? PdfColors.black,
        ),
      ),
    );
  }

  static double _cleanZero(double v) => v.abs() < 0.005 ? 0.0 : v;

  static String _fmt(double v) => AppFormat.plain2(_cleanZero(v));

  static String _fmtSigned(double signed) {
    final clean = _cleanZero(signed);
    if (clean == 0.0) return '0.00';
    return '${AppFormat.plain2(clean.abs())} ${clean > 0 ? 'Dr' : 'Cr'}';
  }

  static String _safeText(Object? value) {
    final s = value?.toString().trim() ?? '';
    if (s.isEmpty || s.toLowerCase() == 'null') return '';
    return s;
  }
}
