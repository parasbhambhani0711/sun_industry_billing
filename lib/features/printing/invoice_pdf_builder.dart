import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/formatters.dart';
import '../../models/company.dart';
import '../../models/invoice.dart';
import '../../models/party.dart';
import 'company_bank_profile.dart';

class InvoicePdfBuilder {
  static const PdfColor _shadeColor = PdfColor.fromInt(0xFFE8E8E8);
  static const double _outerBorderWidth = 1.0;
  static const double _innerBorderWidth = 0.6;

  // Column widths – keep footer right side aligned with Qty|Rate|Tax|Amount
  static const double _colSrNo = 30;
  static const double _colHsn = 48;
  static const double _colUnit = 36;
  static const double _colQty = 58;
  static const double _colRate = 58;
  static const double _colTax = 42;
  static const double _colAmount = 76;
  static const double _footerRightWidth =
      _colRate + _colTax + _colAmount; // 176

  static Future<Uint8List> build({
    required Company company,
    required FinancialYear fy,
    required Invoice invoice,
    required Party party,
    required List<InvoiceItem> items,
  }) async {
    final doc = pw.Document();
    final bank = CompanyBankProfile.forCompany(company);

    final serifRegular = pw.Font.times();
    final serifBold = pw.Font.timesBold();
    final sansRegular = pw.Font.helvetica();
    final sansBold = pw.Font.helveticaBold();

    final isSale = invoice.invoiceType.toLowerCase() == 'sale';
    final isBos = invoice.docType.toLowerCase() == 'bill of supply';
    final companyState = company.stateCode.trim();
    final partyState = party.stateCode.trim();
    final isInterState = partyState.isNotEmpty && partyState != companyState;

    double subTotal = 0;
    double taxableTotal = 0;
    double taxTotal = 0;
    final distinctRates = <double>{};

    for (final it in items) {
      subTotal += it.qty * it.rate;
      taxableTotal += it.taxableAmount;
      if (!isBos) {
        taxTotal += it.taxAmount;
        if (it.gstPct > 0) {
          distinctRates.add(double.parse(it.gstPct.toStringAsFixed(2)));
        }
      }
    }

    subTotal = _cleanZero(subTotal);
    taxableTotal = _cleanZero(taxableTotal);
    taxTotal = _cleanZero(taxTotal);

    // Split tax in integer paise so CGST + SGST always equals taxTotal
    final totalTaxPaise = (taxTotal * 100).round();
    final cgstPaise = (totalTaxPaise / 2).round();
    final sgstPaise = totalTaxPaise - cgstPaise;
    final cgstAmount = _cleanZero(cgstPaise / 100);
    final sgstAmount = _cleanZero(sgstPaise / 100);

    final roundOff = _cleanZero(invoice.roundOff);
    final grandTotal = _cleanZero(invoice.grandTotal);

    final uniformRate = distinctRates.length == 1 ? distinctRates.first : null;
    final uniformRateLabel = uniformRate != null
        ? '${uniformRate.toStringAsFixed(1)}%'
        : '';
    final halfRateLabel = uniformRate != null
        ? '${(uniformRate / 2).toStringAsFixed(1)}%'
        : '';

    final partyCity = (party.city ?? '').trim();
    final partyGstin = (party.gstin ?? '').trim();
    final noteText = (invoice.note ?? '').trim();
    final casesCount = invoice.casesCount;
    final hasCases = casesCount != null && casesCount > 0;
    final casesLabel = hasCases ? '$casesCount' : '';
    final placeOfSupply = _formatPlaceOfSupply(partyState);
    final docTitle = isSale
        ? (isBos ? 'BILL OF SUPPLY' : 'TAX INVOICE')
        : 'PURCHASE BILL';
    final memoLabel = invoice.paymentMode.toLowerCase() == 'cash'
        ? 'Cash Memo'
        : 'Debit Memo';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(18),
        theme: pw.ThemeData.withFont(base: sansRegular, bold: sansBold),
        header: (ctx) => _buildHeader(
          company: company,
          bank: bank,
          serifRegular: serifRegular,
          serifBold: serifBold,
          memoLabel: memoLabel,
          docTitle: docTitle,
          party: party,
          partyCity: partyCity,
          placeOfSupply: placeOfSupply,
          partyGstin: partyGstin,
          invoice: invoice,
          hasCases: hasCases,
          casesLabel: casesLabel,
          pageNumber: ctx.pageNumber,
          pagesCount: ctx.pagesCount,
        ),
        build: (ctx) => [
          _buildItemsTable(
            items: items,
            isBos: isBos,
            isInterState: isInterState,
            hasCases: hasCases,
          ),
          _buildFooterBlock(
            company: company,
            bank: bank,
            isBos: isBos,
            isInterState: isInterState,
            subTotal: subTotal,
            taxableTotal: taxableTotal,
            taxTotal: taxTotal,
            cgstAmount: cgstAmount,
            sgstAmount: sgstAmount,
            uniformRateLabel: uniformRateLabel,
            halfRateLabel: halfRateLabel,
            roundOff: roundOff,
            grandTotal: grandTotal,
            noteText: noteText,
          ),
        ],
      ),
    );

    return doc.save();
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------

  static pw.Widget _buildHeader({
    required Company company,
    required CompanyBankProfile bank,
    required pw.Font serifRegular,
    required pw.Font serifBold,
    required String memoLabel,
    required String docTitle,
    required Party party,
    required String partyCity,
    required String placeOfSupply,
    required String partyGstin,
    required Invoice invoice,
    required bool hasCases,
    required String casesLabel,
    required int pageNumber,
    required int pagesCount,
  }) {
    return pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(width: _outerBorderWidth),
          left: pw.BorderSide(width: _outerBorderWidth),
          right: pw.BorderSide(width: _outerBorderWidth),
        ),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // 1. Company name (shaded)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            decoration: const pw.BoxDecoration(
              color: _shadeColor,
              border: pw.Border(
                bottom: pw.BorderSide(width: _outerBorderWidth),
              ),
            ),
            alignment: pw.Alignment.center,
            child: pw.Text(
              company.name.toUpperCase(),
              style: pw.TextStyle(
                font: serifBold,
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),

          // 2. Address
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(width: _outerBorderWidth),
              ),
            ),
            child: pw.Column(
              children: [
                pw.Text(
                  bank.addressLine1,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: serifRegular, fontSize: 8.5),
                ),
                if (bank.addressLine2.isNotEmpty) ...[
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    bank.addressLine2,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: serifRegular, fontSize: 8.5),
                  ),
                ],
              ],
            ),
          ),

          // 3. Document title bar (truly centered title)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(width: _outerBorderWidth),
              ),
            ),
            child: pw.Stack(
              alignment: pw.Alignment.center,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      memoLabel,
                      style: const pw.TextStyle(fontSize: 8.5),
                    ),
                    pw.Text(
                      pagesCount > 1
                          ? 'Original (Page $pageNumber/$pagesCount)'
                          : 'Original',
                      style: const pw.TextStyle(fontSize: 8.5),
                    ),
                  ],
                ),
                pw.Text(
                  docTitle,
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          // 4. Party + Invoice meta
          pw.Table(
            border: const pw.TableBorder(
              bottom: pw.BorderSide(width: _outerBorderWidth),
              verticalInside: pw.BorderSide(width: _outerBorderWidth),
            ),
            columnWidths: const {
              0: pw.FlexColumnWidth(59),
              1: pw.FlexColumnWidth(41),
            },
            children: [
              pw.TableRow(
                children: [
                  // Left – party
                  pw.Container(
                    padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 5),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.SizedBox(
                              width: 36,
                              child: pw.Text(
                                'M/s   :',
                                style: const pw.TextStyle(fontSize: 8.5),
                              ),
                            ),
                            pw.Expanded(
                              child: pw.Text(
                                party.name,
                                style: const pw.TextStyle(fontSize: 9),
                              ),
                            ),
                          ],
                        ),
                        pw.SizedBox(height: 18),
                        if (partyCity.isNotEmpty)
                          pw.Padding(
                            padding: const pw.EdgeInsets.only(
                              left: 36,
                              bottom: 3,
                            ),
                            child: pw.Text(
                              partyCity.toUpperCase(),
                              style: const pw.TextStyle(fontSize: 8.5),
                            ),
                          ),
                        _partyInfoRow('Place of Supply', placeOfSupply),
                        pw.SizedBox(height: 2),
                        _partyInfoRow('GSTIN No.', partyGstin),
                      ],
                    ),
                  ),

                  // Right – meta
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 5),
                        decoration: const pw.BoxDecoration(
                          color: _shadeColor,
                          border: pw.Border(
                            bottom: pw.BorderSide(width: _outerBorderWidth),
                          ),
                        ),
                        child: pw.Column(
                          children: [
                            _metaRow(
                              'Invoice No',
                              invoice.invoiceNo,
                              boldValue: true,
                            ),
                            pw.SizedBox(height: 5),
                            _metaRow(
                              'Date',
                              AppFormat.date(invoice.invoiceDate),
                            ),
                          ],
                        ),
                      ),
                      if (hasCases)
                        pw.Container(
                          padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 4),
                          decoration: const pw.BoxDecoration(
                            border: pw.Border(
                              bottom: pw.BorderSide(width: _outerBorderWidth),
                            ),
                          ),
                          child: _metaRow('CASES', casesLabel),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Items table
  // ---------------------------------------------------------------------------

  static pw.Widget _buildItemsTable({
    required List<InvoiceItem> items,
    required bool isBos,
    required bool isInterState,
    required bool hasCases,
  }) {
    final taxHeader = isBos ? 'TAX' : (isInterState ? 'IGST %' : 'GST %');

    const columnWidths = <int, pw.TableColumnWidth>{
      0: pw.FixedColumnWidth(_colSrNo),
      1: pw.FlexColumnWidth(1),
      2: pw.FixedColumnWidth(_colHsn),
      3: pw.FixedColumnWidth(_colUnit),
      4: pw.FixedColumnWidth(_colQty),
      5: pw.FixedColumnWidth(_colRate),
      6: pw.FixedColumnWidth(_colTax),
      7: pw.FixedColumnWidth(_colAmount),
    };

    // Keep vertical rules full height like the printed reference
    final targetRows = hasCases ? 24 : 25;
    final minFillerRows = items.length < targetRows
        ? (targetRows - items.length)
        : 0;

    return pw.Table(
      border: const pw.TableBorder(
        left: pw.BorderSide(width: _outerBorderWidth),
        right: pw.BorderSide(width: _outerBorderWidth),
        bottom: pw.BorderSide(width: _outerBorderWidth),
        verticalInside: pw.BorderSide(width: _innerBorderWidth),
      ),
      columnWidths: columnWidths,
      children: [
        // Column headers (repeat on page break)
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: _outerBorderWidth)),
          ),
          children: [
            _th('SrNo', align: pw.TextAlign.center),
            _th('Product Name', align: pw.TextAlign.center),
            _th('HSN/SAC', align: pw.TextAlign.center),
            _th('UNIT', align: pw.TextAlign.center),
            _th('Qty', align: pw.TextAlign.center),
            _th('Rate', align: pw.TextAlign.center),
            _th(taxHeader, align: pw.TextAlign.center),
            _th('Amount', align: pw.TextAlign.center),
          ],
        ),

        // Real item rows
        for (final it in items)
          pw.TableRow(
            children: [
              _td('${it.srNo}', align: pw.TextAlign.right),
              _td(it.productNameSnap),
              _td((it.hsnSnap ?? '').trim(), align: pw.TextAlign.center),
              _td((it.unitSnap ?? '').trim(), align: pw.TextAlign.center),
              _td(AppFormat.qty3(it.qty), align: pw.TextAlign.right),
              _td(
                AppFormat.plain2(_cleanZero(it.rate)),
                align: pw.TextAlign.right,
              ),
              _td(
                isBos ? '-' : '${it.gstPct.toStringAsFixed(1)}%',
                align: pw.TextAlign.right,
              ),
              _td(
                AppFormat.plain2(_cleanZero(it.taxableAmount)),
                align: pw.TextAlign.right,
              ),
            ],
          ),

        // Empty filler rows so the vertical lines reach the footer
        for (int i = 0; i < minFillerRows; i++)
          pw.TableRow(
            children: List<pw.Widget>.generate(
              8,
              (_) => pw.SizedBox(height: 16.5),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Footer
  // ---------------------------------------------------------------------------

  static pw.Widget _buildFooterBlock({
    required Company company,
    required CompanyBankProfile bank,
    required bool isBos,
    required bool isInterState,
    required double subTotal,
    required double taxableTotal,
    required double taxTotal,
    required double cgstAmount,
    required double sgstAmount,
    required String uniformRateLabel,
    required String halfRateLabel,
    required double roundOff,
    required double grandTotal,
    required String noteText,
  }) {
    const splitColumnWidths = <int, pw.TableColumnWidth>{
      0: pw.FlexColumnWidth(1),
      1: pw.FixedColumnWidth(_footerRightWidth),
    };

    return pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          left: pw.BorderSide(width: _outerBorderWidth),
          right: pw.BorderSide(width: _outerBorderWidth),
          bottom: pw.BorderSide(width: _outerBorderWidth),
        ),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // GSTIN + Sub Total
          pw.Table(
            columnWidths: splitColumnWidths,
            border: const pw.TableBorder(
              bottom: pw.BorderSide(width: _outerBorderWidth),
              verticalInside: pw.BorderSide(width: _outerBorderWidth),
            ),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _shadeColor),
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: pw.RichText(
                      text: pw.TextSpan(
                        style: const pw.TextStyle(fontSize: 9.5),
                        children: [
                          const pw.TextSpan(text: 'GSTIN No :  '),
                          pw.TextSpan(
                            text: company.gstin,
                            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Sub Total',
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          AppFormat.plain2(subTotal),
                          style: const pw.TextStyle(fontSize: 8.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Bank + Amount in words | Tax summary
          pw.Table(
            columnWidths: splitColumnWidths,
            border: const pw.TableBorder(
              bottom: pw.BorderSide(width: _outerBorderWidth),
              verticalInside: pw.BorderSide(width: _outerBorderWidth),
            ),
            children: [
              pw.TableRow(
                children: [
                  // Left
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 4),
                        decoration: const pw.BoxDecoration(
                          border: pw.Border(
                            bottom: pw.BorderSide(width: _outerBorderWidth),
                          ),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            _bankRow('Bank Name', bank.bankName),
                            pw.SizedBox(height: 2),
                            _bankRow('Bank A/c No', bank.accountNo),
                            pw.SizedBox(height: 2),
                            _bankRow('RTGS/IFSC Code', bank.ifsc),
                          ],
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.fromLTRB(6, 6, 6, 8),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.SizedBox(
                                  width: 58,
                                  child: pw.Text(
                                    'Total GST',
                                    style: const pw.TextStyle(fontSize: 8),
                                  ),
                                ),
                                pw.Expanded(
                                  child: pw.Text(
                                    _amountInWords(taxTotal),
                                    style: const pw.TextStyle(fontSize: 8.5),
                                  ),
                                ),
                              ],
                            ),
                            pw.SizedBox(height: 12),
                            pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.SizedBox(
                                  width: 58,
                                  child: pw.Text(
                                    'Bill Amount',
                                    style: const pw.TextStyle(fontSize: 8),
                                  ),
                                ),
                                pw.Expanded(
                                  child: pw.Text(
                                    _amountInWords(grandTotal),
                                    style: const pw.TextStyle(fontSize: 8.5),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // Right – tax summary (aligned below Bank divider)
                  pw.Padding(
                    padding: const pw.EdgeInsets.fromLTRB(6, 48, 6, 8),
                    child: pw.Column(
                      children: [
                        _taxSummaryRow(
                          'Taxable Amount',
                          '',
                          AppFormat.plain2(taxableTotal),
                        ),
                        if (!isBos) ...[
                          pw.SizedBox(height: 4),
                          if (isInterState)
                            _taxSummaryRow(
                              'Integrated Tax',
                              uniformRateLabel,
                              AppFormat.plain2(taxTotal),
                            )
                          else ...[
                            _taxSummaryRow(
                              'Central Tax',
                              halfRateLabel,
                              AppFormat.plain2(cgstAmount),
                            ),
                            pw.SizedBox(height: 4),
                            _taxSummaryRow(
                              'State Tax',
                              halfRateLabel,
                              AppFormat.plain2(sgstAmount),
                            ),
                          ],
                        ],
                        if (roundOff != 0) ...[
                          pw.SizedBox(height: 4),
                          _taxSummaryRow(
                            'Round Off',
                            '',
                            AppFormat.plain2(roundOff),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Note | Grand Total
          pw.Table(
            columnWidths: splitColumnWidths,
            border: const pw.TableBorder(
              bottom: pw.BorderSide(width: _outerBorderWidth),
              verticalInside: pw.BorderSide(width: _outerBorderWidth),
            ),
            children: [
              pw.TableRow(
                verticalAlignment: pw.TableCellVerticalAlignment.middle,
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    child: pw.Text(
                      noteText.isEmpty ? 'Note' : 'Note : $noteText',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                  ),
                  pw.Container(
                    color: _shadeColor,
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Grand Total',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          _indianComma2(grandTotal),
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Terms + Signatory
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 6),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 65,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Terms & Condition',
                        style: pw.TextStyle(
                          fontSize: 7.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      _termLine('1', 'Goods once sold will not be taken back'),
                      _termLine(
                        '2',
                        'Interest @18% p.a. will be charged if payment is not made within due date',
                      ),
                      _termLine(
                        '3',
                        'Our risk and responsibility ceases as soon as the goods leave our premises',
                      ),
                      _termLine(
                        '4',
                        '"Subject to \'${bank.jurisdiction.toUpperCase()}\' Jurisdiction only.   E. & O. E."',
                      ),
                    ],
                  ),
                ),
                pw.Expanded(
                  flex: 35,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'For, ${company.name.toUpperCase()}',
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 34),
                      pw.Text(
                        '(Authorised Signatory)',
                        style: const pw.TextStyle(fontSize: 7.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Cell / row helpers
  // ---------------------------------------------------------------------------

  static pw.Widget _partyInfoRow(String label, String value) => pw.Row(
    children: [
      pw.SizedBox(
        width: 72,
        child: pw.Text(
          label,
          style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.Text(':  ', style: const pw.TextStyle(fontSize: 8.5)),
      pw.Expanded(
        child: pw.Text(value, style: const pw.TextStyle(fontSize: 8.5)),
      ),
    ],
  );

  static pw.Widget _metaRow(
    String label,
    String value, {
    bool boldValue = false,
  }) => pw.Row(
    children: [
      pw.SizedBox(
        width: 58,
        child: pw.Text(
          label,
          style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.Text(':  ', style: const pw.TextStyle(fontSize: 8.5)),
      pw.Expanded(
        child: pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: boldValue ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      ),
    ],
  );

  static pw.Widget _th(String text, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        ),
      );

  static pw.Widget _td(String text, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(
          text,
          textAlign: align,
          style: const pw.TextStyle(fontSize: 8),
        ),
      );

  static pw.Widget _bankRow(String label, String value) => pw.Row(
    children: [
      pw.SizedBox(
        width: 78,
        child: pw.Text(label, style: const pw.TextStyle(fontSize: 8)),
      ),
      pw.Text(':  ', style: const pw.TextStyle(fontSize: 8)),
      pw.Expanded(
        child: pw.Text(value, style: const pw.TextStyle(fontSize: 8)),
      ),
    ],
  );

  static pw.Widget _taxSummaryRow(
    String label,
    String rateLabel,
    String amount,
  ) => pw.Row(
    children: [
      pw.Expanded(
        flex: 6,
        child: pw.Text(
          label,
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        ),
      ),
      pw.SizedBox(
        width: 30,
        child: pw.Text(
          rateLabel,
          textAlign: pw.TextAlign.right,
          style: const pw.TextStyle(fontSize: 8),
        ),
      ),
      pw.Expanded(
        flex: 5,
        child: pw.Text(
          amount,
          textAlign: pw.TextAlign.right,
          style: const pw.TextStyle(fontSize: 8),
        ),
      ),
    ],
  );

  static pw.Widget _termLine(String number, String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 1.5),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: 12,
          child: pw.Text(number, style: const pw.TextStyle(fontSize: 7.2)),
        ),
        pw.Expanded(
          child: pw.Text(text, style: const pw.TextStyle(fontSize: 7.2)),
        ),
      ],
    ),
  );

  // ---------------------------------------------------------------------------
  // Formatting helpers
  // ---------------------------------------------------------------------------

  static double _cleanZero(double v) => v.abs() < 0.005 ? 0.0 : v;

  static String _indianComma2(double value) {
    final neg = value < 0;
    final parts = value.abs().toStringAsFixed(2).split('.');
    final intPart = parts[0];
    final decPart = parts[1];

    String formattedInt;
    if (intPart.length <= 3) {
      formattedInt = intPart;
    } else {
      final last3 = intPart.substring(intPart.length - 3);
      final rest = intPart.substring(0, intPart.length - 3);
      final buf = StringBuffer();
      for (int i = 0; i < rest.length; i++) {
        if (i > 0 && (rest.length - i) % 2 == 0) {
          buf.write(',');
        }
        buf.write(rest[i]);
      }
      formattedInt = '${buf.toString()},$last3';
    }

    return '${neg ? '-' : ''}$formattedInt.$decPart';
  }

  static String _formatPlaceOfSupply(String stateCode) {
    final trimmed = stateCode.trim();
    if (trimmed.isEmpty) return '';
    final code = trimmed.padLeft(2, '0');
    const stateNames = <String, String>{
      '01': 'Jammu & Kashmir',
      '02': 'Himachal Pradesh',
      '03': 'Punjab',
      '04': 'Chandigarh',
      '05': 'Uttarakhand',
      '06': 'Haryana',
      '07': 'Delhi',
      '08': 'Rajasthan',
      '09': 'Uttar Pradesh',
      '10': 'Bihar',
      '11': 'Sikkim',
      '12': 'Arunachal Pradesh',
      '13': 'Nagaland',
      '14': 'Manipur',
      '15': 'Mizoram',
      '16': 'Tripura',
      '17': 'Meghalaya',
      '18': 'Assam',
      '19': 'West Bengal',
      '20': 'Jharkhand',
      '21': 'Odisha',
      '22': 'Chhattisgarh',
      '23': 'Madhya Pradesh',
      '24': 'Gujarat',
      '25': 'Daman & Diu',
      '26': 'Dadra & Nagar Haveli and Daman & Diu',
      '27': 'Maharashtra',
      '28': 'Andhra Pradesh',
      '29': 'Karnataka',
      '30': 'Goa',
      '31': 'Lakshadweep',
      '32': 'Kerala',
      '33': 'Tamil Nadu',
      '34': 'Puducherry',
      '35': 'Andaman & Nicobar Islands',
      '36': 'Telangana',
      '37': 'Andhra Pradesh',
      '38': 'Ladakh',
      '97': 'Other Territory',
      '99': 'Centre Jurisdiction',
    };
    final name = stateNames[code];
    return name != null ? '$code-$name' : trimmed;
  }

  // ---------------------------------------------------------------------------
  // Amount in words (Indian system)
  // ---------------------------------------------------------------------------

  static String _amountInWords(double amount) {
    final totalPaise = (amount.abs() * 100).round();
    final rupees = totalPaise ~/ 100;
    final paise = totalPaise % 100;

    if (rupees == 0 && paise == 0) return 'Zero Only';

    final parts = <String>[];
    if (rupees > 0) {
      parts.add(_convertIndianNumber(rupees));
    }
    if (paise > 0) {
      parts.add('${rupees > 0 ? 'and ' : ''}${_convertBelow1000(paise)} Paise');
    }
    parts.add('Only');
    return parts.join(' ');
  }

  static String _convertIndianNumber(int n) {
    if (n == 0) return 'Zero';

    final parts = <String>[];

    final crore = n ~/ 10000000;
    n %= 10000000;
    if (crore > 0) parts.add('${_convertBelow1000(crore)} Crore');

    final lakh = n ~/ 100000;
    n %= 100000;
    if (lakh > 0) parts.add('${_convertBelow1000(lakh)} Lakh');

    final thousand = n ~/ 1000;
    n %= 1000;
    if (thousand > 0) parts.add('${_convertBelow1000(thousand)} Thousand');

    if (n > 0) parts.add(_convertBelow1000(n));

    return parts.join(' ');
  }

  static String _convertBelow1000(int n) {
    if (n == 0) return '';
    if (n < 100) return _convertBelow100(n);

    final hundred = n ~/ 100;
    final rest = n % 100;
    if (rest == 0) {
      return '${_ones[hundred]} Hundred';
    }
    return '${_ones[hundred]} Hundred ${_convertBelow100(rest)}';
  }

  static String _convertBelow100(int n) {
    if (n < 20) return _ones[n];
    final ten = n ~/ 10;
    final one = n % 10;
    if (one == 0) return _tens[ten];
    return '${_tens[ten]} ${_ones[one]}';
  }

  static const List<String> _ones = [
    'Zero',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];

  static const List<String> _tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];
}
