import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import '../../../../core/utils/dashboard_button.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/printing/thermal_direct_printer.dart';
import 'thermal_estimation.dart';

class PdfPreviewScreen extends StatelessWidget {
  final String customerName;
  final String mobileNumber;
  final String itemName;
  final String purity;
  final double goldRate;
  final double grossWeight;
  final double stoneWeight;
  final double netGoldWeight;
  final double wastagePercentage;
  final double wastageWeight;
  final double wastageValue;
  final String makingChargeType;
  final double makingChargeInput;
  final double makingCharges;
  final String gstType;
  final double gstValue;
  final double goldValue;
  final double subtotal;
  final double estimatedTotal;
  final double discount;

  /// Optional old-gold exchange, taken off the payable amount (after GST).
  final double exchangeWeight;
  final double exchangeWastage; // percent
  final double exchangeRate; // Rs. per gram
  final double exchangeAmount; // amount deducted, 0 when no exchange
  double get exchangeNetWeight => exchangeWeight - exchangeWeight * exchangeWastage / 100;

  const PdfPreviewScreen({
    super.key,
    required this.customerName,
    required this.mobileNumber,
    required this.itemName,
    required this.purity,
    required this.goldRate,
    required this.grossWeight,
    required this.stoneWeight,
    required this.netGoldWeight,
    required this.wastagePercentage,
    required this.wastageWeight,
    required this.wastageValue,
    required this.makingChargeType,
    required this.makingChargeInput,
    required this.makingCharges,
    required this.gstType,
    required this.gstValue,
    required this.goldValue,
    required this.subtotal,
    required this.estimatedTotal,
    this.discount = 0,
    this.exchangeWeight = 0,
    this.exchangeWastage = 0,
    this.exchangeRate = 0,
    this.exchangeAmount = 0,
  });

  // Maroon + gold theme, same colours as the app.
  static const PdfColor maroon = PdfColor.fromInt(0xFF642923);
  static const PdfColor deepMaroon = PdfColor.fromInt(0xFF4E201C);
  static const PdfColor gold = PdfColor.fromInt(0xFFE8B83F);
  static const PdfColor goldLight = PdfColor.fromInt(0xFFF4D887);
  static const PdfColor pageBg = PdfColor.fromInt(0xFFFFF8ED);
  static const PdfColor cardBg = PdfColor.fromInt(0xFFFFFDF8);
  static const PdfColor textColor = PdfColor.fromInt(0xFF3F2924);
  static const PdfColor lineColor = PdfColor.fromInt(0xFFE5D2B8);

  Future<pw.MemoryImage> _loadLogo() async {
    final data = await rootBundle.load('assets/images/ags_gold_logo_small.png');
    return pw.MemoryImage(data.buffer.asUint8List());
  }

  Future<pw.MemoryImage> _loadImage(String asset) async {
    final data = await rootBundle.load(asset);
    return pw.MemoryImage(data.buffer.asUint8List());
  }

  Future<pw.Font> _font(String asset) async =>
      pw.Font.ttf(await rootBundle.load(asset));

  Future<pw.ThemeData> _loadPdfTheme() async {
    // Noto Sans has the rupee sign and the Tamil font is the fallback, so
    // Tamil customer names and the Tamil address print correctly.
    return pw.ThemeData.withFont(
      base: await _font('assets/fonts/NotoSans-Regular.ttf'),
      bold: await _font('assets/fonts/NotoSans-Bold.ttf'),
      fontFallback: [await _font('assets/fonts/NotoSansTamil-Bold.ttf')],
    );
  }

  String _safe(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? '-' : trimmed;
  }

  String _money(double value) => 'Rs. ${value.toStringAsFixed(2)}';

  String _weight(double value) => '${value.toStringAsFixed(3)} g';

  Future<Uint8List> _generatePdf(PdfPageFormat format) async {
    final logo = await _loadLogo();
    // "AGS" in the shop-board lettering and "ஜுவல்லர்ஸ்" (pictures, because the
    // PDF library cannot join Tamil letters by itself).
    final tamilName = await _loadImage('assets/images/ags_tamil_jewellers.png');
    final titleImage = await _loadImage('assets/images/ags_title.png');
    final tamilAddress =
        await _loadImage('assets/images/ags_tamil_address.png');
    final pdfTheme = await _loadPdfTheme();
    final pdf = pw.Document(theme: pdfTheme);

    pdf.addPage(
      pw.Page(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(20, 16, 20, 16),
          buildBackground: (context) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Container(color: pageBg),
          ),
        ),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _header(logo, titleImage, tamilName, tamilAddress),
              pw.SizedBox(height: 5),
              _estimationPill(),
              pw.SizedBox(height: 7),
              _section(
                title: 'Customer Details',
                icon: '1',
                rows: [
                  _row('Customer Name', _safe(customerName)),
                  _row('Mobile Number', _safe(mobileNumber)),
                ],
              ),
              pw.SizedBox(height: 6),
              _section(
                title: 'Jewellery Details',
                icon: '2',
                rows: [
                  _row('Item', _safe(itemName)),
                  _row('Purity', _safe(purity)),
                  _row('Gold Rate', '${_money(goldRate)} / g'),
                  _row('Gross Weight', _weight(grossWeight)),
                  _row('Stone Weight', _weight(stoneWeight)),
                  _row('Net Gold Weight', _weight(netGoldWeight)),
                ],
              ),
              pw.SizedBox(height: 6),
              _section(
                title: 'Charges',
                icon: '3',
                rows: [
                  _row('Gold Value', _money(goldValue)),
                  _row('Wastage', '${wastagePercentage.toStringAsFixed(2)} %'),
                  _row('Wastage Weight', _weight(wastageWeight)),
                  _row('Wastage Value', _money(wastageValue)),
                  _row('Making Charges', _money(makingCharges)),
                  _row('Stone Charges', _money(0)),
                  _row('Other Charges', _money(0)),
                ],
              ),
              pw.SizedBox(height: 6),
              if (exchangeAmount > 0) ...[
                _section(
                  title: 'Exchange',
                  icon: '4',
                  rows: [
                    _row('Exchange Weight', _weight(exchangeWeight)),
                    _row('Exchange Wastage', '${exchangeWastage.toStringAsFixed(2)} %'),
                    _row('Exchange Rate', '${_money(exchangeRate)} / g'),
                    _row('Net Exchange Weight', _weight(exchangeNetWeight)),
                    _row('Exchange Amount', _money(exchangeAmount), bold: true),
                  ],
                ),
                pw.SizedBox(height: 6),
              ],
              _section(
                title: 'Summary',
                icon: exchangeAmount > 0 ? '5' : '4',
                rows: [
                  _row('Subtotal', _money(subtotal), bold: true),
                  if (discount > 0)
                    _row('Discount', '- ${_money(discount)}', bold: true),
                  _row('GST ($gstType)', _money(gstValue), bold: true),
                  if (exchangeAmount > 0)
                    _row('Exchange', '- ${_money(exchangeAmount)}', bold: true),
                ],
              ),
              pw.SizedBox(height: 8),
              _totalBar(),
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  'This is an estimation only.',
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: maroon,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  pw.Widget _header(
    pw.MemoryImage logo,
    pw.MemoryImage titleImage,
    pw.MemoryImage tamilName,
    pw.MemoryImage tamilAddress,
  ) {
    return pw.Container(
      height: 108,
      padding: const pw.EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: pw.BoxDecoration(
        color: maroon,
        border: pw.Border.all(color: gold, width: 1.3),
        borderRadius: pw.BorderRadius.circular(9),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Image(logo, height: 90, fit: pw.BoxFit.contain),
          pw.SizedBox(width: 14),
          pw.Expanded(
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Image(titleImage, height: 36),
                pw.SizedBox(height: 3),
                // Tamil text is printed from pictures, because the PDF library
                // cannot join Tamil letters correctly by itself.
                pw.Image(tamilName, height: 17),
                pw.SizedBox(height: 3),
                pw.Image(tamilAddress, height: 8.5),
              ],
            ),
          ),
          pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'Ph: 90424 39739',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: gold,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                'Ph: 94433 93660',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: gold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _estimationPill() {
    return pw.Container(
      height: 24,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: deepMaroon,
        border: pw.Border.all(color: gold, width: 1),
        borderRadius: pw.BorderRadius.circular(12),
      ),
      child: pw.Text(
        'ESTIMATION',
        style: pw.TextStyle(
          fontSize: 12,
          fontWeight: pw.FontWeight.bold,
          letterSpacing: 4,
          color: gold,
        ),
      ),
    );
  }

  pw.Widget _totalBar() {
    return pw.Container(
      height: 46,
      padding: const pw.EdgeInsets.symmetric(horizontal: 16),
      decoration: pw.BoxDecoration(
        color: maroon,
        border: pw.Border.all(color: gold, width: 1.3),
        borderRadius: pw.BorderRadius.circular(9),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Container(
            width: 30,
            height: 30,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: gold, width: 1.2),
              borderRadius: pw.BorderRadius.circular(15),
            ),
            child: pw.Text(
              'Rs',
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: gold,
              ),
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Container(width: 1, height: 32, color: gold),
          pw.SizedBox(width: 12),
          pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'ESTIMATED TOTAL',
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.4,
                  color: goldLight,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                _money(estimatedTotal),
                style: pw.TextStyle(
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: gold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _section({
    required String title,
    required String icon,
    required List<pw.Widget> rows,
  }) {
    return pw.Container(
      decoration: pw.BoxDecoration(
        color: cardBg,
        border: pw.Border.all(color: gold, width: 0.8),
        borderRadius: pw.BorderRadius.circular(9),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            height: 22,
            padding: const pw.EdgeInsets.symmetric(horizontal: 8),
            decoration: const pw.BoxDecoration(
              color: maroon,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(8),
                topRight: pw.Radius.circular(8),
              ),
            ),
            child: pw.Row(
              children: [
                pw.Container(
                  width: 18,
                  height: 16,
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(
                    color: gold,
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Text(
                    icon,
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: maroon,
                    ),
                  ),
                ),
                pw.SizedBox(width: 7),
                pw.Text(
                  title,
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                    color: gold,
                  ),
                ),
              ],
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(10, 0, 10, 1),
            child: pw.Column(children: rows),
          ),
        ],
      ),
    );
  }

  pw.Widget _row(String label, String value, {bool bold = false}) {
    return pw.Container(
      height: 17,
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: lineColor, width: 0.5),
        ),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.SizedBox(
            width: 150,
            child: pw.Text(
              label,
              maxLines: 1,
              style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: textColor,
              ),
            ),
          ),
          pw.SizedBox(
            width: 10,
            child: pw.Text(
              ':',
              style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: textColor,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              maxLines: 1,
              style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: bold ? maroon : textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _savePdf(BuildContext context) async {
    try {
      final bytes = await _generatePdf(PdfPageFormat.a4);
      await FileSaver.instance.saveFile(
        name: 'Gold_Shop_Estimation_${DateTime.now().millisecondsSinceEpoch}',
        bytes: bytes,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF saved successfully.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to save PDF: $e')),
      );
    }
  }

  Future<void> _printThermal(BuildContext context) async {
    try {
      // 3 inch (80 mm) thermal roll slip.
      await Printing.layoutPdf(
        name: 'Gold_Shop_Estimation_Thermal',
        format: PdfPageFormat.roll80,
        onLayout: (_) => buildThermalEstimationPdf(
          customerName: customerName,
          mobileNumber: mobileNumber,
          itemName: itemName,
          purity: purity,
          goldRate: goldRate,
          grossWeight: grossWeight,
          stoneWeight: stoneWeight,
          netGoldWeight: netGoldWeight,
          wastagePercentage: wastagePercentage,
          wastageWeight: wastageWeight,
          wastageValue: wastageValue,
          makingCharges: makingCharges,
          gstType: gstType,
          gstValue: gstValue,
          goldValue: goldValue,
          subtotal: subtotal,
          estimatedTotal: estimatedTotal,
          discount: discount,
          exchangeWeight: exchangeWeight,
          exchangeWastage: exchangeWastage,
          exchangeRate: exchangeRate,
          exchangeAmount: exchangeAmount,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to print slip: $e')),
      );
    }
  }

  Future<Uint8List> _thermalPdf(double widthMm) => buildThermalEstimationPdf(
        customerName: customerName,
        mobileNumber: mobileNumber,
        itemName: itemName,
        purity: purity,
        goldRate: goldRate,
        grossWeight: grossWeight,
        stoneWeight: stoneWeight,
        netGoldWeight: netGoldWeight,
        wastagePercentage: wastagePercentage,
        wastageWeight: wastageWeight,
        wastageValue: wastageValue,
        makingCharges: makingCharges,
        gstType: gstType,
        gstValue: gstValue,
        goldValue: goldValue,
        subtotal: subtotal,
        estimatedTotal: estimatedTotal,
        discount: discount,
        exchangeWeight: exchangeWeight,
        exchangeWastage: exchangeWastage,
        exchangeRate: exchangeRate,
        exchangeAmount: exchangeAmount,
        pageWidthMm: widthMm,
      );

  Future<void> _sharePdf(BuildContext context) async {
    try {
      final bytes = await _generatePdf(PdfPageFormat.a4);
      await Printing.sharePdf(bytes: bytes, filename: 'Gold_Shop_Estimation.pdf');
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to share PDF: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Preview'),
        actions: const [DashboardButton()],
      ),
      body: PdfPreview(
        build: (format) => _generatePdf(format),
        pdfFileName: 'Gold_Shop_Estimation.pdf',
        allowPrinting: true,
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
              'Unable to generate PDF.\n\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Both slip print buttons share one row.
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => printSlipDirect(context, _thermalPdf),
                      icon: const Icon(Icons.bluetooth_connected),
                      label: const Text(
                        'Print Slip (BT / USB / WiFi)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _printThermal(context),
                      icon: const Icon(Icons.print_outlined),
                      label: const Text(
                        'Print Slip (system dialog)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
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
                child: ElevatedButton.icon(
                  onPressed: () => _sharePdf(context),
                  icon: const Icon(Icons.share),
                  label: const Text('Share / WhatsApp'),
                ),
              ),
            ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
