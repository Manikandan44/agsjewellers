import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/utils/paged_table.dart';
import 'purchase_entry_screen.dart';
import 'purchase_repository.dart';

/// Purchase History and Pending Verification list.
class PurchaseHistoryScreen extends StatefulWidget {
  const PurchaseHistoryScreen({super.key, this.pendingOnly = false});

  final bool pendingOnly;

  @override
  State<PurchaseHistoryScreen> createState() => _PurchaseHistoryScreenState();
}

class _PurchaseHistoryScreenState extends State<PurchaseHistoryScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String _filter = 'ALL';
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
    final rows = await PurchaseRepository.list();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _open(Map<String, dynamic> r) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PurchaseEntryScreen(billId: r['id'] as int)),
    );
    _load();
  }

  bool _isPending(String s) =>
      s == PurchaseRepository.draft || s == PurchaseRepository.pending;

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = _rows.where((r) {
      final st = '${r['status']}';
      if (widget.pendingOnly && !_isPending(st)) return false;
      if (!widget.pendingOnly && _filter != 'ALL' && st != _filter) return false;
      if (q.isEmpty) return true;
      return '${r['purchase_no']} ${r['supplier_name']} ${r['supplier_invoice_no']}'
          .toLowerCase()
          .contains(q);
    }).toList();
    return RoleGuard(
      permission: AppPermission.purchaseManagement,
      child: Scaffold(
        appBar: AppBar(
            title: Text(widget.pendingOnly ? 'Pending Verification' : 'Purchase History'), actions: const [DashboardButton()]),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search purchase no / supplier / invoice'),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (!widget.pendingOnly)
              Wrap(
                spacing: 8,
                children: [
                  for (final f in [
                    'ALL',
                    PurchaseRepository.draft,
                    PurchaseRepository.pending,
                    PurchaseRepository.confirmed,
                  ])
                    ChoiceChip(
                      label: Text(f == 'ALL' ? 'All' : f.replaceAll('_', ' ')),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                ],
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                      ? const Center(child: Text('No purchases.'))
                      : Scrollbar(
                          controller: _scroll,
                          thumbVisibility: true,
                          child: ListView(
                            controller: _scroll,
                            padding: const EdgeInsets.all(12),
                            children: [
                              PagedTable(
                                key: ValueKey('$_filter|$_query'),
                                minWidth: 1100,
                                columns: const [
                                  PagedColumn('Purchase No', flex: 2),
                                  PagedColumn('Supplier', flex: 2),
                                  PagedColumn('Invoice No', flex: 2),
                                  PagedColumn('Date', flex: 2),
                                  PagedColumn('Items'),
                                  PagedColumn('Gross (g)', flex: 2),
                                  PagedColumn('Net (g)', flex: 2),
                                  PagedColumn('Total', flex: 2),
                                  PagedColumn('Status', flex: 3),
                                  PagedColumn('Action', flex: 2),
                                ],
                                rows: [
                                  for (final r in shown)
                                    [
                                      Text('${r['purchase_no']}',
                                          style: const TextStyle(fontWeight: FontWeight.w700)),
                                      Text('${r['supplier_name']}'),
                                      Text('${r['supplier_invoice_no']}'),
                                      Text('${r['invoice_date']}'),
                                      Text('${r['item_count']}'),
                                      Text((r['total_gross'] as num).toStringAsFixed(3)),
                                      Text((r['total_net'] as num).toStringAsFixed(3)),
                                      Text('₹${(r['grand_total'] as num).toStringAsFixed(2)}'),
                                      Text('${r['status']}'.replaceAll('_', ' '),
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: '${r['status']}' == PurchaseRepository.confirmed
                                                  ? Colors.green
                                                  : Colors.orange.shade800)),
                                      Row(mainAxisSize: MainAxisSize.min, children: [
                                        IconButton(
                                          tooltip: 'View',
                                          icon: const Icon(Icons.visibility_outlined),
                                          onPressed: () => _open(r),
                                        ),
                                        if (_isPending('${r['status']}'))
                                          IconButton(
                                            tooltip: 'Edit',
                                            icon: const Icon(Icons.edit_outlined),
                                            onPressed: () => _open(r),
                                          ),
                                      ]),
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
