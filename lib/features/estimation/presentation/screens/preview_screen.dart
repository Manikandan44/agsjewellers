import 'package:flutter/material.dart';
import '../../../../core/utils/dashboard_button.dart';

import '../../../../core/storage/ags_local_storage.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/auth/app_role.dart';
import '../../../../core/auth/auth_session.dart';
import '../../../billing/bill_pdf_screen.dart';
import '../../../corrections/correction_flow.dart';
import '../../../billing/bill_utils.dart';
import '../../../stock/bill_stock_dialog.dart';
import 'pdf_preview_screen.dart';

class PreviewScreen extends StatelessWidget {
  /// Saved estimation this preview belongs to; a bill is linked to it.
  final int? estimationId;
  final String customerName;
  final String mobileNumber;
  final String itemName;
  final String purity;
  final String makingChargeType;
  final String gstType;

  final double goldRate;
  final double grossWeight;
  final double stoneWeight;
  final double netGoldWeight;

  final double wastagePercentage;
  final double wastageWeight;
  final double wastageValue;

  final double makingChargeInput;
  final double makingCharges;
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

  /// Item Code picked from stock in Estimation; pre-fills the bill's stock step.
  final String? stockItemCode;

  const PreviewScreen({
    super.key,
    this.estimationId,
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
    this.stockItemCode,
  });

  Future<void> _generateBill(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: 'Generate the Bill?',
      message:
          'Generate the bill for $customerName (Rs. ${estimatedTotal.toStringAsFixed(2)})?\n\n'
          'Please check the details. Once the bill is generated it cannot be changed.',
      yesLabel: 'Yes, Generate Bill',
    );
    if (!confirmed || !context.mounted) return;
    final id = estimationId;
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Estimation was not saved, so a bill cannot be generated.'),
        ),
      );
      return;
    }

    // GST Admin can only issue GST bills, so 0% GST is not allowed.
    if (AuthSession.gstEstimationsOnly && gstValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GST Admin cannot generate a bill with 0% GST.'),
        ),
      );
      return;
    }

    // Which stock item is sold (optional). The stock is reduced inside the
    // same database transaction that saves the bill.
    final stock = await askBillStockItem(context,
        billType: gstValue > 0 ? BillType.gst : BillType.nonGst,
        initialCode: stockItemCode,
        lockCode: (stockItemCode ?? '').isNotEmpty &&
            !AuthSession.can(AppPermission.stockManagement),
        estimationNetWeight: netGoldWeight,
        estimationItemName: itemName);
    if (stock == null || !context.mounted) return;

    try {
      final bill = await AgsLocalStorage.saveBill(
        id,
        buildBillRow(
          customerName: customerName,
          mobile: mobileNumber,
          itemName: itemName,
          purity: purity,
          goldRate: goldRate,
          grossWeight: grossWeight,
          stoneWeight: stoneWeight,
          netGoldWeight: netGoldWeight,
          goldValue: goldValue,
          wastagePercentage: wastagePercentage,
          wastageValue: wastageValue,
          makingCharges: makingCharges,
          discount: discount,
          gstValue: gstValue,
          exchangeWeight: exchangeWeight,
          exchangeWastage: exchangeWastage,
          exchangeRate: exchangeRate,
          exchangeAmount: exchangeAmount,
        ),
        stockItemId: stock.item?['id'] as int?,
        allowWithoutStock: stock.withoutStock,
      );
      if (!context.mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => BillPdfScreen(bill: bill)),
      );
    } catch (e, st) {
      debugPrint('BILL SAVE ERROR: $e\n$st');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bill could not be generated: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(
        title: const Text(
          'Preview',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        actions: [
          const DashboardButton(),
          if (AuthSession.can(AppPermission.corrections) && estimationId != null)
            TextButton.icon(
              onPressed: () => openEstimationCorrection(context, estimationId),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Correct'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _header(),
          const SizedBox(height: 14),
          _section(
            'Customer Details',
            [
              RowData('Customer Name', customerName),
              RowData(
                'Mobile Number',
                mobileNumber.isEmpty ? '-' : mobileNumber,
              ),
            ],
          ),
          _section(
            'Jewellery Details',
            [
              RowData('Item Name', itemName),
              RowData('Purity', purity),
              RowData(
                'Gold Rate',
                '₹${goldRate.toStringAsFixed(2)} / g',
              ),
              RowData(
                'Gross Weight',
                '${grossWeight.toStringAsFixed(3)} g',
              ),
              RowData(
                'Stone Weight',
                '${stoneWeight.toStringAsFixed(3)} g',
              ),
              RowData(
                'Net Gold Weight',
                '${netGoldWeight.toStringAsFixed(3)} g',
              ),
            ],
          ),
          _section(
            'Charges',
            [
              RowData(
                'Gold Value',
                '₹${goldValue.toStringAsFixed(2)}',
              ),
              RowData(
                'Wastage',
                '${wastagePercentage.toStringAsFixed(2)}%  •  '
                    '${wastageWeight.toStringAsFixed(3)} g',
              ),
              RowData(
                'Wastage Value',
                '₹${wastageValue.toStringAsFixed(2)}',
              ),
              RowData(
                'Making Charges',
                '₹${makingCharges.toStringAsFixed(2)}',
              ),
              RowData(
                'GST',
                '$gstType  •  ₹${gstValue.toStringAsFixed(2)}',
              ),
              RowData(
                'Subtotal',
                '₹${subtotal.toStringAsFixed(2)}',
              ),
              if (discount > 0)
                RowData(
                  'Discount',
                  '- ₹${discount.toStringAsFixed(2)}',
                ),
              if (exchangeAmount > 0)
                RowData(
                  'Exchange',
                  '- ₹${exchangeAmount.toStringAsFixed(2)}',
                ),
            ],
          ),
          if (exchangeAmount > 0)
            _section(
              'Exchange',
              [
                RowData('Exchange Weight', '${exchangeWeight.toStringAsFixed(3)} g'),
                RowData('Exchange Wastage', '${exchangeWastage.toStringAsFixed(2)}%'),
                RowData('Exchange Rate', '₹${exchangeRate.toStringAsFixed(2)} / g'),
                RowData('Net Exchange Weight', '${exchangeNetWeight.toStringAsFixed(3)} g'),
                RowData('Exchange Amount', '₹${exchangeAmount.toStringAsFixed(2)}'),
              ],
            ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFC9684E),
                  Color(0xFF9E4937),
                ],
              ),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Estimated Total',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '₹${estimatedTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: () async {
                final ok = await _confirm(
                  context,
                  title: 'Print Estimation?',
                  message:
                      'Open the estimation for $customerName (Rs. ${estimatedTotal.toStringAsFixed(2)}) to print or share?',
                  yesLabel: 'Yes, Open',
                );
                if (!ok || !context.mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PdfPreviewScreen(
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
                      makingChargeType: makingChargeType,
                      makingChargeInput: makingChargeInput,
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
                  ),
                );
              },
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text(
                'Estimation',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(17),
                ),
              ),
            ),
          ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _GenerateBillButton(
                  onPressed: () => _generateBill(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: const Row(
        children: [
          CircleAvatar(
            backgroundColor: AppTheme.peach,
            child: Icon(
              Icons.diamond_outlined,
              color: AppTheme.gold,
            ),
          ),
          SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AGS JEWELLERS',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: AppTheme.darkTerracotta,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'Estimation Preview',
                style: TextStyle(
                  color: Colors.black54,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(
    String title,
    List<RowData> rows,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(
        16,
        15,
        16,
        12,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: AppTheme.darkTerracotta,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ...rows.map(
            (row) => Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 5,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.label,
                      style: const TextStyle(
                        color: Colors.black54,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      row.value,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GenerateBillButton extends StatefulWidget {
  final Future<void> Function() onPressed;

  const _GenerateBillButton({required this.onPressed});

  @override
  State<_GenerateBillButton> createState() => _GenerateBillButtonState();
}

class _GenerateBillButtonState extends State<_GenerateBillButton> {
  // Blocks a double tap from opening the bill twice.
  bool _busy = false;

  Future<void> _press() async {
    setState(() => _busy = true);
    await widget.onPressed();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _press,
        icon: const Icon(Icons.receipt_rounded),
        label: const Text(
          'Billing',
          style: TextStyle(
            fontWeight: FontWeight.w800,
          ),
        ),
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
        ),
      ),
    );
  }
}

/// Yes / No check before an action that cannot be easily undone.
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String yesLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('No, Go Back'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(yesLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

class RowData {
  final String label;
  final String value;

  const RowData(
    this.label,
    this.value,
  );
}
