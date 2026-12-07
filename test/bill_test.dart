import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gold_shop_app/features/billing/bill_pdf_screen.dart';
import 'package:gold_shop_app/features/billing/bill_utils.dart';
import 'package:gold_shop_app/features/estimation/presentation/screens/preview_screen.dart';

Map<String, dynamic> _bill({
  double goldValue = 100000.555,
  double wastage = 8000.333,
  double making = 5000.111,
  double discount = 1000,
  double gst = 3360,
}) {
  return buildBillRow(
    customerName: 'Test Customer',
    mobile: '9000000000',
    itemName: 'Gold Ring',
    purity: '22K - KDM-916',
    goldRate: 10000,
    grossWeight: 10.5,
    stoneWeight: 0.5,
    netGoldWeight: 10,
    goldValue: goldValue,
    wastagePercentage: 8,
    wastageValue: wastage,
    makingCharges: making,
    discount: discount,
    gstValue: gst,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bill lines add up exactly to the rounded total', () {
    final bill = _bill();
    final lines = bill['gold_value'] +
        bill['wastage_value'] +
        bill['making_charges'] -
        bill['discount'] +
        bill['cgst'] +
        bill['sgst'] +
        bill['round_off'];

    expect(bill['taxable_value'], 112001.0);
    expect(bill['gst_rate'], 3.0);
    expect(bill['cgst'], bill['sgst']);
    expect(lines, closeTo(bill['total'], 0.001));
    expect(bill['total'] % 1, 0);
  });

  test('no GST gives no tax lines', () {
    final bill = _bill(gst: 0);
    expect(bill['cgst'], 0);
    expect(bill['sgst'], 0);
    expect(bill['gst_rate'], 0);
  });

  test('Indian number format matches the sample invoice', () {
    expect(formatIndian(727185.97), '7,27,185.97');
    expect(formatIndian(749000), '7,49,000.00');
    expect(formatIndian(12345678.9), '1,23,45,678.90');
    expect(formatIndian(0.45), '0.45');
  });

  test('amount in words matches the sample invoice', () {
    expect(amountInWords(749000), 'INR Seven Lakh Forty Nine Thousand Only');
    expect(
      amountInWords(21815.58),
      'INR Twenty One Thousand Eight Hundred Fifteen and Fifty Eight paise Only',
    );
    expect(amountInWords(12300000), 'INR One Crore Twenty Three Lakh Only');
  });

  test('bill PDF builds, including a Tamil customer name', () async {
    final bytes = await buildBillPdf({
      ..._bill(),
      'id': 1,
      'estimation_id': 1,
      'customer_name': 'மணிகண்டன்',
      'location': 'Dindigul',
      'created_at': '2026-10-31T10:00:00.000',
    });
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  testWidgets('preview offers Estimation and Billing buttons',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PreviewScreen(
          customerName: 'Test Customer',
          mobileNumber: '',
          itemName: 'Gold Ring',
          purity: '22K - KDM-916',
          goldRate: 10000,
          grossWeight: 10,
          stoneWeight: 0,
          netGoldWeight: 10,
          wastagePercentage: 0,
          wastageWeight: 0,
          wastageValue: 0,
          makingChargeType: 'No Making Charge',
          makingChargeInput: 0,
          makingCharges: 0,
          gstType: 'No GST',
          gstValue: 0,
          goldValue: 100000,
          subtotal: 100000,
          estimatedTotal: 100000,
        ),
      ),
    );

    expect(find.text('Estimation'), findsOneWidget);
    expect(find.text('Billing'), findsOneWidget);
    expect(find.text('Generate PDF'), findsNothing);
  });
}
