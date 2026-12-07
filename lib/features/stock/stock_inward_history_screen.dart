import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import 'stock_inward_entry_repository.dart';
import 'stock_inward_rules.dart';

/// Read-only list of confirmed Opening Stock / Manual Inward entries.
class StockInwardHistoryScreen extends StatefulWidget {
  const StockInwardHistoryScreen({super.key, this.type});

  final String? type;

  @override
  State<StockInwardHistoryScreen> createState() => _StockInwardHistoryScreenState();
}

class _StockInwardHistoryScreenState extends State<StockInwardHistoryScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    StockInwardEntryRepository.listEntries(type: widget.type).then((r) {
      if (!mounted) return;
      setState(() {
        _rows = r;
        _loading = false;
      });
    });
  }

  Future<void> _show(Map<String, dynamic> e) async {
    final items = await StockInwardEntryRepository.entryItems(e['id'] as int);
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${e['entry_no']}'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text('${StockInwardRules.sourceLabel('${e['entry_type']}')} | ${e['entry_date']}'),
              if ('${e['remarks'] ?? ''}'.isNotEmpty) Text('Remarks: ${e['remarks']}'),
              const Divider(),
              for (final i in items)
                Text(
                    '${i['item_code']}  |  Gross ${(i['gross_weight'] as num).toStringAsFixed(3)}  Stone ${(i['stone_weight'] as num).toStringAsFixed(3)}  Net ${(i['net_weight'] as num).toStringAsFixed(3)} g'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RoleGuard(
      permission: AppPermission.stockManagement,
      child: Scaffold(
        appBar: AppBar(title: const Text('Stock Inward History'), actions: const [DashboardButton()]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _rows.isEmpty
                ? const Center(child: Text('No entries yet.'))
                : ListView.builder(
                    itemCount: _rows.length,
                    itemBuilder: (_, i) {
                      final e = _rows[i];
                      return ListTile(
                        title: Text(
                            '${e['entry_no']}  |  ${StockInwardRules.sourceLabel('${e['entry_type']}')}'),
                        subtitle: Text(
                            '${e['entry_date']}  |  ${e['item_count']} item(s)  |  By ${e['created_by_name'] ?? '-'}'
                            '${'${e['remarks'] ?? ''}'.isEmpty ? '' : '\n${e['remarks']}'}'),
                        isThreeLine: '${e['remarks'] ?? ''}'.isNotEmpty,
                        onTap: () => _show(e),
                      );
                    },
                  ),
      ),
    );
  }
}
