import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/utils/paged_table.dart';
import 'stock_adjustment_repository.dart';
import 'stock_repository.dart';

/// All stock adjustments, newest first (Super Admin only, read-only).
class StockAdjustmentHistoryScreen extends StatefulWidget {
  const StockAdjustmentHistoryScreen({super.key});

  @override
  State<StockAdjustmentHistoryScreen> createState() =>
      _StockAdjustmentHistoryScreenState();
}

class _StockAdjustmentHistoryScreenState
    extends State<StockAdjustmentHistoryScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String _query = '';
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await StockAdjustmentRepository.history();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  String _w(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _rows
        : _rows
            .where((r) =>
                '${r['item_code']} ${r['item_name']} ${r['reason']} ${r['remarks']} ${r['created_by_name']}'
                    .toLowerCase()
                    .contains(q))
            .toList();
    return RoleGuard(
      permission: AppPermission.stockManagement,
      child: Scaffold(
        appBar: AppBar(title: const Text('Adjustment History'), actions: const [DashboardButton()]),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search item, reason, remarks or user',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : Scrollbar(
                      controller: _scroll,
                      thumbVisibility: true,
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                        children: [
                          PagedTable(
                            key: ValueKey(_query),
                            minWidth: 1100,
                            columns: const [
                              PagedColumn('Date', flex: 3),
                              PagedColumn('Item Code', flex: 2),
                              PagedColumn('Item Name', flex: 3),
                              PagedColumn('Type', flex: 2),
                              PagedColumn('Qty'),
                              PagedColumn('Gross (g)', flex: 2),
                              PagedColumn('Net (g)', flex: 2),
                              PagedColumn('Reason', flex: 3),
                              PagedColumn('Remarks', flex: 3),
                              PagedColumn('By', flex: 2),
                            ],
                            rows: [
                              for (final r in shown)
                                [
                                  Text(StockRepository.formatTime(r['created_at'])),
                                  Text('${r['item_code']}',
                                      style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('${r['item_name']}'),
                                  Text(
                                    '${r['direction']}',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: '${r['direction']}' == 'INCREASE'
                                            ? Colors.green
                                            : Colors.red),
                                  ),
                                  Text('${r['quantity']}'),
                                  Text(_w(r['gross_weight'])),
                                  Text(_w(r['net_weight'])),
                                  Text('${r['reason']}'),
                                  Text('${r['remarks'] ?? ''}'),
                                  Text('${r['created_by_name'] ?? '-'}'),
                                ],
                            ],
                          ),
                          if (shown.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: Text('No adjustments yet.')),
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
