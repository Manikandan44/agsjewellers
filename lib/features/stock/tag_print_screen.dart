import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/utils/paged_table.dart';
import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import 'stock_repository.dart';
import 'tag_preview_screen.dart';

/// Print / reprint tags of EXISTING items. No add, edit, categories, history.
class TagPrintScreen extends StatefulWidget {
  const TagPrintScreen({super.key});

  @override
  State<TagPrintScreen> createState() => _TagPrintScreenState();
}

class _TagPrintScreenState extends State<TagPrintScreen> {
  List<Map<String, dynamic>> _items = [];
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
    StockRepository.getItemsForTags().then((rows) {
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _items
        : _items
            .where((i) =>
                '${i['item_code']} ${i['item_name']} ${i['category']}'
                    .toLowerCase()
                    .contains(q))
            .toList();
    return RoleGuard(
      permission: AppPermission.tagPrint,
      child: Scaffold(
        appBar: AppBar(title: const Text('Print Tags'), actions: const [DashboardButton()]),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search Item Code / Name',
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
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                        children: [
                          PagedTable(
                            key: ValueKey(q),
                            minWidth: 700,
                            columns: const [
                              PagedColumn('Item Code', flex: 2),
                              PagedColumn('Item Name', flex: 3),
                              PagedColumn('Category', flex: 2),
                              PagedColumn('Purity', flex: 2),
                              PagedColumn('Action', flex: 1),
                            ],
                            rows: [
                              for (final i in shown)
                                [
                                  Text('${i['item_code']}'),
                                  Text('${i['item_name']}'),
                                  Text('${i['category']}'),
                                  Text(StockRepository.purityLabel('${i['purity']}')),
                                  IconButton(
                                    tooltip: 'Print Tag',
                                    icon: const Icon(Icons.print_outlined),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) => TagPreviewScreen(items: [i])),
                                    ),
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
