import '../../core/auth/app_role.dart';

double _round2(double value) => (value * 100).round() / 100;

/// Invoice number shown on the bill, for example AGS02611001.
String billCode(Map<String, dynamic> bill) {
  final number = '${bill['invoice_no'] ?? ''}'.trim();
  if (number.isNotEmpty) return number;
  return 'AGS/${'${bill['id']}'.padLeft(4, '0')}';
}

/// Builds the figures saved on a bill. Amounts are rounded to paise first, so
/// every line on the printed bill adds up exactly to its total.
Map<String, dynamic> buildBillRow({
  required String customerName,
  required String mobile,
  required String itemName,
  required String purity,
  required double goldRate,
  required double grossWeight,
  required double stoneWeight,
  required double netGoldWeight,
  required double goldValue,
  required double wastagePercentage,
  required double wastageValue,
  required double makingCharges,
  required double discount,
  required double gstValue,
  double exchangeWeight = 0,
  double exchangeWastage = 0,
  double exchangeRate = 0,
  double exchangeAmount = 0,
}) {
  final gold = _round2(goldValue);
  final wastage = _round2(wastageValue);
  final making = _round2(makingCharges);
  final less = _round2(discount);
  final taxable = _round2(gold + wastage + making - less);

  // The shop and its customers are in Tamil Nadu, so GST is split into
  // CGST and SGST.
  final halfGst = _round2(gstValue / 2);
  final gstRate = taxable > 0 ? _round2(gstValue / taxable * 100) : 0.0;

  // Exchange is deducted once, after GST. It can never take the bill below 0.
  final payable = taxable + halfGst + halfGst;
  final exchange = _round2(exchangeAmount.clamp(0.0, payable).toDouble());
  final exchangeNet = exchange > 0
      ? exchangeWeight - exchangeWeight * exchangeWastage / 100
      : 0.0;
  final beforeRounding = payable - exchange;
  final total = beforeRounding.roundToDouble();

  return {
    'customer_name': customerName,
    'mobile': mobile,
    'item_name': itemName,
    'purity': purity,
    'gold_rate': goldRate,
    'gross_weight': grossWeight,
    'stone_weight': stoneWeight,
    'net_gold_weight': netGoldWeight,
    'gold_value': gold,
    'wastage_percentage': wastagePercentage,
    'wastage_value': wastage,
    'making_charges': making,
    'discount': less,
    'taxable_value': taxable,
    'gst_rate': gstRate,
    'cgst': halfGst,
    'sgst': halfGst,
    'exchange_weight': exchange > 0 ? exchangeWeight : 0.0,
    'exchange_wastage_percentage': exchange > 0 ? exchangeWastage : 0.0,
    'exchange_rate': exchange > 0 ? exchangeRate : 0.0,
    'exchange_net_weight': exchangeNet,
    'exchange_amount': exchange,
    'round_off': _round2(total - beforeRounding),
    'total': total,
    // Tax charged means a GST bill, otherwise a Non-GST bill.
    'bill_type': halfGst > 0 ? BillType.gst : BillType.nonGst,
  };
}

/// Formats with Indian digit grouping, for example 7,27,185.97.
String formatIndian(num value) {
  final parts = value.abs().toStringAsFixed(2).split('.');
  final digits = parts[0];
  final last3 =
      digits.length > 3 ? digits.substring(digits.length - 3) : digits;
  var rest = digits.length > 3 ? digits.substring(0, digits.length - 3) : '';
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '${[...groups, last3].join(',')}.${parts[1]}';
}

const _ones = [
  '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
  'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
  'Seventeen', 'Eighteen', 'Nineteen',
];

const _tens = [
  '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty',
  'Ninety',
];

String _belowHundred(int value) {
  if (value < 20) return _ones[value];
  final unit = value % 10;
  return unit == 0
      ? _tens[value ~/ 10]
      : '${_tens[value ~/ 10]} ${_ones[unit]}';
}

String _integerInWords(int value) {
  if (value == 0) return 'Zero';
  final words = <String>[];
  var rest = value;
  void take(int unit, String name) {
    if (rest < unit) return;
    words.add('${_integerInWords(rest ~/ unit)} $name');
    rest %= unit;
  }

  take(10000000, 'Crore');
  take(100000, 'Lakh');
  take(1000, 'Thousand');
  take(100, 'Hundred');
  if (rest > 0) words.add(_belowHundred(rest));
  return words.join(' ');
}

/// For example: INR Twenty One Thousand and Fifty Eight paise Only.
String amountInWords(double amount) {
  final totalPaise = (amount * 100).round();
  final rupees = totalPaise ~/ 100;
  final paise = totalPaise % 100;
  final paiseWords = paise > 0 ? ' and ${_belowHundred(paise)} paise' : '';
  return 'INR ${_integerInWords(rupees)}$paiseWords Only';
}
