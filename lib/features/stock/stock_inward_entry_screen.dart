import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/utils/paged_table.dart';
import 'item_lookup_field.dart';
import 'stock_inward_entry_repository.dart';
import 'stock_inward_history_screen.dart';
import 'stock_inward_rules.dart';
import 'stock_repository.dart';
import 'stock_screen.dart';

/// Opening Stock / Manual Stock Inward (Super Admin only). The item must
/// already exist in Item Master; weights come from Item Master and cannot be
/// changed here; quantity is always 1.
class StockInwardEntryScreen extends StatefulWidget {
  const StockInwardEntryScreen({super.key, required this.type});

  /// [StockInwardRules.opening] or [StockInwardRules.manual].
  final String type;

  @override
  State<StockInwardEntryScreen> createState() => _StockInwardEntryScreenState();
}

class _StockInwardEntryScreenState extends State<StockInwardEntryScreen> {
  final _remarks = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _found;
  DateTime _date = DateTime.now();
  bool _closed = false;
  bool _loading = true;
  bool _busy = false;
  int _stamp = 0;

  bool get _isOpening => widget.type == StockInwardRules.opening;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _remarks.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final closed =
        _isOpening ? await StockInwardEntryRepository.isOpeningClosed() : false;
    if (!mounted) return;
    setState(() {
      _closed = closed;
      _loading = false;
    });
  }

  void _msg(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  String _w(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);

  void _addFound() {
    final item = _found;
    if (item == null) return;
    if (_items.any((i) => i['id'] == item['id'])) {
      _msg('This item is already in the list.');
      return;
    }
    setState(() {
      _items.add(item);
      _found = null;
      _stamp++;
    });
  }

  /// Lists the Item Master items that can still be stocked, with a search box
  /// and tick boxes, so several items can be added at once without typing codes.
  Future<void> _chooseFromList() async {
    List<Map<String, dynamic>> all;
    try {
      all = await StockInwardEntryRepository.listItemsForInward();
    } catch (e) {
      _msg('$e');
      return;
    }
    all = all.where((r) => !_items.any((i) => i['id'] == r['id'])).toList();
    if (!mounted) return;
    if (all.isEmpty) {
      _msg('No items left to add. Create a new item in Item Master first.');
      return;
    }
    final picked = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (_) => _ItemPickerDialog(items: all, weight: _w),
    );
    if (picked == null || picked.isEmpty) return;
    setState(() {
      _items.addAll(picked);
      _found = null;
      _stamp++;
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<bool> _ask(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('No')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _confirm() async {
    if (_items.isEmpty) {
      _msg('Add at least one item.');
      return;
    }
    final ok = await _ask(
      _isOpening ? 'Confirm Opening Stock?' : 'Confirm Manual Inward?',
      '${_items.length} item(s) will be added to stock. A confirmed entry cannot be edited or deleted.',
      'Yes, Confirm',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await StockInwardEntryRepository.confirm(
        type: widget.type,
        date: _isOpening ? _date : null,
        remarks: _remarks.text,
        itemIds: _items.map((i) => i['id'] as int).toList(),
      );
      if (!mounted) return;
      final n = _items.length;
      setState(() {
        _items.clear();
        _remarks.clear();
        _found = null;
        _stamp++;
        _busy = false;
      });
      _msg('$n item(s) added to stock.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _msg(e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  Future<void> _closeOpening() async {
    final ok = await _ask(
      'Close Opening Stock?',
      'After closing, Opening Stock cannot be opened again. New stock can only be added through Manual Stock Inward or Purchase.',
      'Yes, Close',
    );
    if (!ok) return;
    try {
      await StockInwardEntryRepository.closeOpeningStock();
      if (mounted) setState(() => _closed = true);
    } catch (e) {
      if (mounted) _msg('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isOpening ? 'Opening Stock' : 'Manual Stock Inward';
    return RoleGuard(
      permission: _isOpening ? AppPermission.stockManagement : AppPermission.manualInward,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            const DashboardButton(),
            IconButton(
              tooltip: 'History',
              icon: const Icon(Icons.history),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => StockInwardHistoryScreen(type: widget.type)),
              ),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _closed
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Opening Stock is closed. Use Manual Stock Inward or Purchase Management to add new stock.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : AbsorbPointer(
                    absorbing: _busy,
                    child: Scrollbar(
                      controller: _scroll,
                      thumbVisibility: true,
                      child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      children: [
                        Text(
                          _isOpening
                              ? 'Register jewellery already available in the shop. No supplier or invoice needed.'
                              : 'Add new jewellery without a supplier invoice. Remarks are required.',
                        ),
                        const SizedBox(height: 8),
                        if (_isOpening)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                'Opening date: ${_date.toIso8601String().substring(0, 10)}'),
                            trailing: const Icon(Icons.calendar_today),
                            onTap: _pickDate,
                          )
                        else
                          Text(
                              'Date: ${DateTime.now().toIso8601String().substring(0, 10)} (today)'),
                        TextField(
                          controller: _remarks,
                          decoration: InputDecoration(
                              labelText: _isOpening ? 'Remarks (optional)' : 'Remarks *'),
                        ),
                        const SizedBox(height: 12),
                        ItemLookupField(
                          key: ValueKey('look$_stamp'),
                          finder: StockInwardEntryRepository.findItemForInward,
                          lister: StockInwardEntryRepository.listItemsForInward,
                          onChanged: (item) => setState(() => _found = item),
                        ),
                        Row(
                          children: [
                            FilledButton.icon(
                              onPressed: _found == null ? null : _addFound,
                              icon: const Icon(Icons.add),
                              label: const Text('Add to list'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _chooseFromList,
                              icon: const Icon(Icons.list_alt),
                              label: const Text('Choose from list'),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const StockScreen()),
                              ),
                              child: const Text('Create new item (Item Master)'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_items.isNotEmpty)
                          PagedTable(
                            minWidth: 900,
                            columns: const [
                              PagedColumn('Item Code', flex: 2),
                              PagedColumn('Item Name', flex: 3),
                              PagedColumn('Category', flex: 2),
                              PagedColumn('Purity', flex: 2),
                              PagedColumn('Qty'),
                              PagedColumn('Gross (g)', flex: 2),
                              PagedColumn('Stone (g)', flex: 2),
                              PagedColumn('Net (g)', flex: 2),
                              PagedColumn('Action'),
                            ],
                            rows: [
                              for (var i = 0; i < _items.length; i++)
                                [
                                  Text('${_items[i]['item_code']}',
                                      style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('${_items[i]['item_name']}'),
                                  Text('${_items[i]['category']}'),
                                  Text(StockRepository.purityLabel('${_items[i]['purity']}')),
                                  const Text('1'),
                                  Text(_w(_items[i]['gross_weight'])),
                                  Text(_w(_items[i]['stone_weight'])),
                                  Text(_w(_items[i]['net_weight'])),
                                  IconButton(
                                    tooltip: 'Remove',
                                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                                    onPressed: () => setState(() => _items.removeAt(i)),
                                  ),
                                ],
                            ],
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton(
                                onPressed: _confirm,
                                child: Text('Confirm (${_items.length} item(s))')),
                            if (_isOpening)
                              OutlinedButton(
                                  onPressed: _closeOpening,
                                  child: const Text('Close Opening Stock')),
                          ],
                        ),
                      ],
                    ),
                    ),
                  ),
      ),
    );
  }
}

/// Search + tick list of items that can still be stocked.
class _ItemPickerDialog extends StatefulWidget {
  const _ItemPickerDialog({required this.items, required this.weight});

  final List<Map<String, dynamic>> items;
  final String Function(dynamic) weight;

  @override
  State<_ItemPickerDialog> createState() => _ItemPickerDialogState();
}

class _ItemPickerDialogState extends State<_ItemPickerDialog> {
  final _selected = <int>{};
  String _query = '';

  List<Map<String, dynamic>> get _shown {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.items;
    return widget.items
        .where((i) => '${i['item_code']} ${i['item_name']} ${i['category']}'
            .toLowerCase()
            .contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return AlertDialog(
      title: const Text('Choose items'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search item code or name',
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(
                      () => _selected.addAll(shown.map((i) => i['id'] as int))),
                  child: const Text('Select all shown'),
                ),
                TextButton(
                  onPressed: () => setState(_selected.clear),
                  child: const Text('Clear'),
                ),
              ],
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('No matching items.'))
                  : ListView(
                      children: [
                        for (final i in shown)
                          CheckboxListTile(
                            value: _selected.contains(i['id']),
                            onChanged: (on) => setState(() {
                              if (on == true) {
                                _selected.add(i['id'] as int);
                              } else {
                                _selected.remove(i['id']);
                              }
                            }),
                            title: Text('${i['item_code']}  -  ${i['item_name']}'),
                            subtitle: Text(
                                '${i['category']} | Gross ${widget.weight(i['gross_weight'])} g | Stone ${widget.weight(i['stone_weight'])} g'),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(context, [
                    for (final i in widget.items)
                      if (_selected.contains(i['id'])) i,
                  ]),
          child: Text('Add ${_selected.length} item(s)'),
        ),
      ],
    );
  }
}
