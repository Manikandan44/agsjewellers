/// Purchase amount rules in ONE place (pure Dart, easy to test).
/// The rate basis and GST mode are always chosen by the user per purchase;
/// nothing here assumes a default.
class PurchaseCalc {
  PurchaseCalc._();

  static const basisNet = 'NET';
  static const basisGross = 'GROSS';
  static const basisPiece = 'PIECE';
  static const basisLabels = {
    basisNet: 'Per gram on Net Weight',
    basisGross: 'Per gram on Gross Weight',
    basisPiece: 'Per Piece',
  };

  static const gstNone = 'NONE';
  static const gstExtra = 'EXTRA';
  static const gstIncluded = 'INCLUDED';
  static const gstLabels = {
    gstNone: 'No GST (unregistered supplier)',
    gstExtra: 'GST Extra (added on top)',
    gstIncluded: 'GST Included (inside the amount)',
  };

  static double r2(double v) => double.parse(v.toStringAsFixed(2));
  static double r3(double v) => double.parse(v.toStringAsFixed(3));

  static double net(double gross, double stone) => r3(gross - stone);

  /// Amount of one jewellery piece.
  static double lineAmount(
      String basis, double gross, double stone, double rate) {
    switch (basis) {
      case basisNet:
        return r2(net(gross, stone) * rate);
      case basisGross:
        return r2(gross * rate);
      case basisPiece:
        return r2(rate);
    }
    throw ArgumentError('Select the purchase rate basis.');
  }

  static PurchaseTotals totals(
      List<double> amounts, String gstMode, double gstPercent) {
    final items = r2(amounts.fold<double>(0, (a, b) => a + b));
    switch (gstMode) {
      case gstNone:
        return PurchaseTotals(items, items, 0, items);
      case gstExtra:
        final gst = r2(items * gstPercent / 100);
        return PurchaseTotals(items, items, gst, r2(items + gst));
      case gstIncluded:
        final taxable = r2(items / (1 + gstPercent / 100));
        return PurchaseTotals(items, taxable, r2(items - taxable), items);
    }
    throw ArgumentError('Select the GST option.');
  }
}

class PurchaseTotals {
  const PurchaseTotals(this.itemsTotal, this.taxable, this.gst, this.grand);

  final double itemsTotal;
  final double taxable;
  final double gst;
  final double grand;
}
