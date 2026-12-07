import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'stock_repository.dart';

/// Jewellery barcode loop tag: 100 mm x 15 mm.
///   - main body 65 mm x 15 mm (folds in the middle, at 32.5 mm)
///   - narrow tail 35 mm x 3 mm (left blank)
/// Left half: Item Code + Code 128 barcode (encodes the Item Code only).
/// Right half: purity and Gross / Stone / Net weights.
///
/// The PDF holds only what is printed. Outline and fold-line guides exist
/// only in the on-screen preview (see tag_preview_screen.dart).
class LoopTagPdf {
  LoopTagPdf._();

  static const double mm = PdfPageFormat.mm;
  static const double tagWidth = 100 * mm;
  static const double tagHeight = 15 * mm;
  static const double bodyWidth = 65 * mm;
  static const double tailWidth = 35 * mm;
  static const double tailHeight = 3 * mm;

  /// Page is exactly 100 mm x 15 mm with no margins.
  static const PdfPageFormat pageFormat =
      PdfPageFormat(tagWidth, tagHeight, marginAll: 0);

  static String _w(dynamic v) =>
      ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);

  static Future<Uint8List> build(List<Map<String, dynamic>> items) async {
    final regular =
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    final bold =
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    final doc = pw.Document(title: 'AGS Loop Tags');

    for (final item in items) {
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => _tag(item, regular, bold),
        ),
      );
    }
    return doc.save();
  }

  static pw.Widget _tag(Map<String, dynamic> item, pw.Font regular, pw.Font bold) {
    final code = '${item['item_code']}';
    const half = bodyWidth / 2;

    final body = pw.SizedBox(
      width: bodyWidth,
      height: tagHeight,
      child: pw.Row(
        children: [
          // Left half: code + barcode (29 mm wide leaves 1.75 mm quiet zone
          // each side inside the 32.5 mm half).
          pw.SizedBox(
            width: half,
            height: tagHeight,
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text(code, style: pw.TextStyle(font: bold, fontSize: 7.5)),
                pw.SizedBox(height: 0.6 * mm),
                pw.BarcodeWidget(
                  barcode: Barcode.code128(),
                  data: code,
                  width: 29 * mm,
                  height: 7.5 * mm,
                  drawText: false,
                  color: PdfColors.black,
                ),
              ],
            ),
          ),
          // Right half: purity + Gross / Stone / Net.
          pw.Container(
            width: half,
            height: tagHeight,
            padding: pw.EdgeInsets.only(left: 3 * mm),
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(StockRepository.purityLabel('${item['purity'] ?? ''}'),
                    style: pw.TextStyle(font: bold, fontSize: 7.5)),
                _row('Gross', _w(item['gross_weight']), regular, bold),
                _row('Stone', _w(item['stone_weight']), regular, bold),
                _row('Net', _w(item['net_weight']), regular, bold, strong: true),
              ],
            ),
          ),
        ],
      ),
    );

    // Tail is blank; it is part of the label shape, so nothing is drawn.
    return pw.SizedBox(
      width: tagWidth,
      height: tagHeight,
      child: pw.Stack(children: [pw.Positioned(left: 0, top: 0, child: body)]),
    );
  }

  static pw.Widget _row(String label, String value, pw.Font regular,
      pw.Font bold,
      {bool strong = false}) {
    final style = pw.TextStyle(font: strong ? bold : regular, fontSize: 5.8);
    return pw.Row(children: [
      pw.SizedBox(width: 8 * mm, child: pw.Text(label, style: style)),
      pw.Text(': $value g', style: style),
    ]);
  }
}
