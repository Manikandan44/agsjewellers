import '../../../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/gold_rate/gold_rate_screen.dart';
import 'package:gold_shop_app/features/stock/stock_repository.dart';
import '../widgets/customer_picker_sheet.dart';
import 'calculation_screen.dart';

class EstimationScreen extends StatefulWidget {
  const EstimationScreen({super.key});

  @override
  State<EstimationScreen> createState() => _EstimationScreenState();
}

class _EstimationScreenState extends State<EstimationScreen> {
  static const _maroon = Color(0xFF3F0908);

  final _formKey = GlobalKey<FormState>();
  final _customerController = TextEditingController();
  final _mobileController = TextEditingController();
  final _goldRateController = TextEditingController();
  final _grossWeightController = TextEditingController();

  // Set when an existing customer is picked; used as customer_id for the estimate.
  int? _selectedCustomerId;
  String _pickedName = '';
  String _pickedMobile = '';

  String? _itemName;

  // The usual Item Name list. It does not depend on stock.
  static const _baseItems = ['Gold Ring', 'Gold Necklace', 'Gold Earrings', 'Gold Bangle', 'Gold Chain', 'Gold Coin'];

  // Optional "Stock Item" dropdown: items saved in Stock & Tags. Picking one
  // copies its name, purity and weights into the form (all still editable).
  // Estimation never changes stock; the stock is reduced only when a bill
  // is generated.
  List<Map<String, dynamic>> _stockList = [];
  Map<String, dynamic>? _stockItem;
  String? _stockName; // name of the picked stock item when not in the usual list
  double _stockStone = 0;
  int _fillTick = 0;

  /// Maps a stock purity such as "22K / 916" to this form's purity choices.
  String? _purityChoice(String stored) {
    final p = stored.trim();
    if (p.startsWith('24')) return '24K';
    if (p.startsWith('22')) return '22K - KDM-916';
    if (p.startsWith('18')) return '18K';
    return null;
  }

  void _applyStockItem(Map<String, dynamic>? item) {
    setState(() {
      _stockItem = item;
      if (item == null) {
        _stockStone = 0;
        return;
      }
      final name = '${item['item_name'] ?? ''}'.trim();
      if (name.isNotEmpty) {
        final match = _baseItems.where((e) => e.toLowerCase() == name.toLowerCase());
        if (match.isNotEmpty) {
          _stockName = null;
          _itemName = match.first;
        } else {
          _stockName = name;
          _itemName = name;
        }
      }
      final purity = _purityChoice('${item['purity'] ?? ''}');
      if (purity != null) _purity = purity;
      final gross = (item['gross_weight'] as num?)?.toDouble() ?? 0;
      if (gross > 0) _grossWeightController.text = gross.toStringAsFixed(3);
      _stockStone = (item['stone_weight'] as num?)?.toDouble() ?? 0;
      _fillTick++;
    });
    _loadSavedRate();
  }
  String? _purity;
  DateTime _rateDate = DateTime.now();
  bool _loadingRate = true;
  String? _rateMessage;

  @override
  void initState() {
    super.initState();
    _purity = '22K - KDM-916';
    _customerController.addListener(_syncSelectedCustomer);
    _mobileController.addListener(_syncSelectedCustomer);
    _loadSavedRate();
    _loadStockList();
  }

  /// Why an item is not in stock: sold, or out (sample, repair...).
  String _stockNote(Map<String, dynamic> i) {
    if (((i['available_qty'] as num?) ?? 0) > 0) return '';
    if ('${i['last_out_source']}' == 'BILL') return ' (sold)';
    final reason = i['last_out_reason'];
    return reason == null ? ' (no stock)' : ' (out: $reason)';
  }

  Future<void> _loadStockList() async {
    if (!AuthSession.can(AppPermission.stockScan)) return;
    try {
      final rows = await StockRepository.getItemsForEstimation();
      if (mounted) setState(() => _stockList = rows);
    } catch (_) {
      // The stock dropdown is optional; the form works without it.
    }
  }

  // If the name/mobile is edited after picking, it is no longer that customer.
  void _syncSelectedCustomer() {
    if (_selectedCustomerId == null) return;
    if (_customerController.text.trim() != _pickedName ||
        _mobileController.text.trim() != _pickedMobile) {
      setState(() => _selectedCustomerId = null);
    }
  }

  @override
  void dispose() {
    _customerController.dispose();
    _mobileController.dispose();
    _goldRateController.dispose();
    _grossWeightController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _rateKeyForPurity(String? purity) {
    if (purity == '24K') return '24K';
    if (purity == '18K') return '18K';
    return '22K';
  }

  Future<void> _loadSavedRate() async {
    setState(() {
      _loadingRate = true;
      _rateMessage = null;
    });
    try {
      final rates = await AgsLocalStorage.getGoldRate(_rateDate);
      if (!mounted) return;
      final key = _rateKeyForPurity(_purity);
      if (rates == null || rates[key] == null) {
        setState(() {
          _goldRateController.clear();
          _rateMessage = 'No saved rate for ${_formatDate(_rateDate)}. Please save Gold Rate first.';
        });
      } else {
        setState(() {
          _goldRateController.text = rates[key]!.toStringAsFixed(2);
          _rateMessage = 'Loaded $key rate for ${_formatDate(_rateDate)}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _goldRateController.clear();
          _rateMessage = 'Unable to load saved rate: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _loadingRate = false);
    }
  }

  Future<void> _chooseRateDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _rateDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 5),
      helpText: 'Select Estimation / Gold Rate Date',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(primary: _maroon, secondary: AppTheme.gold),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() => _rateDate = DateTime(picked.year, picked.month, picked.day));
    await _loadSavedRate();
  }

  Future<void> _openGoldRates() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GoldRateScreen()));
    await _loadSavedRate();
  }

  Future<void> _pickSavedCustomer() async {
    final result = await showCustomerPicker(context);
    if (result == null || !mounted) return;

    // "New Customer": drop any selected customer and type the details here.
    if (result.isNew) {
      if (_selectedCustomerId != null) {
        _pickedName = '';
        _pickedMobile = '';
        setState(() {
          _selectedCustomerId = null;
          _customerController.clear();
          _mobileController.clear();
        });
      }
      return;
    }

    final picked = result.customer!;
    final name = '${picked['name'] ?? ''}'.trim();
    final mobile = '${picked['mobile'] ?? ''}'.replaceAll(RegExp(r'\D'), '');

    // Set the picked values first so the edit listener keeps the selection.
    _pickedName = name;
    _pickedMobile = mobile;
    setState(() {
      _selectedCustomerId = picked['id'] as int?;
      _customerController.text = name;
      _mobileController.text = mobile;
    });
  }

  void _continue() {
    if (!_formKey.currentState!.validate()) return;
    final rate = double.tryParse(_goldRateController.text.trim());
    if (rate == null || rate <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Save a gold rate for the selected date before continuing.')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CalculationScreen(
          customerId: _selectedCustomerId,
          customerName: _customerController.text.trim(),
          mobileNumber: _mobileController.text.trim(),
          itemName: _itemName!,
          purity: _purity!,
          goldRate: rate,
          grossWeight: double.parse(_grossWeightController.text.trim()),
          initialStoneWeight: _stockStone,
          stockItemCode: _stockItem == null ? null : '${_stockItem!['item_code'] ?? ''}',
        ),
      ),
    );
  }

  InputDecoration _decoration(String label, IconData icon, {String? hint}) {
    final placeholder = (hint != null && hint.trim().isNotEmpty)
        ? hint
        : (label.trim().isNotEmpty ? label : null);

    return InputDecoration(
      // IMPORTANT: keep labelText null. An empty labelText can suppress hint text.
      labelText: null,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 0,
        vertical: 18,
      ),
      hintText: placeholder,
      hintStyle: const TextStyle(
        fontSize: 14,
        height: 1.2,
        color: Color(0xFF806A61),
      ),
      hintMaxLines: 1,
      prefixIcon: Icon(
        icon,
        size: 21,
        color: AppTheme.primary,
      ),
      prefixIconConstraints: const BoxConstraints(
        minWidth: 52,
        minHeight: 56,
      ),
      filled: true,
      fillColor: const Color(0xFFFFF8EE),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(
          color: AppTheme.gold.withValues(alpha: .6),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(
          color: AppTheme.gold,
          width: 1.5,
        ),
      ),
    );
  }

  String? _positiveNumber(String? value) {
    if (value == null || value.trim().isEmpty) return 'This field is required';
    final number = double.tryParse(value.trim());
    if (number == null || number <= 0) return 'Enter a valid number';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _maroon,
      appBar: AppBar(
        backgroundColor: _maroon,
        foregroundColor: AppTheme.gold,
        surfaceTintColor: Colors.transparent,
        title: const Text('New Estimation', style: TextStyle(fontWeight: FontWeight.w900)), actions: const [DashboardButton()]),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  gradient: const LinearGradient(colors: [Color(0xFF6B1A12), Color(0xFF4A0B09)]),
                  border: Border.all(color: AppTheme.gold.withValues(alpha: .55)),
                ),
                child: const Row(children: [
                  CircleAvatar(backgroundColor: AppTheme.gold, child: Icon(Icons.receipt_long_rounded, color: _maroon)),
                  SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Create Estimation', style: TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900, fontSize: 17)),
                    SizedBox(height: 4),
                    Text('Enter customer and jewellery details. The saved daily gold rate is loaded automatically.', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  ])),
                ]),
              ),
              const SizedBox(height: 16),
              _section('Customer Details'),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _pickSavedCustomer,
                  icon: const Icon(Icons.people_alt_outlined, size: 18),
                  label: const Text('Select saved customer'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.goldLight,
                    side: const BorderSide(color: AppTheme.gold),
                  ),
                ),
              ),
              if (_selectedCustomerId != null) ...[
                const SizedBox(height: 8),
                const Row(children: [
                  Icon(Icons.verified_user_outlined, color: AppTheme.gold, size: 16),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Existing customer selected. This estimate will be saved under the same customer.',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 12),
              _field(_customerController, 'Customer Name *', Icons.person_outline_rounded,
                capitalization: TextCapitalization.words,
                validator: (v) => v == null || v.trim().isEmpty ? 'Enter customer name' : null),
              const SizedBox(height: 12),
              _field(_mobileController, 'Mobile Number *', Icons.phone_outlined,
                keyboardType: TextInputType.number,
                formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                validator: (v) {
                  final phone = v?.trim() ?? '';
                  if (phone.length != 10) return 'Enter exactly 10 digits';
                  if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) return 'Enter a valid Indian mobile number';
                  return null;
                }),
              const SizedBox(height: 18),
              _section('Jewellery Details'),
              const SizedBox(height: 10),
              if (_stockList.isNotEmpty) ...[
                DropdownButtonFormField<int>(
                  key: ValueKey('stock-$_fillTick'),
                  initialValue: _stockItem?['id'] as int?,
                  isExpanded: true,
                  decoration: _decoration('Stock Item (optional)', Icons.inventory_2_outlined),
                  dropdownColor: const Color(0xFFFFF8EE),
                  items: [
                    const DropdownMenuItem(value: -1, child: Text('None - enter details manually')),
                    for (final i in _stockList)
                      DropdownMenuItem(
                        value: i['id'] as int,
                        child: Text(
                          '${i['item_code']} - ${i['item_name']}'
                          '${_stockNote(i)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    if (id == null || id == -1) {
                      setState(() {
                        _stockName = null;
                        _stockStone = 0;
                        _stockItem = null;
                      });
                      return;
                    }
                    _applyStockItem(_stockList.firstWhere((r) => r['id'] == id));
                  },
                ),
                const SizedBox(height: 12),
              ],
              LayoutBuilder(builder: (context, box) {
                final twoColumns = box.maxWidth >= 650;
                final item = DropdownButtonFormField<String>(
                  key: ValueKey('item-$_fillTick'),
                  initialValue: _itemName,
                  decoration: _decoration('Item Name *', Icons.auto_awesome_outlined),
                  dropdownColor: const Color(0xFFFFF8EE),
                  items: [
                    for (final n in _baseItems) DropdownMenuItem(value: n, child: Text(n)),
                    if (_stockName != null) DropdownMenuItem(value: _stockName!, child: Text(_stockName!)),
                    const DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (value) => setState(() => _itemName = value),
                  validator: (value) => value == null ? 'Select item name' : null,
                );
                final purity = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 4, bottom: 6),
                      child: Text('Purity *', style: TextStyle(color: AppTheme.goldLight, fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    DropdownButtonFormField<String>(
                  key: ValueKey('purity-$_fillTick'),
                  initialValue: _purity,
                  decoration: _decoration('', Icons.workspace_premium_outlined).copyWith(labelText: null),
                  dropdownColor: const Color(0xFFFFF8EE),
                  items: const [
                    DropdownMenuItem(value: '24K', child: Text('24K')),
                    DropdownMenuItem(value: '22K - KDM-916', child: Text('22K - KDM-916')),
                    DropdownMenuItem(value: '22K - Non-KDM', child: Text('22K - Non-KDM')),
                    DropdownMenuItem(value: '18K', child: Text('18K')),
                  ],
                  onChanged: (value) {
                    setState(() => _purity = value);
                    _loadSavedRate();
                  },
                  validator: (value) => value == null ? 'Select purity' : null,
                    ),
                  ],
                );
                if (!twoColumns) {
                  return Column(children: [item, const SizedBox(height: 12), purity]);
                }
                return Row(children: [Expanded(child: item), const SizedBox(width: 12), Expanded(child: purity)]);
              }),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 6),
                child: Text('Gold Rate Date *', style: TextStyle(color: AppTheme.goldLight, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              InkWell(
                onTap: _chooseRateDate,
                borderRadius: BorderRadius.circular(13),
                child: InputDecorator(
                  decoration: _decoration('', Icons.calendar_month_outlined).copyWith(labelText: null, suffixIcon: const Icon(Icons.arrow_drop_down, color: _maroon)),
                  child: Text(_formatDate(_rateDate), style: const TextStyle(color: _maroon, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _goldRateController,
                readOnly: true,
                validator: (v) {
                  if (_loadingRate) return 'Gold rate is loading';
                  if (v == null || v.trim().isEmpty) return 'Save gold rate for this date first';
                  return _positiveNumber(v);
                },
                style: const TextStyle(color: _maroon, fontWeight: FontWeight.w800),
                decoration: _decoration('Saved Gold Rate / Gram', Icons.currency_rupee_rounded).copyWith(
                  suffixIcon: _loadingRate
                      ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                      : const Icon(Icons.lock_outline_rounded, color: AppTheme.primary),
                ),
              ),
              if (_rateMessage != null) ...[
                const SizedBox(height: 7),
                Text(_rateMessage!, style: TextStyle(color: _goldRateController.text.isEmpty ? const Color(0xFFFFC0A8) : AppTheme.goldLight, fontSize: 12)),
              ],
              if (_goldRateController.text.isEmpty && !_loadingRate) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _openGoldRates,
                    icon: const Icon(Icons.trending_up_rounded),
                    label: const Text('Open Gold Rate screen and save rates'),
                    style: TextButton.styleFrom(foregroundColor: AppTheme.gold),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _field(_grossWeightController, 'Gross Weight (g) *', Icons.scale_outlined,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                formatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}'))],
                validator: (value) {
                  final error = _positiveNumber(value);
                  if (error != null) return error;
                  final weight = double.parse(value!.trim());
                  if (weight > 99999) return 'Weight is too large';
                  return null;
                }),
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _continue,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Continue to Calculation'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.gold,
                    foregroundColor: _maroon,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title) => Text(title, style: const TextStyle(color: AppTheme.goldLight, fontSize: 17, fontWeight: FontWeight.w900));

  Widget _field(TextEditingController controller, String label, IconData icon, {
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
    TextCapitalization capitalization = TextCapitalization.none,
  }) {
    return TextFormField(
      controller: controller,
      validator: validator,
      keyboardType: keyboardType,
      inputFormatters: formatters,
      textCapitalization: capitalization,
      style: const TextStyle(color: _maroon),
      decoration: _decoration(label, icon),
    );
  }
}
