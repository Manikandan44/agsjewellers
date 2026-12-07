import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/auth/role_guard.dart';
import '../stock/item_lookup_field.dart';
import 'purchase_calc.dart';
import 'purchase_repository.dart';
import 'supplier_repository.dart';

class _Line {
  _Line(this.item, this.gross, this.stone, this.rate);

  final Map<String, dynamic> item;
  double gross, stone, rate;
}

/// New purchase / open an existing one. Draft and pending purchases can be
/// edited; confirmed ones are read only. Stock changes only on Confirm.
class PurchaseEntryScreen extends StatefulWidget {
  const PurchaseEntryScreen({super.key, this.billId});

  final int? billId;

  @override
  State<PurchaseEntryScreen> createState() => _PurchaseEntryScreenState();
}

class _PurchaseEntryScreenState extends State<PurchaseEntryScreen> {
  final _invoice = TextEditingController();
  final _gstPct = TextEditingController();
  final _remarks = TextEditingController();
  List<Map<String, dynamic>> _suppliers = [];
  int? _supplierId;
  String? _basis;
  String? _gstMode;
  DateTime _date = DateTime.now();
  final List<_Line> _lines = [];
  int? _billId;
  String _status = PurchaseRepository.draft;
  String? _purchaseNo;
  bool _loading = true;
  bool _busy = false;
  int _stamp = 0;

  bool get _readOnly =>
      _status == PurchaseRepository.confirmed || _status == PurchaseRepository.cancelled;

  Map<String, dynamic>? get _supplier {
    for (final s in _suppliers) {
      if (s['id'] == _supplierId) return s;
    }
    return null;
  }

  bool get _supplierRegistered =>
      '${_supplier?['gstin'] ?? ''}'.trim().isNotEmpty;

  double get _pct => double.tryParse(_gstPct.text.trim()) ?? 0;

  PurchaseTotals? get _totals {
    if (_basis == null || _gstMode == null || _lines.isEmpty) return null;
    try {
      return PurchaseCalc.totals(
        _lines
            .map((l) => PurchaseCalc.lineAmount(_basis!, l.gross, l.stone, l.rate))
            .toList(),
        _gstMode!,
        _gstMode == PurchaseCalc.gstNone ? 0 : _pct,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _invoice.dispose();
    _gstPct.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    _suppliers = await SupplierRepository.list();
    if (widget.billId != null) {
      final data = await PurchaseRepository.get(widget.billId!);
      if (data != null) {
        final b = data['bill'] as Map<String, dynamic>;
        _billId = b['id'] as int;
        _status = '${b['status']}';
        _purchaseNo = '${b['purchase_no']}';
        _supplierId = b['supplier_id'] as int;
        _invoice.text = '${b['supplier_invoice_no']}';
        _date = DateTime.tryParse('${b['invoice_date']}') ?? DateTime.now();
        _basis = '${b['rate_basis']}';
        _gstMode = '${b['gst_mode']}';
        final p = (b['gst_percent'] as num).toDouble();
        _gstPct.text = p > 0 ? '$p' : '';
        _remarks.text = '${b['remarks'] ?? ''}';
        for (final l in data['lines'] as List<Map<String, dynamic>>) {
          _lines.add(_Line(
            {
              'id': l['item_id'],
              'item_code': l['item_code'],
              'item_name': l['item_name'],
              'purity': l['purity'],
            },
            (l['gross_weight'] as num).toDouble(),
            (l['stone_weight'] as num).toDouble(),
            (l['rate'] as num).toDouble(),
          ));
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _stamp++;
    });
  }

  void _msg(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _addLine() async {
    final line = await showDialog<_Line>(
      context: context,
      builder: (_) => _LineDialog(billId: _billId),
    );
    if (line == null) return;
    if (_lines.any((l) => l.item['id'] == line.item['id'])) {
      _msg('This item is already added.');
      return;
    }
    setState(() => _lines.add(line));
  }

  Future<int?> _save({required bool send}) async {
    final sid = _supplierId;
    if (sid == null) {
      _msg('Select a supplier.');
      return null;
    }
    try {
      final id = await PurchaseRepository.save(
        billId: _billId,
        supplierId: sid,
        invoiceNo: _invoice.text,
        invoiceDate: _date,
        rateBasis: _basis,
        gstMode: _supplierRegistered ? _gstMode : PurchaseCalc.gstNone,
        gstPercent: _pct,
        lines: _lines
            .map((l) => PurchaseLineInput(
                itemId: l.item['id'] as int, rate: l.rate))
            .toList(),
        remarks: _remarks.text,
        sendForVerification: send,
      );
      _billId = id;
      return id;
    } catch (e) {
      _msg(purchaseErrorText(e));
      return null;
    }
  }

  Future<void> _saveDraft({required bool send}) async {
    setState(() => _busy = true);
    final id = await _save(send: send);
    if (!mounted) return;
    setState(() => _busy = false);
    if (id != null) {
      _msg(send ? 'Sent for verification.' : 'Draft saved. Stock not changed.');
      Navigator.pop(context);
    }
  }

  Future<void> _confirm() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Confirm Purchase?'),
        content: const Text(
            'Stock will be increased for every item in this purchase. A confirmed purchase cannot be edited or deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Yes, Confirm')),
        ],
      ),
    );
    if (yes != true) return;
    setState(() => _busy = true);
    final sid = _supplierId;
    if (sid == null) {
      setState(() => _busy = false);
      _msg('Select a supplier.');
      return;
    }
    try {
      // Save + confirm in ONE transaction: if confirming fails, nothing is saved.
      await PurchaseRepository.saveAndConfirm(
        billId: _billId,
        supplierId: sid,
        invoiceNo: _invoice.text,
        invoiceDate: _date,
        rateBasis: _basis,
        gstMode: _supplierRegistered ? _gstMode : PurchaseCalc.gstNone,
        gstPercent: _pct,
        lines: _lines
            .map((l) => PurchaseLineInput(itemId: l.item['id'] as int, rate: l.rate))
            .toList(),
        remarks: _remarks.text,
      );
      if (!mounted) return;
      _msg('Purchase confirmed. Stock updated.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _msg(purchaseErrorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals;
    final activeOrCurrent = _suppliers
        .where((s) => (s['is_active'] as int?) == 1 || s['id'] == _supplierId)
        .toList();
    return RoleGuard(
      permission: AppPermission.purchaseManagement,
      child: Scaffold(
        appBar: AppBar(
            title: Text(_purchaseNo == null ? 'New Purchase' : '$_purchaseNo  ($_status)'), actions: const [DashboardButton()]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : AbsorbPointer(
                absorbing: _readOnly || _busy,
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    DropdownButtonFormField<int>(
                      key: ValueKey('sup$_stamp'),
                      initialValue: _supplierId,
                      decoration: const InputDecoration(labelText: 'Supplier *'),
                      items: [
                        for (final s in activeOrCurrent)
                          DropdownMenuItem(
                              value: s['id'] as int,
                              child: Text('${s['name']}${'${s['gstin'] ?? ''}'.isEmpty ? '' : '  (${s['gstin']})'}')),
                      ],
                      onChanged: (v) => setState(() {
                        _supplierId = v;
                        // GST choice belongs to the supplier: start fresh.
                        _gstMode = _supplierRegistered ? null : PurchaseCalc.gstNone;
                        _gstPct.clear();
                        _stamp++;
                      }),
                    ),
                    TextField(
                        controller: _invoice,
                        decoration: const InputDecoration(labelText: 'Supplier Invoice No *')),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Invoice Date: ${_date.toIso8601String().substring(0, 10)}'),
                      trailing: const Icon(Icons.calendar_today),
                      onTap: _pickDate,
                    ),
                    DropdownButtonFormField<String>(
                      key: ValueKey('basis$_stamp'),
                      initialValue: _basis,
                      decoration: const InputDecoration(labelText: 'Purchase Rate Basis *'),
                      items: [
                        for (final e in PurchaseCalc.basisLabels.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => _basis = v),
                    ),
                    if (_supplierId != null && !_supplierRegistered)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Unregistered supplier (no GSTIN): no GST.'),
                      )
                    else ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey('gst${_stamp}_$_supplierId'),
                        initialValue: _gstMode,
                        decoration: const InputDecoration(labelText: 'GST *'),
                        items: [
                          for (final e in PurchaseCalc.gstLabels.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                        ],
                        onChanged: (v) => setState(() => _gstMode = v),
                      ),
                      if (_gstMode != null && _gstMode != PurchaseCalc.gstNone)
                        TextField(
                          controller: _gstPct,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'GST %'),
                          onChanged: (_) => setState(() {}),
                        ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                            child: Text('Items',
                                style: TextStyle(fontWeight: FontWeight.w700))),
                        OutlinedButton.icon(
                            onPressed: _addLine,
                            icon: const Icon(Icons.add),
                            label: const Text('Add Item')),
                      ],
                    ),
                    for (var i = 0; i < _lines.length; i++)
                      Card(
                        child: ListTile(
                          title: Text('${_lines[i].item['item_code']}  -  ${_lines[i].item['item_name']}'),
                          subtitle: Text(
                              'Gross ${_lines[i].gross.toStringAsFixed(3)} | Stone ${_lines[i].stone.toStringAsFixed(3)} | Net ${PurchaseCalc.net(_lines[i].gross, _lines[i].stone).toStringAsFixed(3)} g\n'
                              'Rate ${_lines[i].rate}  =  ₹${_basis == null ? '-' : PurchaseCalc.lineAmount(_basis!, _lines[i].gross, _lines[i].stone, _lines[i].rate).toStringAsFixed(2)}'),
                          isThreeLine: true,
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => setState(() => _lines.removeAt(i)),
                          ),
                        ),
                      ),
                    TextField(
                        controller: _remarks,
                        decoration: const InputDecoration(labelText: 'Remarks')),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: t == null
                            ? const Text('Select rate basis, GST option and add items to see totals.')
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Items total: ₹${t.itemsTotal.toStringAsFixed(2)}'),
                                  Text('Taxable amount: ₹${t.taxable.toStringAsFixed(2)}'),
                                  Text('GST: ₹${t.gst.toStringAsFixed(2)}'),
                                  Text('Grand total: ₹${t.grand.toStringAsFixed(2)}',
                                      style: const TextStyle(fontWeight: FontWeight.w700)),
                                ],
                              ),
                      ),
                    ),
                    if (!_readOnly)
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                              onPressed: () => _saveDraft(send: false),
                              child: const Text('Save Draft')),
                          OutlinedButton(
                              onPressed: () => _saveDraft(send: true),
                              child: const Text('Send for Verification')),
                          // Only the owner confirms (stock changes on Confirm).
                          if (AuthSession.can(AppPermission.stockManagement))
                            FilledButton(
                                onPressed: _confirm,
                                child: const Text('Confirm Purchase')),
                        ],
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _LineDialog extends StatefulWidget {
  const _LineDialog({this.billId});

  final int? billId;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  final _rate = TextEditingController();
  Map<String, dynamic>? _item;
  String? _error;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  double _num(dynamic v) => ((v as num?) ?? 0).toDouble();

  void _ok() {
    final item = _item;
    final r = double.tryParse(_rate.text.trim());
    if (item == null) {
      setState(() => _error = 'Find an available item first.');
    } else if (r == null || r < 0) {
      setState(() => _error = 'Enter the purchase rate.');
    } else {
      // Weights come from Item Master and cannot be changed here.
      Navigator.pop(
          context,
          _Line(item, _num(item['gross_weight']), _num(item['stone_weight']), r));
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return AlertDialog(
      title: const Text('Add Item'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ItemLookupField(
                finder: (code) => PurchaseRepository.findItemForPurchase(code,
                    exceptBillId: widget.billId),
                lister: () => PurchaseRepository.listItemsForPurchase(
                    exceptBillId: widget.billId),
                onChanged: (i) => setState(() => _item = i),
              ),
              if (item != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                      'Weights from Item Master (not editable): Gross ${_num(item['gross_weight']).toStringAsFixed(3)} | Stone ${_num(item['stone_weight']).toStringAsFixed(3)} | Net ${_num(item['net_weight']).toStringAsFixed(3)} g | Qty 1'),
                ),
              TextField(
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Purchase Rate')),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _ok, child: const Text('Add')),
      ],
    );
  }
}
