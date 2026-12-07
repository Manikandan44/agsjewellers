import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Builds the slip PDF for the given page width in mm.
typedef SlipPdfBuilder = Future<Uint8List> Function(double widthMm);

Future<void> printSlipDirect(
  BuildContext context,
  SlipPdfBuilder buildPdf,
) async {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(
        'Bluetooth / USB printing works in the mobile app. '
        'In Chrome, use "Print Slip (system print dialog)".',
      ),
    ),
  );
}
