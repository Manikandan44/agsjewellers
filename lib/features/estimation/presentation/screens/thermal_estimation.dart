import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Future<pw.Font> _font(String asset) async =>
    pw.Font.ttf(await rootBundle.load(asset));

String _money(double value) => 'Rs. ${value.toStringAsFixed(2)}';

String _weight(double value) => '${value.toStringAsFixed(3)} g';

String _now() {
  final d = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}  ${two(d.hour)}:${two(d.minute)}';
}

/// Estimation slip for a 3 inch (80 mm) thermal roll printer.
///
/// Thermal printers print black only, so everything is black and bold. The
/// page height follows the content, so no paper is wasted.
Future<Uint8List> buildThermalEstimationPdf({
  required String customerName,
  required String mobileNumber,
  required String itemName,
  required String purity,
  required double goldRate,
  required double grossWeight,
  required double stoneWeight,
  required double netGoldWeight,
  required double wastagePercentage,
  required double wastageWeight,
  required double wastageValue,
  required double makingCharges,
  required String gstType,
  required double gstValue,
  required double goldValue,
  required double subtotal,
  required double estimatedTotal,
  double discount = 0,
  double exchangeWeight = 0,
  double exchangeWastage = 0,
  double exchangeRate = 0,
  double exchangeAmount = 0,

  /// Width of the page in mm: 80 for the system print dialog, 72 (80 mm roll)
  /// or 48 (58 mm roll) for direct Bluetooth / USB printing, where the slip is
  /// drawn exactly as wide as the printer's print head.
  double pageWidthMm = 80,
}) async {
  final bold = await _font('assets/fonts/NotoSans-Bold.ttf');
  final tamil = await _font('assets/fonts/NotoSansTamil-Bold.ttf');
  final pdf = pw.Document(
    theme: pw.ThemeData.withFont(
      base: bold,
      bold: bold,
      fontFallback: [tamil],
    ),
  );

  pw.Widget text(
    String value, {
    double size = 9,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Text(
      value,
      textAlign: align,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.black,
      ),
    );
  }

  pw.Widget line() => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Divider(
          height: 2,
          thickness: 1,
          color: PdfColors.black,
        ),
      );

  pw.Widget row(String label, String value, {double size = 9}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(flex: 5, child: text(label, size: size)),
          pw.SizedBox(width: 4),
          pw.Expanded(
            flex: 6,
            child: text(value, size: size, align: pw.TextAlign.right),
          ),
        ],
      ),
    );
  }

  final mobile = mobileNumber.trim();

  final narrow = pageWidthMm < 60;
  final sideMargin = (pageWidthMm >= 80 ? 4 : 1.5) * PdfPageFormat.mm;
  final format = PdfPageFormat(
    pageWidthMm * PdfPageFormat.mm,
    double.infinity,
    marginLeft: sideMargin,
    marginRight: sideMargin,
    marginTop: 4 * PdfPageFormat.mm,
    marginBottom: 8 * PdfPageFormat.mm,
  );

  pdf.addPage(
    pw.Page(
      pageFormat: format,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          text('AGS JEWELLERS', size: narrow ? 13 : 16, align: pw.TextAlign.center),
          text('65, Main Road, Dindigul - 624001',
              size: 8.5, align: pw.TextAlign.center),
          text('Ph: 90424 39739, 94433 93660',
              size: 8.5, align: pw.TextAlign.center),
          line(),
          text('ESTIMATION', size: 13, align: pw.TextAlign.center),
          text(_now(), size: 8.5, align: pw.TextAlign.center),
          line(),
          row('Customer', customerName.trim().isEmpty ? '-' : customerName.trim()),
          if (mobile.isNotEmpty) row('Mobile', mobile),
          row('Item', itemName.trim().isEmpty ? '-' : itemName.trim()),
          line(),
          row('Purity', purity),
          row('Gold Rate', '${_money(goldRate)} / g'),
          row('Gross Wt', _weight(grossWeight)),
          if (stoneWeight > 0) row('Stone Wt', _weight(stoneWeight)),
          row('Net Wt', _weight(netGoldWeight)),
          line(),
          row('Gold Value', _money(goldValue)),
          row(
            'Wastage ${wastagePercentage.toStringAsFixed(2)}%',
            _money(wastageValue),
          ),
          row('Wastage Wt', _weight(wastageWeight), size: 8),
          row('Making', _money(makingCharges)),
          row('Subtotal', _money(subtotal)),
          if (discount > 0) row('Discount', '- ${_money(discount)}'),
          row('GST ($gstType)', _money(gstValue)),
          if (exchangeAmount > 0) ...[
            row('Exchange Wt', _weight(exchangeWeight), size: 8),
            row('Exch Wastage', '${exchangeWastage.toStringAsFixed(2)} %', size: 8),
            row('Exch Rate', '${_money(exchangeRate)} / g', size: 8),
            row('Net Exch Wt',
                _weight(exchangeWeight - exchangeWeight * exchangeWastage / 100),
                size: 8),
            row('Exchange', '- ${_money(exchangeAmount)}'),
          ],
          pw.SizedBox(height: 4),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 1.4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                text('TOTAL', size: 12),
                text(_money(estimatedTotal), size: 13),
              ],
            ),
          ),
          pw.SizedBox(height: 6),
          text('This is an estimation only.',
              size: 8, align: pw.TextAlign.center),
          text('Thank you! Visit again.',
              size: 8, align: pw.TextAlign.center),
        ],
      ),
    ),
  );

  return pdf.save();
}
