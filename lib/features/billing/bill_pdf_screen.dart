import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import '../../core/utils/dashboard_button.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/auth/role_guard.dart';
import '../corrections/correction_flow.dart';
import 'bill_utils.dart';

const _hsnCode = '711319';
const _border = pw.BorderSide(width: 0.6);

// Shop details printed on every bill. Leave a value empty to print its label
// with a blank value (bank details) or to skip the line (e-mail).
const _shopName = 'A.G.S.JEWELLERS';
const _shopAddress = ['65, MAIN ROAD,', 'DINDIGUL'];
const _shopGstin = '33CDUPS7377B1Z0';
const _shopEmail = '';
const _bankHolder = '';
const _bankName = '';
const _bankAccount = '';
const _bankBranchIfsc = '';

double _value(Map<String, dynamic> bill, String key) =>
    (bill[key] as num?)?.toDouble() ?? 0;

String _billDate(Map<String, dynamic> bill) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final date = DateTime.tryParse('${bill['created_at']}');
  if (date == null) return '';
  final year = (date.year % 100).toString().padLeft(2, '0');
  return '${date.day.toString().padLeft(2, '0')}-${months[date.month - 1]}-$year';
}

Future<pw.Font> _font(String asset) async =>
    pw.Font.ttf(await rootBundle.load(asset));

/// Bill layout follows the Tax Invoice sample given by the client.
Future<Uint8List> buildBillPdf(Map<String, dynamic> bill) async {
  final tamil = await _font('assets/fonts/NotoSansTamil-Regular.ttf');
  final pdf = pw.Document(
    theme: pw.ThemeData.withFont(
      base: await _font('assets/fonts/NotoSans-Regular.ttf'),
      bold: await _font('assets/fonts/NotoSans-Bold.ttf'),
      // Customer names may be typed in Tamil.
      fontFallback: [tamil],
    ),
  );

  final hasGst = _value(bill, 'cgst') > 0;

  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 22, 28, 22),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(
            child: pw.Text(
              hasGst ? 'Tax Invoice' : 'Invoice',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Container(
            decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6)),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                _partiesAndReferences(bill),
                _itemsTable(bill, hasGst),
                _amountInWords(bill),
                if (hasGst) _taxTable(bill),
                if (hasGst) _taxInWords(bill),
                _declarationAndBank(),
                _signatures(),
              ],
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Center(
            child: pw.Text(
              'This is a Computer Generated Invoice',
              style: const pw.TextStyle(fontSize: 8.5),
            ),
          ),
        ],
      ),
    ),
  );

  return pdf.save();
}

pw.Widget _text(
  String value, {
  double size = 8,
  bool bold = false,
  bool italic = false,
  pw.TextAlign align = pw.TextAlign.left,
  int? maxLines,
}) {
  return pw.Text(
    value,
    textAlign: align,
    maxLines: maxLines,
    style: pw.TextStyle(
      fontSize: size,
      // The whole bill is printed in bold so it stays readable on any printer.
      fontWeight: pw.FontWeight.bold,
      fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
    ),
  );
}

pw.Widget _labelValue(String label, String value, {double labelWidth = 62}) {
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(width: labelWidth, child: _text(label, size: 9)),
      _text(': ', size: 9),
      pw.Expanded(child: _text(value, size: 9, maxLines: 2)),
    ],
  );
}

pw.Widget _partiesAndReferences(Map<String, dynamic> bill) {
  final location = '${bill['location'] ?? ''}'.trim();
  final mobile = '${bill['mobile'] ?? ''}'.trim();
  final date = _billDate(bill);
  final reference = 'EST-${'${bill['estimation_id']}'.padLeft(4, '0')}';

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        flex: 53,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              height: 98,
              padding: const pw.EdgeInsets.fromLTRB(4, 3, 4, 3),
              decoration: const pw.BoxDecoration(
                border: pw.Border(bottom: _border, right: _border),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _text(_shopName, size: 10.5, bold: true),
                  for (final line in _shopAddress) _text(line, size: 9.5),
                  _text('GSTIN/UIN: $_shopGstin', size: 9.5),
                  _text('State Name :  Tamil Nadu, Code : 33', size: 9.5),
                  if (_shopEmail.isNotEmpty)
                    _text('E-Mail : $_shopEmail', size: 9.5),
                ],
              ),
            ),
            pw.Container(
              height: 132,
              padding: const pw.EdgeInsets.fromLTRB(4, 2, 4, 3),
              decoration: const pw.BoxDecoration(
                border: pw.Border(right: _border),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _text('Buyer (Bill to)', size: 8),
                  pw.SizedBox(height: 2),
                  _text(
                    '${bill['customer_name'] ?? ''}',
                    size: 10.5,
                    bold: true,
                    maxLines: 2,
                  ),
                  if (location.isNotEmpty)
                    _text(location, size: 9.5, maxLines: 2),
                  if (mobile.isNotEmpty) _text('Mobile : $mobile', size: 9.5),
                  _labelValue('State Name', 'Tamil Nadu, Code : 33'),
                ],
              ),
            ),
          ],
        ),
      ),
      pw.Expanded(
        flex: 47,
        child: pw.Column(
          children: [
            _referenceRow('Invoice No.', billCode(bill), 'Dated', date),
            _referenceRow('Delivery Note', '', 'Mode/Terms of Payment', ''),
            _referenceRow(
              'Reference No. & Date.',
              '$reference dt. $date',
              'Other References',
              '',
            ),
            _referenceRow("Buyer's Order No.", '', 'Dated', ''),
            _referenceRow('Dispatch Doc No.', '', 'Delivery Note Date', ''),
            _referenceRow('Dispatched through', '', 'Destination', ''),
            pw.Container(
              height: 50,
              padding: const pw.EdgeInsets.fromLTRB(3, 2, 3, 2),
              alignment: pw.Alignment.topLeft,
              child: _text('Terms of Delivery', size: 8.5),
            ),
          ],
        ),
      ),
    ],
  );
}

pw.Widget _referenceRow(
  String leftLabel,
  String leftValue,
  String rightLabel,
  String rightValue,
) {
  pw.Widget cell(String label, String value, {bool divider = false}) {
    return pw.Expanded(
      child: pw.Container(
        height: 30,
        padding: const pw.EdgeInsets.fromLTRB(3, 2, 3, 1),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            bottom: _border,
            right: divider ? _border : pw.BorderSide.none,
          ),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _text(label, size: 8.5),
            if (value.isNotEmpty) _text(value, size: 9.5, bold: true),
          ],
        ),
      ),
    );
  }

  return pw.Row(
    children: [
      cell(leftLabel, leftValue, divider: true),
      cell(rightLabel, rightValue),
    ],
  );
}

pw.TableRow _itemRow({
  String sl = '',
  pw.Widget? description,
  String hsn = '',
  String quantity = '',
  String rate = '',
  String per = '',
  String amount = '',
  bool boldAmount = false,
  pw.BoxDecoration? decoration,
  double amountSize = 9.5,
}) {
  pw.Widget cell(pw.Widget child) => pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(3, 2, 3, 2),
        child: child,
      );

  return pw.TableRow(
    decoration: decoration,
    children: [
      cell(_text(sl, size: 9, align: pw.TextAlign.center)),
      cell(description ?? pw.SizedBox()),
      cell(_text(hsn, size: 9)),
      cell(_text(quantity, size: 9, bold: true, align: pw.TextAlign.right)),
      cell(_text(rate, size: 9, align: pw.TextAlign.right)),
      cell(_text(per, size: 8, align: pw.TextAlign.left)),
      cell(
        _text(
          amount,
          size: amountSize,
          bold: boldAmount,
          align: pw.TextAlign.right,
        ),
      ),
    ],
  );
}

pw.TableRow _chargeRow(String label, String amount, {String? prefix}) {
  return _itemRow(
    description: pw.Row(
      children: [
        if (prefix != null) _text(prefix, size: 9, italic: true),
        pw.Expanded(
          child: _text(
            label,
            size: 9.5,
            bold: true,
            italic: true,
            align: pw.TextAlign.right,
          ),
        ),
      ],
    ),
    amount: amount,
    boldAmount: true,
  );
}

pw.Widget _itemsTable(Map<String, dynamic> bill, bool hasGst) {
  final stone = _value(bill, 'stone_weight');
  final wastage = _value(bill, 'wastage_value');
  final making = _value(bill, 'making_charges');
  final discount = _value(bill, 'discount');
  final roundOff = _value(bill, 'round_off');
  final exchange = _value(bill, 'exchange_amount');
  final gstRate = _value(bill, 'gst_rate');
  final quantity =
      '${_value(bill, 'net_gold_weight').toStringAsFixed(3)} GMS';
  final item = '${bill['item_name'] ?? ''}'.toUpperCase();
  final purity = '${bill['purity'] ?? ''}'.toUpperCase();

  final charges = <pw.TableRow>[
    if (wastage > 0)
      _chargeRow(
        'WASTAGE @ ${_value(bill, 'wastage_percentage').toStringAsFixed(2)}%',
        formatIndian(wastage),
      ),
    if (making > 0) _chargeRow('MAKING CHARGES', formatIndian(making)),
    if (discount > 0)
      _chargeRow(
        'DISCOUNT',
        '(-)${formatIndian(discount)}',
        prefix: 'Less :',
      ),
    if (hasGst) ...[
      _chargeRow(
        'CGST @ ${(gstRate / 2).toStringAsFixed(2)}%',
        formatIndian(_value(bill, 'cgst')),
      ),
      _chargeRow(
        'SGST @ ${(gstRate / 2).toStringAsFixed(2)}%',
        formatIndian(_value(bill, 'sgst')),
      ),
    ],
    if (exchange > 0)
      _chargeRow(
        'EXCHANGE (NET ${_value(bill, 'exchange_net_weight').toStringAsFixed(3)} G)',
        '(-)${formatIndian(exchange)}',
        prefix: 'Less :',
      ),
    if (roundOff != 0)
      _chargeRow(
        'ROUND OFF',
        roundOff < 0
            ? '(-)${formatIndian(roundOff)}'
            : formatIndian(roundOff),
        prefix: roundOff < 0 ? 'Less :' : null,
      ),
  ];

  // The sample keeps the Total row at the same height whatever the items.
  final used = 2 + charges.length + (stone > 0 ? 1 : 0) + (exchange > 0 ? 1 : 0);
  final filler = (230 - used * 15).clamp(12, 230).toDouble();

  const rowLine = pw.BoxDecoration(
    border: pw.Border(top: _border, bottom: _border),
  );

  return pw.Table(
    border: const pw.TableBorder(verticalInside: _border),
    columnWidths: const {
      0: pw.FixedColumnWidth(20),
      1: pw.FlexColumnWidth(),
      2: pw.FixedColumnWidth(48),
      3: pw.FixedColumnWidth(64),
      4: pw.FixedColumnWidth(54),
      5: pw.FixedColumnWidth(30),
      6: pw.FixedColumnWidth(80),
    },
    children: [
      pw.TableRow(
        decoration: rowLine,
        children: [
          for (final title in const [
            'SI\nNo.',
            'Description of Goods',
            'HSN/SAC',
            'Quantity',
            'Rate',
            'per',
            'Amount',
          ])
            pw.Padding(
              padding: const pw.EdgeInsets.all(2),
              child: _text(
                title,
                size: 8.5,
                align: title == 'Description of Goods' || title == 'SI\nNo.'
                    ? pw.TextAlign.center
                    : pw.TextAlign.right,
              ),
            ),
        ],
      ),
      _itemRow(
        sl: '1',
        description: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _text('$item - $purity', size: 10, bold: true),
            if (stone > 0)
              _text(
                'Gross Wt: ${_value(bill, 'gross_weight').toStringAsFixed(3)} g, '
                'Stone Wt: ${stone.toStringAsFixed(3)} g',
                size: 7.5,
              ),
            if (exchange > 0)
              _text(
                'Exchange Wt: ${_value(bill, 'exchange_weight').toStringAsFixed(3)} g, '
                'Wastage: ${_value(bill, 'exchange_wastage_percentage').toStringAsFixed(2)}%, '
                'Net: ${_value(bill, 'exchange_net_weight').toStringAsFixed(3)} g '
                '@ ${formatIndian(_value(bill, 'exchange_rate'))}/g',
                size: 7.5,
              ),
          ],
        ),
        hsn: _hsnCode,
        quantity: quantity,
        rate: formatIndian(_value(bill, 'gold_rate')),
        per: 'GMS',
        amount: formatIndian(_value(bill, 'gold_value')),
        boldAmount: true,
        amountSize: 10,
      ),
      ...charges,
      _itemRow(description: pw.SizedBox(height: filler)),
      _itemRow(
        description: _text('Total', size: 9.5, align: pw.TextAlign.right),
        quantity: quantity,
        amount: '₹ ${formatIndian(_value(bill, 'total'))}',
        boldAmount: true,
        amountSize: 11,
        decoration: rowLine,
      ),
    ],
  );
}

pw.Widget _amountInWords(Map<String, dynamic> bill) {
  return pw.Padding(
    padding: const pw.EdgeInsets.fromLTRB(4, 2, 4, 3),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _text('Amount Chargeable (in words)', size: 8.5),
            _text('E. & O.E', size: 8.5, italic: true),
          ],
        ),
        pw.SizedBox(height: 2),
        _text(amountInWords(_value(bill, 'total')), size: 10.5, bold: true),
      ],
    ),
  );
}

// Tax summary: HSN/SAC | Taxable Value | CGST (Rate, Amount) |
// SGST/UTGST (Rate, Amount) | Total Tax Amount.
pw.Widget _taxTable(Map<String, dynamic> bill) {
  final taxable = formatIndian(_value(bill, 'taxable_value'));
  final cgst = _value(bill, 'cgst');
  final sgst = _value(bill, 'sgst');
  final halfRate = '${(_value(bill, 'gst_rate') / 2).toStringAsFixed(2)}%';
  final totalTax = formatIndian(cgst + sgst);

  const taxableWidth = 70.0;
  const rateWidth = 38.0;
  const amountWidth = 62.0;
  const totalWidth = 72.0;

  pw.Widget cell(
    String value, {
    double? width,
    double height = 14,
    bool bold = false,
    pw.TextAlign align = pw.TextAlign.right,
  }) {
    final box = pw.Container(
      width: width,
      height: height,
      alignment: align == pw.TextAlign.center
          ? pw.Alignment.center
          : align == pw.TextAlign.left
              ? pw.Alignment.centerLeft
              : pw.Alignment.centerRight,
      padding: const pw.EdgeInsets.symmetric(horizontal: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(right: _border, bottom: _border),
      ),
      child: _text(value, size: 8.5, bold: bold, align: align),
    );
    return width == null ? pw.Expanded(child: box) : box;
  }

  pw.Widget taxGroup(String title, String rate, String amount) {
    return pw.Column(
      children: [
        cell(title, width: rateWidth + amountWidth, align: pw.TextAlign.center),
        pw.Row(
          children: [
            cell(rate, width: rateWidth),
            cell(amount, width: amountWidth),
          ],
        ),
      ],
    );
  }

  pw.Widget dataRow(
    String hsn,
    String taxableValue,
    String cgstRate,
    String cgstAmount,
    String sgstRate,
    String sgstAmount,
    String total, {
    bool bold = false,
  }) {
    return pw.Row(
      children: [
        cell(hsn, bold: bold, align: bold ? pw.TextAlign.right : pw.TextAlign.left),
        cell(taxableValue, width: taxableWidth, bold: bold),
        cell(cgstRate, width: rateWidth, bold: bold),
        cell(cgstAmount, width: amountWidth, bold: bold),
        cell(sgstRate, width: rateWidth, bold: bold),
        cell(sgstAmount, width: amountWidth, bold: bold),
        cell(total, width: totalWidth, bold: bold),
      ],
    );
  }

  return pw.Container(
    decoration: const pw.BoxDecoration(border: pw.Border(top: _border)),
    child: pw.Column(
      children: [
        pw.Row(
          children: [
            cell('HSN/SAC', height: 28, align: pw.TextAlign.center),
            cell('Taxable\nValue',
                width: taxableWidth, height: 28, align: pw.TextAlign.center),
            taxGroup('CGST', 'Rate', 'Amount'),
            taxGroup('SGST/UTGST', 'Rate', 'Amount'),
            cell('Total\nTax Amount',
                width: totalWidth, height: 28, align: pw.TextAlign.center),
          ],
        ),
        dataRow(_hsnCode, taxable, halfRate, formatIndian(cgst), halfRate,
            formatIndian(sgst), totalTax),
        dataRow('Total', taxable, '', formatIndian(cgst), '',
            formatIndian(sgst), totalTax,
            bold: true),
      ],
    ),
  );
}

pw.Widget _taxInWords(Map<String, dynamic> bill) {
  final tax = _value(bill, 'cgst') + _value(bill, 'sgst');
  return pw.Padding(
    padding: const pw.EdgeInsets.fromLTRB(4, 3, 4, 1),
    child: pw.Row(
      children: [
        _text('Tax Amount (in words) :  ', size: 8.5),
        pw.Expanded(child: _text(amountInWords(tax), size: 10, bold: true)),
      ],
    ),
  );
}

pw.Widget _declarationAndBank() {
  pw.Widget bankRow(String label, String value) => pw.Row(
        children: [
          pw.SizedBox(width: 82, child: _text(label, size: 8.5)),
          _text(': ', size: 8.5),
          pw.Expanded(child: _text(value, size: 9, bold: true, maxLines: 1)),
        ],
      );

  return pw.Padding(
    padding: const pw.EdgeInsets.fromLTRB(4, 2, 4, 3),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _text('Declaration', size: 8.5),
              _text(
                'We declare that this invoice shows the actual price of the '
                'goods described and that all particulars are true and '
                'correct.',
                size: 8.5,
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _text("Company's Bank Details", size: 8.5),
              bankRow("A/c Holder's Name", _bankHolder),
              bankRow('Bank Name', _bankName),
              bankRow('A/c No.', _bankAccount),
              bankRow('Branch & IFS Code', _bankBranchIfsc),
            ],
          ),
        ),
      ],
    ),
  );
}

pw.Widget _signatures() {
  return pw.Container(
    height: 62,
    decoration: const pw.BoxDecoration(border: pw.Border(top: _border)),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(4),
            child: _text("Customer's Seal and Signature", size: 8.5),
          ),
        ),
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(4),
            decoration: const pw.BoxDecoration(
              border: pw.Border(left: _border),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _text('for $_shopName', size: 9, bold: true),
                _text('Authorised Signatory', size: 8.5),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class BillPdfScreen extends StatelessWidget {
  final Map<String, dynamic> bill;

  const BillPdfScreen({super.key, required this.bill});

  String get _fileName => 'AGS_Bill_${billCode(bill).replaceAll('/', '-')}';

  Future<void> _savePdf(BuildContext context) async {
    try {
      final bytes = await buildBillPdf(bill);
      await FileSaver.instance.saveFile(
        name: _fileName,
        bytes: bytes,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bill saved successfully.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to save bill: $e')),
      );
    }
  }

  Future<void> _printPdf(BuildContext context) async {
    try {
      // Opens the printer dialog (browser print on Chrome, system print on
      // the phone) with the bill sized exactly for A4.
      await Printing.layoutPdf(
        name: _fileName,
        format: PdfPageFormat.a4,
        onLayout: (_) => buildBillPdf(bill),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to print bill: $e')),
      );
    }
  }

  Future<void> _sharePdf(BuildContext context) async {
    try {
      final bytes = await buildBillPdf(bill);
      await Printing.sharePdf(bytes: bytes, filename: '$_fileName.pdf');
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to share bill: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AuthSession.canOpenBill(bill)) return const AccessDeniedScreen();

    return Scaffold(
      appBar: AppBar(
        title: Text('Bill ${billCode(bill)}'),
        actions: [
          const DashboardButton(),
          if (AuthSession.can(AppPermission.corrections))
            TextButton.icon(
              onPressed: () => openEstimationCorrection(
                context,
                bill['estimation_id'] as int?,
              ),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Correct'),
            ),
        ],
      ),
      body: PdfPreview(
        build: (format) => buildBillPdf(bill),
        pdfFileName: '$_fileName.pdf',
        allowPrinting: false,
        allowSharing: true,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        maxPageWidth: 700,
        padding: const EdgeInsets.all(16),
        previewPageMargin: const EdgeInsets.all(12),
        onError: (context, error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to generate bill.\n\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _savePdf(context),
                  icon: const Icon(Icons.save_alt),
                  label: const Text('Save PDF'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _printPdf(context),
                  icon: const Icon(Icons.print),
                  label: const Text('Print Bill'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _sharePdf(context),
                  icon: const Icon(Icons.share),
                  label: const Text('Share / WhatsApp'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
