import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import 'item_lookup_field.dart';
import 'stock_outward_history_screen.dart';
import 'stock_outward_repository.dart';

/// Stock Outward (Super Admin only) for items purchased and still in stock.
class StockOutwardScreen extends StatefulWidget {
  const StockOutwardScreen({super.key});

  @override
  State<StockOutwardScreen> createState() => _StockOutwardScreenState();
}

class _StockOutwardScreenState extends State<StockOutwardScreen> {
  final _qty = TextEditingController(text: '1');
  final _gross = TextEditingController();
  final _stone = TextEditingController(text: '0');
  final _remarks = TextEditingController();
  DateTime _date = DateTime.now();
  String _reason = StockOutwardRepository.reasonsForUser().first;
  Map<String, dynamic>? _item;
  int _lookupKey = 0;
  String? _error;
  bool _saving = false;

  int get _qtyValue => int.tryParse(_qty.text.trim()) ?? 0;
  double get _grossValue => double.tryParse(_gross.text.trim()) ?? 0;
  double get _stoneValue => double.tryParse(_stone.text.trim()) ?? 0;

  @override
  void dispose() {
    for (final c in [_qty, _gross, _stone, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Suggested weights: the whole remaining weight if all pieces go out,
  /// otherwise the item's own weight x quantity. The owner can change them.
  void _suggest() {
    final item = _item;
    if (item == null) return;
    final q = _qtyValue < 1 ? 1 : _qtyValue;
    final avail = (item['available_qty'] as num).toInt();
    double v(String k) => ((item[k] as num?) ?? 0).toDouble();
    final all = q == avail;
    _gross.text = (all ? v('available_gross') : v('gross_weight') * q).toStringAsFixed(3);
    _stone.text = (all ? v('available_stone') : v('stone_weight') * q).toStringAsFixed(3);
  }

  /// Reference number is generated automatically, e.g. OUT-20261110-180530.
  String _newRef() {
    final n = DateTime.now();
    String t(int v) => v.toString().padLeft(2, '0');
    return 'OUT-${n.year}${t(n.month)}${t(n.day)}-${t(n.hour)}${t(n.minute)}${t(n.second)}';
  }

  Future<void> _save() async {
    final item = _item;
    if (item == null) {
      setState(() => _error = 'Find an available item first.');
      return;
    }
    if (_remarks.text.trim().isEmpty) {
      setState(() => _error = 'Remarks is required (who took it / where / why).');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await StockOutwardRepository.saveOutward(
        itemId: item['id'] as int,
        date: _date,
        referenceNo: _newRef(),
        reason: _reason,
        quantity: _qtyValue,
        grossWeight: _grossValue,
        stoneWeight: _stoneValue,
        remarks: _remarks.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Outward saved. Stock reduced for ${item['item_code']}.')),
      );
      setState(() {
        _item = null;
        _lookupKey++;
        _qty.text = '1';
        _gross.clear();
        _stone.text = '0';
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
        _error = 'Could not save the outward.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RoleGuard(
      permission: AppPermission.sampleOutward,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stock Outward'),
          actions: [
            const DashboardButton(),
            IconButton(
              tooltip: 'Outward History',
              icon: const Icon(Icons.history),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const StockOutwardHistoryScreen()),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ItemLookupField(
              key: ValueKey(_lookupKey),
              finder: StockOutwardRepository.findAvailable,
              lister: StockOutwardRepository.listAvailable,
              notFoundMessage: 'No available stock for this Item Code / Barcode (not purchased, or already sold out).',
              onChanged: (item) => setState(() {
                _item = item;
                if (item != null) _suggest();
              }),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Transaction Date'),
                child: Text(
                    '${_date.day.toString().padLeft(2, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.year}'),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _reason,
              decoration: const InputDecoration(labelText: 'Reason'),
              items: [
                for (final r in StockOutwardRepository.reasonsForUser())
                  DropdownMenuItem(value: r, child: Text(r)),
              ],
              onChanged: (v) => setState(() => _reason = v ?? _reason),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantity (pieces)'),
              onChanged: (_) => setState(_suggest),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _gross,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Gross Weight going out (g)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _stone,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Stone Weight going out (g)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _remarks,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Remarks (required)', hintText: 'Who took it / where / why'),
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
                icon: const Icon(Icons.outbox_rounded),
                label: const Text('Save Outward'),
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
