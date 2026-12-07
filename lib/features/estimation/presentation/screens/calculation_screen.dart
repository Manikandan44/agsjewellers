import 'package:flutter/material.dart';
import '../../../../core/utils/dashboard_button.dart';

import '../../../../core/auth/auth_session.dart';
import '../../../../core/storage/ags_local_storage.dart';
import '../../../../core/theme/app_theme.dart';
import 'preview_screen.dart';

class CalculationScreen extends StatefulWidget {
  /// Existing customer id (when picked from saved customers), else null.
  final int? customerId;
  final String customerName;
  final String mobileNumber;
  final String itemName;
  final String purity;
  final double goldRate;
  final double grossWeight;

  /// Saved estimation row when the owner is correcting it; the form is
  /// filled from it and saving updates that same estimation.
  final Map<String, dynamic>? editRow;

  /// Stone weight taken from a stock item (editable here).
  final double initialStoneWeight;

  /// Item Code picked from stock; the bill's stock step starts with it.
  final String? stockItemCode;

  const CalculationScreen({
    super.key,
    this.customerId,
    required this.customerName,
    required this.mobileNumber,
    required this.itemName,
    required this.purity,
    required this.goldRate,
    required this.grossWeight,
    this.editRow,
    this.initialStoneWeight = 0,
    this.stockItemCode,
  });

  @override
  State<CalculationScreen> createState() => _CalculationScreenState();
}

class _CalculationScreenState extends State<CalculationScreen> {
  late final TextEditingController _goldRateController;
  late final TextEditingController _grossWeightController;

  final _stoneWeightController = TextEditingController();
  final _wastageController = TextEditingController();
  final _makingController = TextEditingController();
  final _customGstController = TextEditingController();
  final _discountController = TextEditingController();
  final _exWeightController = TextEditingController();
  final _exWastageController = TextEditingController();
  final _exRateController = TextEditingController();

  String? _makingType;
  // GST Admin can only make GST estimations, so GST starts at 3% for them.
  String? _gstType = AuthSession.gstEstimationsOnly ? '3%' : null;

  // Set after the first save, so Preview again updates the same estimation.
  int? _savedEstimationId;

  double _netGoldWeight = 0;
  double _goldValue = 0;
  double _wastageWeight = 0;
  double _wastageValue = 0;
  double _makingCharges = 0;
  double _subtotal = 0;
  double _discount = 0;
  double _gstValue = 0;
  double _estimatedTotal = 0;
  double _exWastageWeight = 0;
  double _exNetWeight = 0;
  double _exRaw = 0; // exchange value before the bill limit
  double _exchange = 0; // amount actually deducted

  @override
  void initState() {
    super.initState();

    _goldRateController = TextEditingController(
      text: widget.goldRate.toStringAsFixed(2),
    );
    _grossWeightController = TextEditingController(
      text: widget.grossWeight.toStringAsFixed(3),
    );

    _stoneWeightController.text = _text(widget.initialStoneWeight);
    _fillFromEditRow();

    _goldRateController.addListener(_calculate);
    _grossWeightController.addListener(_calculate);
    _stoneWeightController.addListener(_calculate);
    _wastageController.addListener(_calculate);
    _makingController.addListener(_calculate);
    _customGstController.addListener(_calculate);
    _discountController.addListener(_calculate);
    _exWeightController.addListener(_calculate);
    _exWastageController.addListener(_calculate);
    _exRateController.addListener(_calculate);

    WidgetsBinding.instance.addPostFrameCallback((_) => _calculate());
  }

  double get _exWeight => (double.tryParse(_exWeightController.text.trim()) ?? 0)
      .clamp(0.0, double.infinity).toDouble();
  double get _exWastagePct => (double.tryParse(_exWastageController.text.trim()) ?? 0)
      .clamp(0.0, 100.0).toDouble();
  double get _exRate => (double.tryParse(_exRateController.text.trim()) ?? 0)
      .clamp(0.0, double.infinity).toDouble();

  double _n(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toDouble() ?? 0;

  /// Stock item chosen in Estimation, or the one saved with the estimation
  /// when it is opened again for editing.
  String? get _stockCode {
    final fresh = widget.stockItemCode;
    if (fresh != null && fresh.isNotEmpty) return fresh;
    final saved = widget.editRow?['stock_item_code'];
    return saved == null || '$saved'.isEmpty ? null : '$saved';
  }

  String _text(double v) => v == 0 ? '' : '$v';

  void _fillFromEditRow() {
    final row = widget.editRow;
    if (row == null) return;
    _savedEstimationId = row['id'] as int?;
    _stoneWeightController.text = _text(_n(row, 'stone_weight'));
    _wastageController.text = _text(_n(row, 'wastage_percentage'));
    final making = '${row['making_type']}';
    if (making == 'Per Gram' || making == 'Percentage') {
      _makingType = making;
      _makingController.text = _text(_n(row, 'making_input'));
    }
    _discountController.text = _text(_n(row, 'discount'));
    _exWeightController.text = _text(_n(row, 'exchange_weight'));
    _exWastageController.text = _text(_n(row, 'exchange_wastage_percentage'));
    _exRateController.text = _text(_n(row, 'exchange_rate'));
    final gst = '${row['gst_type']}';
    if (gst == '3%' || gst == '5%' || gst == 'No GST') {
      _gstType = gst;
    } else if (gst == 'Custom') {
      _gstType = 'Custom';
      final taxable = _n(row, 'subtotal') - _n(row, 'discount');
      if (taxable > 0) {
        _customGstController.text =
            (_n(row, 'gst') / taxable * 100).toStringAsFixed(2);
      }
    }
  }

  @override
  void dispose() {
    _goldRateController.dispose();
    _grossWeightController.dispose();
    _stoneWeightController.dispose();
    _wastageController.dispose();
    _makingController.dispose();
    _customGstController.dispose();
    _discountController.dispose();
    _exWeightController.dispose();
    _exWastageController.dispose();
    _exRateController.dispose();
    super.dispose();
  }

  void _calculate() {
    final goldRate = double.tryParse(_goldRateController.text.trim()) ?? 0;
    final grossWeight =
        double.tryParse(_grossWeightController.text.trim()) ?? 0;
    final stoneWeight =
        double.tryParse(_stoneWeightController.text.trim()) ?? 0;
    final wastagePercentage =
        double.tryParse(_wastageController.text.trim()) ?? 0;
    final makingInput =
        double.tryParse(_makingController.text.trim()) ?? 0;
    final customGst =
        double.tryParse(_customGstController.text.trim()) ?? 0;
    final discountInput =
        double.tryParse(_discountController.text.trim()) ?? 0;

    final netWeight = (grossWeight - stoneWeight).clamp(0.0, double.infinity);
    final goldValue = netWeight * goldRate;

    final wastageWeight = netWeight * wastagePercentage / 100;
    final wastageValue = wastageWeight * goldRate;

    double makingCharges = 0;
    if (_makingType == 'Per Gram') {
      makingCharges = netWeight * makingInput;
    } else if (_makingType == 'Percentage') {
      makingCharges = goldValue * makingInput / 100;
    }

    final subtotal = goldValue + wastageValue + makingCharges;

    double gstPercentage = 0;
    if (_gstType == '3%') {
      gstPercentage = 3;
    } else if (_gstType == '5%') {
      gstPercentage = 5;
    } else if (_gstType == 'Custom') {
      gstPercentage = customGst;
    }

    // Discount (Rs.) is taken off the subtotal; GST is on the discounted amount.
    final discount = discountInput.clamp(0.0, subtotal).toDouble();
    final taxableAmount = subtotal - discount;

    final gstValue = taxableAmount * gstPercentage / 100;

    // Optional exchange (old gold): negative values count as 0, wastage is
    // 0-100%. It is deducted once from the payable amount, after GST, and can
    // never take the total below 0.
    final exWeight =
        (double.tryParse(_exWeightController.text.trim()) ?? 0).clamp(0.0, double.infinity).toDouble();
    final exWastagePct =
        (double.tryParse(_exWastageController.text.trim()) ?? 0).clamp(0.0, 100.0).toDouble();
    final exRate =
        (double.tryParse(_exRateController.text.trim()) ?? 0).clamp(0.0, double.infinity).toDouble();
    final exWastageWeight = exWeight * exWastagePct / 100;
    final exNetWeight = exWeight - exWastageWeight;
    final exRaw = ((exNetWeight * exRate) * 100).round() / 100;
    final payable = taxableAmount + gstValue;
    final exchange = exRaw.clamp(0.0, payable).toDouble();
    final total = payable - exchange;

    if (!mounted) return;

    setState(() {
      _netGoldWeight = netWeight.toDouble();
      _goldValue = goldValue;
      _wastageWeight = wastageWeight;
      _wastageValue = wastageValue;
      _makingCharges = makingCharges;
      _subtotal = subtotal;
      _discount = discount;
      _gstValue = gstValue;
      _estimatedTotal = total;
      _exWastageWeight = exWastageWeight;
      _exNetWeight = exNetWeight;
      _exRaw = exRaw;
      _exchange = exchange;
    });
  }

  Future<void> _saveEstimation({
    required double goldRate,
    required double grossWeight,
  }) async {
    try {
      final customerId = widget.customerId ??
          await AgsLocalStorage.ensureCustomer(
            name: widget.customerName,
            mobile: widget.mobileNumber,
          );

      final row = <String, Object?>{
        'customer_id': customerId,
        'customer_name': widget.customerName,
        'mobile': widget.mobileNumber,
        'item_name': widget.itemName,
        'purity': widget.purity,
        'gold_rate': goldRate,
        'gross_weight': grossWeight,
        'stone_weight':
            double.tryParse(_stoneWeightController.text.trim()) ?? 0,
        'net_gold_weight': _netGoldWeight,
        'wastage_percentage':
            double.tryParse(_wastageController.text.trim()) ?? 0,
        'wastage': _wastageValue,
        'making_type': _makingType ?? 'No Making Charge',
        'making_input':
            double.tryParse(_makingController.text.trim()) ?? 0,
        'making_charges': _makingCharges,
        'subtotal': _subtotal,
        'discount': _discount,
        'gst_type': _gstType ?? 'No GST',
        'gst': _gstValue,
        'final_total': _estimatedTotal,
        'exchange_weight': _exchange > 0 ? _exWeight : 0.0,
        'exchange_wastage_percentage': _exchange > 0 ? _exWastagePct : 0.0,
        'exchange_rate': _exchange > 0 ? _exRate : 0.0,
        'exchange_net_weight': _exchange > 0 ? _exNetWeight : 0.0,
        'exchange_amount': _exchange,
        'status': 'Saved',
        'stock_item_code': _stockCode,
      };

      if (_savedEstimationId == null) {
        row['created_at'] = DateTime.now().toIso8601String();
        _savedEstimationId = await AgsLocalStorage.saveEstimation(row);
      } else {
        await AgsLocalStorage.updateEstimation(
          _savedEstimationId!,
          row,
          correction: widget.editRow != null,
        );
      }
    } catch (e, st) {
      debugPrint('ESTIMATION SAVE ERROR: $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Estimation could not be saved: $e')),
        );
      }
    }
  }

  Future<void> _preview() async {
    final goldRate = double.tryParse(_goldRateController.text.trim()) ?? 0;
    final grossWeight =
        double.tryParse(_grossWeightController.text.trim()) ?? 0;

    if (goldRate <= 0 || grossWeight <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid gold rate and gross weight.'),
        ),
      );
      return;
    }

    // GST Admin makes GST estimations only: GST must be more than 0%.
    if (AuthSession.gstEstimationsOnly && _gstValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'GST Admin cannot use 0% GST. Enter a GST percentage above 0.',
          ),
        ),
      );
      return;
    }

    await _saveEstimation(goldRate: goldRate, grossWeight: grossWeight);
    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PreviewScreen(
          estimationId: _savedEstimationId,
          stockItemCode: _stockCode,
          customerName: widget.customerName,
          mobileNumber: widget.mobileNumber,
          itemName: widget.itemName,
          purity: widget.purity,
          goldRate: goldRate,
          grossWeight: grossWeight,
          stoneWeight:
              double.tryParse(_stoneWeightController.text.trim()) ?? 0,
          netGoldWeight: _netGoldWeight,
          wastagePercentage:
              double.tryParse(_wastageController.text.trim()) ?? 0,
          wastageWeight: _wastageWeight,
          wastageValue: _wastageValue,
          makingChargeType: _makingType ?? 'No Making Charge',
          makingChargeInput:
              double.tryParse(_makingController.text.trim()) ?? 0,
          makingCharges: _makingCharges,
          gstType: _gstType ?? 'No GST',
          gstValue: _gstValue,
          goldValue: _goldValue,
          subtotal: _subtotal,
          discount: _discount,
          exchangeWeight: _exchange > 0 ? _exWeight : 0,
          exchangeWastage: _exchange > 0 ? _exWastagePct : 0,
          exchangeRate: _exchange > 0 ? _exRate : 0,
          exchangeAmount: _exchange,
          estimatedTotal: _estimatedTotal,
        ),
      ),
    );
  }

  InputDecoration _input(
    String label,
    IconData icon,
    String hint, {
    String? suffix,
  }) {
    // Placeholder only (no floating label). Icon and text are vertically aligned.
    return InputDecoration(
      labelText: null,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      hintText: label,
      hintMaxLines: 1,
      suffixText: suffix,
      suffixStyle: const TextStyle(
        fontWeight: FontWeight.w800,
        color: AppTheme.primary,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 18),
      prefixIcon: Icon(icon, size: 21, color: AppTheme.primary),
      prefixIconConstraints: const BoxConstraints(minWidth: 52, minHeight: 56),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(
        backgroundColor: AppTheme.cream,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text(
          'Calculation',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: const [DashboardButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          _itemHeader(),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Weight Details',
            children: [
              TextFormField(
                controller: _stoneWeightController,
                decoration: _input(
                  'Stone Weight (g)',
                  Icons.diamond_outlined,
                  'Enter stone weight',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              _resultRow(
                'Net Gold Weight',
                '${_netGoldWeight.toStringAsFixed(3)} g',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Charges',
            children: [
              TextFormField(
                controller: _wastageController,
                decoration: _input(
                  'Wastage (%)',
                  Icons.percent_rounded,
                  'Enter wastage percentage',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _makingType,
                decoration: _input(
                  'Making Type',
                  Icons.build_outlined,
                  'Select making type',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'Per Gram',
                    child: Text('Per Gram'),
                  ),
                  DropdownMenuItem(
                    value: 'Percentage',
                    child: Text('Percentage'),
                  ),
                ],
                onChanged: (value) {
                  setState(() => _makingType = value);
                  _calculate();
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _makingController,
                decoration: _input(
                  _makingType == 'Percentage'
                      ? 'Making (%)'
                      : _makingType == 'Per Gram'
                          ? 'Making (₹ per gram)'
                          : 'Making (select making type first)',
                  _makingType == 'Percentage'
                      ? Icons.percent_rounded
                      : Icons.currency_rupee_rounded,
                  '',
                  suffix: _makingType == 'Percentage'
                      ? '%'
                      : _makingType == 'Per Gram'
                          ? '/ gram'
                          : null,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Discount',
            children: [
              TextFormField(
                controller: _discountController,
                decoration: _input(
                  'Discount Amount (₹)',
                  Icons.currency_rupee_rounded,
                  '',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Exchange (Optional)',
            children: [
              TextFormField(
                controller: _exWeightController,
                decoration: _input(
                  'Exchange Weight (g)',
                  Icons.scale_outlined,
                  '',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _exWastageController,
                decoration: _input(
                  'Exchange Wastage (%)',
                  Icons.percent_rounded,
                  '',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _exRateController,
                decoration: _input(
                  'Exchange Rate (₹ / g)',
                  Icons.currency_rupee_rounded,
                  '',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 12),
              // Shown here only: these never change the jewellery's own
              // Wastage Weight / Wastage Value in the summary below.
              _resultRow(
                'Exchange Wastage Weight',
                '${_exWastageWeight.toStringAsFixed(3)} g',
              ),
              const SizedBox(height: 8),
              _resultRow(
                'Exchange Wastage Value',
                '₹${(_exWastageWeight * _exRate).toStringAsFixed(2)}',
              ),
              const SizedBox(height: 8),
              _resultRow(
                'Net Exchange Weight',
                '${_exNetWeight.toStringAsFixed(3)} g',
              ),
              const SizedBox(height: 8),
              _resultRow(
                'Exchange Amount',
                '₹${_exRaw.toStringAsFixed(2)}',
              ),
              if (_exRaw > _exchange)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Exchange is more than the bill amount, so only '
                    '₹${_exchange.toStringAsFixed(2)} is deducted.',
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'GST',
            children: [
              DropdownButtonFormField<String>(
                initialValue: _gstType,
                decoration: _input(
                  'GST',
                  Icons.receipt_long_outlined,
                  'Select GST',
                ),
                items: [
                  // "No GST" estimations belong to Admin and Super Admin only.
                  if (!AuthSession.gstEstimationsOnly)
                    const DropdownMenuItem(
                      value: 'No GST',
                      child: Text('No GST'),
                    ),
                  const DropdownMenuItem(
                    value: '3%',
                    child: Text('3%'),
                  ),
                  const DropdownMenuItem(
                    value: '5%',
                    child: Text('5%'),
                  ),
                  const DropdownMenuItem(
                    value: 'Custom',
                    child: Text('Custom'),
                  ),
                ],
                onChanged: (value) {
                  setState(() => _gstType = value);
                  _calculate();
                },
              ),
              if (_gstType == 'Custom') ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _customGstController,
                  decoration: _input(
                    'Custom GST (%)',
                    Icons.percent_rounded,
                    'Enter GST percentage',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (value) {
                    if (!AuthSession.gstEstimationsOnly) return null;
                    final rate = double.tryParse((value ?? '').trim()) ?? 0;
                    return rate > 0 ? null : 'GST must be above 0%';
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          _summary(),
          const SizedBox(height: 16),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _preview,
              icon: const Icon(Icons.preview_outlined),
              label: const Text('Preview Estimation'),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 74,
            height: 74,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: Image.asset(
                _imageFor(widget.itemName),
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.itemName,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.darkTerracotta,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  widget.purity,
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 3),
                Text(
                  '${widget.grossWeight.toStringAsFixed(3)} g • ₹${widget.goldRate.toStringAsFixed(2)}/g',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _imageFor(String item) {
    if (item.contains('Ring')) return 'assets/images/ags_ui/ring.jpg';
    if (item.contains('Necklace')) {
      return 'assets/images/ags_ui/necklace.jpg';
    }
    if (item.contains('Earrings')) {
      return 'assets/images/ags_ui/earrings.jpg';
    }
    if (item.contains('Bangle')) return 'assets/images/ags_ui/bangle.jpg';
    return 'assets/images/ags_ui/necklace.jpg';
  }

  Widget _sectionCard({
    required String title,
    required List<Widget> children,
  }) {
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: AppTheme.darkTerracotta,
              ),
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _resultRow(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: AppTheme.cream,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              color: AppTheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary() {
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _summaryRow(
              'Gold Value',
              '₹${_goldValue.toStringAsFixed(2)}',
            ),
            _summaryRow(
              'Wastage Weight',
              '${_wastageWeight.toStringAsFixed(3)} g',
            ),
            _summaryRow(
              'Wastage Value',
              '₹${_wastageValue.toStringAsFixed(2)}',
            ),
            _summaryRow(
              'Making Charges',
              '₹${_makingCharges.toStringAsFixed(2)}',
            ),
            _summaryRow(
              'Subtotal',
              '₹${_subtotal.toStringAsFixed(2)}',
            ),
            _summaryRow(
              'Discount',
              '- ₹${_discount.toStringAsFixed(2)}',
            ),
            _summaryRow(
              'GST',
              '₹${_gstValue.toStringAsFixed(2)}',
            ),
            if (_exchange > 0)
              _summaryRow(
                'Exchange',
                '- ₹${_exchange.toStringAsFixed(2)}',
              ),
            const Divider(height: 22),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Estimated Total',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.darkTerracotta,
                    ),
                  ),
                ),
                Text(
                  '₹${_estimatedTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
