import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/utils/paged_table.dart';
import 'purchase_repository.dart';
import 'supplier_repository.dart';

/// Supplier list: add, view and edit. No delete (make inactive instead).
class SupplierScreen extends StatefulWidget {
  const SupplierScreen({super.key});

  @override
  State<SupplierScreen> createState() => _SupplierScreenState();
}

class _SupplierScreenState extends State<SupplierScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String _query = '';
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await SupplierRepository.list();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _edit([Map<String, dynamic>? s]) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierDialog(supplier: s),
    );
    if (ok == true) {
      await _load();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Colors.green, size: 52),
          title: const Text('Supplier Saved Successfully', textAlign: TextAlign.center),
          content: Text(
            s == null ? 'New supplier has been added.' : 'Supplier details have been updated.',
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _rows
        : _rows
            .where((r) =>
                '${r['name']} ${r['mobile']} ${r['gstin']} ${r['supplier_code']}'
                    .toLowerCase()
                    .contains(q))
            .toList();
    return RoleGuard(
      permission: AppPermission.purchaseManagement,
      child: Scaffold(
        appBar: AppBar(title: const Text('Suppliers'), actions: const [DashboardButton()]),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('Add Supplier'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: 'Search supplier'),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                      ? const Center(child: Text('No suppliers yet.'))
                      : Scrollbar(
                          controller: _scroll,
                          thumbVisibility: true,
                          child: ListView(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                            children: [
                              PagedTable(
                                key: ValueKey(_query),
                                columns: const [
                                  PagedColumn('Supplier ID', flex: 2),
                                  PagedColumn('Name', flex: 3),
                                  PagedColumn('Mobile', flex: 2),
                                  PagedColumn('GSTIN', flex: 3),
                                  PagedColumn('Address', flex: 3),
                                  PagedColumn('Status', flex: 2),
                                  PagedColumn('Action'),
                                ],
                                rows: [
                                  for (final s in shown)
                                    [
                                      Text('${s['supplier_code']}',
                                          style: const TextStyle(fontWeight: FontWeight.w700)),
                                      Text('${s['name']}'),
                                      Text('${s['mobile'] ?? ''}'),
                                      Text(('${s['gstin'] ?? ''}').isEmpty
                                          ? 'Unregistered'
                                          : '${s['gstin']}'),
                                      Text('${s['address'] ?? ''}'),
                                      Text(
                                        (s['is_active'] as int?) == 1 ? 'Active' : 'Inactive',
                                        style: TextStyle(
                                            color: (s['is_active'] as int?) == 1
                                                ? Colors.green
                                                : Colors.red,
                                            fontWeight: FontWeight.w600),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () => _edit(s),
                                      ),
                                    ],
                                ],
                              ),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SupplierDialog extends StatefulWidget {
  const _SupplierDialog({this.supplier});

  final Map<String, dynamic>? supplier;

  @override
  State<_SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<_SupplierDialog> {
  late final _name = TextEditingController(text: '${widget.supplier?['name'] ?? ''}');
  late final _mobile = TextEditingController(text: '${widget.supplier?['mobile'] ?? ''}');
  late final _gstin = TextEditingController(text: '${widget.supplier?['gstin'] ?? ''}');
  late final _address = TextEditingController(text: '${widget.supplier?['address'] ?? ''}');
  late bool _active = (widget.supplier?['is_active'] as int? ?? 1) == 1;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _gstin, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await SupplierRepository.save(
        id: widget.supplier?['id'] as int?,
        name: _name.text,
        mobile: _mobile.text,
        gstin: _gstin.text,
        address: _address.text,
        isActive: _active,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = purchaseErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.supplier == null ? 'Add Supplier' : 'Edit Supplier'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.supplier != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Supplier ID: ${widget.supplier!['supplier_code']}'),
                ),
              const SizedBox(height: 4),
              TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      hintText: 'Supplier Name *', prefixIcon: Icon(Icons.store_outlined))),
              const SizedBox(height: 12),
              TextField(
                  controller: _mobile,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                      hintText: 'Mobile Number (10 digits)',
                      prefixIcon: Icon(Icons.phone_android_rounded))),
              const SizedBox(height: 12),
              TextField(
                  controller: _gstin,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [LengthLimitingTextInputFormatter(15)],
                  decoration: const InputDecoration(
                      hintText: 'GSTIN (empty for unregistered supplier)',
                      prefixIcon: Icon(Icons.receipt_long_outlined))),
              const SizedBox(height: 12),
              TextField(
                  controller: _address,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      hintText: 'Address', prefixIcon: Icon(Icons.location_on_outlined))),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
