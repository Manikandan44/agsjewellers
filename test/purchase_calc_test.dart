import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/purchase/purchase_calc.dart';

void main() {
  test('line amount follows the chosen rate basis', () {
    expect(PurchaseCalc.lineAmount(PurchaseCalc.basisNet, 12.5, 0.5, 6000), 72000);
    expect(PurchaseCalc.lineAmount(PurchaseCalc.basisGross, 12.5, 0.5, 6000), 75000);
    expect(PurchaseCalc.lineAmount(PurchaseCalc.basisPiece, 12.5, 0.5, 70000), 70000);
  });

  test('no basis selected is rejected', () {
    expect(() => PurchaseCalc.lineAmount('', 1, 0, 1), throwsArgumentError);
  });

  test('GST none / extra / included', () {
    final none = PurchaseCalc.totals([1000], PurchaseCalc.gstNone, 0);
    expect([none.taxable, none.gst, none.grand], [1000, 0, 1000]);
    final extra = PurchaseCalc.totals([1000], PurchaseCalc.gstExtra, 3);
    expect([extra.taxable, extra.gst, extra.grand], [1000, 30, 1030]);
    final inc = PurchaseCalc.totals([1030], PurchaseCalc.gstIncluded, 3);
    expect([inc.taxable, inc.gst, inc.grand], [1000, 30, 1030]);
  });

  test('net weight is gross minus stone', () {
    expect(PurchaseCalc.net(12.5, 0.5), 12.0);
  });
}
