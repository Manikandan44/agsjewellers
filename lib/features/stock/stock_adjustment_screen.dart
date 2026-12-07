import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import 'item_lookup_field.dart';
import 'stock_adjustment_history_screen.dart';
import 'stock_adjustment_repository.dart';
import 'stock_inward_repository.dart';

/// Stock Adjustments (Super Admin only): increase or decrease with a reason.
/// Every adjustment goes through the ledger; history is never edited.
class StockAdjustmentScreen extends StatefulWidget {
  const StockAdjustmentScreen({super.key});

  @override
  State<StockAdjustmentScreen> createState() => _StockAdjustmentScreenState();
}

class _StockAdjustmentScreenState extends State<StockAdjustmentScreen> {
  final _qty = TextEditingController(text: '0');
  final _gross = TextEditingController(text: '0');
  final _stone = TextEditingController(text: '0');
  final _remarks = TextEditingController();
  bool _increase = true;
  String? _reason;
  bool _confirmed = false;
  Map<String, dynamic>? _item;
  int _lookupKey = 0;
  String? _error;
  bool _saving = false;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    for (final c in [_qty, _gross, _stone, _remarks]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final rows = await StockAdjustmentRepository.history();
    if (mounted) setState(() => _history = rows);
  }

  Future<void> _save() async {
    final item = _item;
    if (item == null) {
      setState(() => _error = 'Find an item first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await StockAdjustmentRepository.save(
        itemId: item['id'] as int,
        increase: _increase,
        quantity: int.tryParse(_qty.text.trim()) ?? 0,
        grossWeight: double.tryParse(_gross.text.trim()) ?? 0,
        stoneWeight: double.tryParse(_stone.text.trim()) ?? 0,
        reason: _reason ?? '',
        remarks: _remarks.text,
        confirmed: _confirmed,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Adjustment saved for ${item['item_code']}.')),
      );
      setState(() {
        _item = null;
        _lookupKey++;
        _qty.text = '0';
        _gross.text = '0';
        _stone.text = '0';
        _remarks.clear();
        _reason = null;
        _confirmed = false;
        _saving = false;
      });
      await _loadHistory();
    } on ArgumentError catch (e) {
      setState(() {
        _error = '${e.message}';
        _saving = false;
      });
    } catch (_) {
      setState(() {
        _error = 'Could not save the adjustment.';
        _saving = false;
      });
    }
  }

  Future<void> _openHistory() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const StockAdjustmentHistoryScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reasons = _increase
        ? StockAdjustmentRepository.increaseReasons
        : StockAdjustmentRepository.decreaseReasons;
    return RoleGuard(
      permission: AppPermission.stockManagement,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stock Adjustment'),
          actions: [
            const DashboardButton(),
            IconButton(
              tooltip: 'Adjustment History',
              icon: const Icon(Icons.history),
              onPressed: _openHistory,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ItemLookupField(
              key: ValueKey(_lookupKey),
              finder: StockInwardRepository.findItem,
              lister: StockInwardRepository.listAllItems,
              onChanged: (item) => setState(() => _item = item),
            ),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Increase'), icon: Icon(Icons.add)),
                ButtonSegment(value: false, label: Text('Decrease'), icon: Icon(Icons.remove)),
              ],
              selected: {_increase},
              onSelectionChanged: (s) => setState(() {
                _increase = s.first;
                _reason = null;
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantity (pieces)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _gross,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Gross Weight (g)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _stone,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Stone Weight (g)'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              key: ValueKey('reason-$_increase'),
              initialValue: _reason,
              decoration: const InputDecoration(labelText: 'Reason (required)'),
              items: [
                for (final r in reasons) DropdownMenuItem(value: r, child: Text(r)),
              ],
              onChanged: (v) => setState(() => _reason = v),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _remarks,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Remarks'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _confirmed,
              onChanged: (v) => setState(() => _confirmed = v ?? false),
              title: const Text('I confirm this stock adjustment. It cannot be edited or deleted later.'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Save Adjustment'),
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _openHistory,
              icon: const Icon(Icons.history),
              label: Text('View Adjustment History (${_history.length})'),
            ),
          ],
        ),
      ),
    );
  }
}
