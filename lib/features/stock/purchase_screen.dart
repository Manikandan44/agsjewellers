import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import '../purchase/supplier_repository.dart';
import 'item_lookup_field.dart';
import 'stock_inward_repository.dart';

/// Purchase / Stock Inward (Super Admin only). The item is picked from the
/// existing Item Master by Item Code or Barcode; a purchase never creates an
/// item. Saving adds to Stock Balance and writes a Stock Ledger entry.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key});

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  final _supplier = TextEditingController();
  final _invoice = TextEditingController();
  int _lookupKey = 0;
  final _gross = TextEditingController();
  final _stone = TextEditingController(text: '0');
  final _qty = TextEditingController(text: '1');
  final _rate = TextEditingController();
  final _remarks = TextEditingController();
  DateTime _date = DateTime.now();
  Map<String, dynamic>? _item;
  List<Map<String, dynamic>> _suppliers = [];
  String? _error;
  bool _saving = false;

  double get _grossValue => double.tryParse(_gross.text.trim()) ?? 0;
  double get _stoneValue => double.tryParse(_stone.text.trim()) ?? 0;
  int get _qtyValue => int.tryParse(_qty.text.trim()) ?? 0;
  double get _net => _grossValue - _stoneValue;

  @override
  void initState() {
    super.initState();
    SupplierRepository.list(activeOnly: true).then((rows) {
      if (mounted) setState(() => _suppliers = rows);
    });
  }

  @override
  void dispose() {
    for (final c in [_supplier, _invoice, _gross, _stone, _qty, _rate, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Weights are the TOTAL received, so start from item weight x quantity.
  void _fillWeights() {
    final item = _item;
    if (item == null) return;
    final q = _qtyValue < 1 ? 1 : _qtyValue;
    String t(dynamic v) =>
        (((v as num?)?.toDouble() ?? 0) * q).toStringAsFixed(3);
    _gross.text = t(item['gross_weight']);
    _stone.text = t(item['stone_weight']);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final item = _item;
    if (item == null) {
      setState(() => _error = 'Select an item first (type the item name).');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await StockInwardRepository.savePurchase(
        supplierName: _supplier.text,
        supplierInvoiceNo: _invoice.text,
        purchaseDate: _date,
        itemId: item['id'] as int,
        grossWeight: _grossValue,
        stoneWeight: _stoneValue,
        quantity: _qtyValue,
        purchaseRate: double.tryParse(_rate.text.trim()),
        remarks: _remarks.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Purchase saved. Stock updated for ${item['item_code']}.')),
      );
      setState(() {
        _item = null;
        _supplier.clear();
        _lookupKey++;
        _gross.clear();
        _stone.text = '0';
        _qty.text = '1';
        _rate.clear();
        _remarks.clear();
        _saving = false;
      });
    } on ArgumentError catch (e) {
      setState(() {
        _error = '${e.message}';
        _saving = false;
      });
    } catch (_) {
      setState(() {
        _error = 'Could not save the purchase.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RoleGuard(
      permission: AppPermission.purchaseInward,
      child: Scaffold(
        appBar: AppBar(title: const Text('Purchase / Stock Inward'), actions: const [DashboardButton()]),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey('sup${_supplier.text}'),
              initialValue: _supplier.text.isEmpty ? null : _supplier.text,
              isExpanded: true,
              decoration: const InputDecoration(
                hintText: 'Select Supplier',
                prefixIcon: Icon(Icons.store_outlined),
              ),
              items: [
                for (final s in _suppliers)
                  DropdownMenuItem(
                    value: '${s['name']}',
                    child: Text('${s['name']}'
                        '${('${s['gstin'] ?? ''}').isEmpty ? '' : '  (${s['gstin']})'}'),
                  ),
              ],
              onChanged: (v) => setState(() => _supplier.text = v ?? ''),
            ),
            if (_suppliers.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                    'No active suppliers. Add one in Purchase Management, Suppliers.',
                    style: TextStyle(color: Colors.red, fontSize: 12)),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _invoice,
              decoration: const InputDecoration(labelText: 'Supplier Invoice Number'),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Purchase Date'),
                child: Text(
                    '${_date.day.toString().padLeft(2, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.year}'),
              ),
            ),
            const SizedBox(height: 10),
            ItemLookupField(
              key: ValueKey('look$_lookupKey'),
              finder: StockInwardRepository.findItem,
              lister: StockInwardRepository.listAllItems,
              onChanged: (found) => setState(() {
                _item = found;
                _error = null;
                if (found != null) _fillWeights();
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantity (pieces)'),
              onChanged: (_) => setState(_fillWeights),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _gross,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Total Gross Weight (g)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _stone,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Total Stone Weight (g)'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              'Net Weight: ${(_net < 0 ? 0 : _net).toStringAsFixed(3)} g (automatic)',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _rate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Purchase Rate (optional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _remarks,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Remarks (optional)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save Purchase'),
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
