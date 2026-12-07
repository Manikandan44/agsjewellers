import 'package:flutter/material.dart';
import '../../core/utils/dashboard_button.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import 'category_screen.dart';
import 'stock_repository.dart';
import 'tag_preview_screen.dart';

/// Item Master list: add items (code is automatic), preview and reprint tags.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key, this.initialSearch = ''});

  /// Text to put in the search box when the screen opens.
  final String initialSearch;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String _query = '';
  late final TextEditingController _searchCtrl = TextEditingController(text: widget.initialSearch);

  @override
  void initState() {
    super.initState();
    _query = widget.initialSearch;
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await StockRepository.getItems();
    if (!mounted) return;
    setState(() {
      _items = rows;
      _loading = false;
    });
  }

  void _openTag(Map<String, dynamic> item) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TagPreviewScreen(items: [item])),
    );
  }

  Future<void> _addItem() async {
    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _AddItemDialog(),
    );
    if (created == null) return;
    await _load();
    if (!mounted) return;
    final printTag = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Colors.green, size: 52),
        title: const Text('Item Saved'),
        content: Text(
          '${created['item_code']} has been added to stock.\n'
          'You can print its tag now or later from the list.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('OK')),
          FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print Tag')),
        ],
      ),
    );
    if (printTag == true && mounted) {
      final row = _items.firstWhere(
          (i) => '${i['item_code']}' == '${created['item_code']}',
          orElse: () => created);
      _openTag(row);
    }
  }

  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text(
            'Delete ${item['item_code']} - ${item['item_name']}? This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await StockRepository.deleteItem(item['id'] as int);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Item ${item['item_code']} deleted.')),
      );
    } on ArgumentError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${e.message}')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete the item.')));
    }
  }

  Future<void> _editItem(Map<String, dynamic> item) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditItemDialog(item: item),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _items
        : _items
            .where((i) =>
                '${i['item_code']}'.toLowerCase().contains(q) ||
                '${i['item_name']}'.toLowerCase().contains(q))
            .toList();

    return RoleGuard(
      permission: AppPermission.stock,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stock & Tags'),
          actions: [
            const DashboardButton(),
            // Categories are managed by the owner (Super Admin) only.
            if (AuthSession.can(AppPermission.stockManagement))
              IconButton(
                tooltip: 'Categories',
                icon: const Icon(Icons.category_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CategoryScreen()),
                ),
              ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _addItem,
          icon: const Icon(Icons.add),
          label: const Text('Add Item'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search item code or name',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                      ? const Center(child: Text('No items yet. Tap "Add Item".'))
                      : _itemTable(shown),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemTable(List<Map<String, dynamic>> rows) {
    String w(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);
    final owner = AuthSession.can(AppPermission.stockManagement);
    const head = TextStyle(
        fontWeight: FontWeight.w700, color: AppTheme.primary);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, box) {
              // Spread the columns so the table covers the full width.
              final spacing = ((box.maxWidth - 1000) / 9).clamp(24.0, 400.0);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: DataTable(
              columnSpacing: spacing,
              showCheckboxColumn: false,
              headingRowColor:
                  WidgetStatePropertyAll(Colors.brown.withValues(alpha: 0.08)),
              columns: [
                for (final t in [
                  'Item Code',
                  'Item Name',
                  'Category',
                  'Purity',
                  'Gross (g)',
                  'Stone (g)',
                  'Net (g)',
                  'Status',
                  'Action'
                ])
                  DataColumn(label: Text(t, style: head)),
              ],
              rows: [
                for (final item in rows)
                  DataRow(
                    onSelectChanged: (_) => _openTag(item),
                    cells: [
                      DataCell(Text('${item['item_code']}',
                          style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(Text('${item['item_name']}')),
                      DataCell(Text('${item['category']}')),
                      DataCell(Text(
                          StockRepository.purityLabel('${item['purity']}'))),
                      DataCell(Text(w(item['gross_weight']))),
                      DataCell(Text(w(item['stone_weight']))),
                      DataCell(Text(w(item['net_weight']))),
                      DataCell(Text('${item['status'] ?? 'ACTIVE'}')),
                      DataCell(Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Print / Reprint tag',
                            icon: const Icon(Icons.print_outlined,
                                color: AppTheme.primary),
                            onPressed: () => _openTag(item),
                          ),
                          if (owner) ...[
                            IconButton(
                              tooltip: 'Edit item',
                              icon: const Icon(Icons.edit_outlined,
                                  color: AppTheme.primary),
                              onPressed: () => _editItem(item),
                            ),
                            IconButton(
                              tooltip: 'Delete item',
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red),
                              onPressed: () => _deleteItem(item),
                            ),
                          ],
                        ],
                      )),
                    ],
                  ),
              ],
            ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AddItemDialog extends StatefulWidget {
  const _AddItemDialog();

  @override
  State<_AddItemDialog> createState() => _AddItemDialogState();
}

class _AddItemDialogState extends State<_AddItemDialog> {
  final _name = TextEditingController();
  final _supplier = TextEditingController();
  final _gross = TextEditingController();
  final _stone = TextEditingController(text: '0');
  List<ItemCategory> _categories = ItemCategory.all;
  String _categoryName = ItemCategory.chain.name;
  String _purity = '22K / 916';
  String? _error;
  bool _saving = false;

  double get _grossValue => double.tryParse(_gross.text.trim()) ?? 0;
  double get _stoneValue => double.tryParse(_stone.text.trim()) ?? 0;
  double get _net => _grossValue - _stoneValue;

  @override
  void initState() {
    super.initState();
    StockRepository.getCategories().then((c) {
      if (mounted && c.isNotEmpty) {
        setState(() {
          _categories = c;
          if (!c.any((x) => x.name == _categoryName)) _categoryName = c.first.name;
        });
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _supplier.dispose();
    _gross.dispose();
    _stone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final item = await StockRepository.createItem(
        category: _categories.firstWhere((c) => c.name == _categoryName),
        name: _name.text,
        supplierName: _supplier.text,
        purity: _purity,
        grossWeight: _grossValue,
        stoneWeight: _stoneValue,
      );
      if (mounted) Navigator.pop(context, item);
    } on ArgumentError catch (e) {
      setState(() {
        _error = '${e.message}';
        _saving = false;
      });
    } catch (_) {
      setState(() {
        _error = 'Could not save the item.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Item'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Item Code is created automatically.',
                    style: TextStyle(color: AppTheme.secondaryText)),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _categoryName,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in _categories)
                    DropdownMenuItem(
                        value: c.name, child: Text('${c.name}  (AGSG${c.letter})')),
                ],
                onChanged: (v) => setState(() => _categoryName = v ?? _categoryName),
              ),
              const SizedBox(height: 10),
              // Plain typing box, like Supplier Name (no dropdown / search list).
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Item Name * (e.g. Gold Chain)',
                  prefixIcon: Icon(Icons.diamond_outlined),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _supplier,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Supplier Name (optional)',
                  prefixIcon: Icon(Icons.local_shipping_outlined),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _purity,
                decoration: const InputDecoration(labelText: 'Purity'),
                items: [
                  for (final p in StockRepository.purities)
                    DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (v) => setState(() => _purity = v ?? _purity),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _gross,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Gross Weight (g)'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _stone,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Stone Weight (g)'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Net Weight: ${(_net < 0 ? 0 : _net).toStringAsFixed(3)} g (automatic)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save Item'),
        ),
      ],
    );
  }
}


/// Super Admin only. Item code, category and barcode cannot be changed.
class _EditItemDialog extends StatefulWidget {
  const _EditItemDialog({required this.item});

  final Map<String, dynamic> item;

  @override
  State<_EditItemDialog> createState() => _EditItemDialogState();
}

class _EditItemDialogState extends State<_EditItemDialog> {
  late final TextEditingController _name =
      TextEditingController(text: '${widget.item['item_name']}');
  late final TextEditingController _supplier =
      TextEditingController(text: '${widget.item['supplier_name'] ?? ''}');
  late final TextEditingController _gross = TextEditingController(
      text: ((widget.item['gross_weight'] as num?) ?? 0).toString());
  late final TextEditingController _stone = TextEditingController(
      text: ((widget.item['stone_weight'] as num?) ?? 0).toString());
  late String _purity = StockRepository.purityLabel('${widget.item['purity']}');
  late String _status =
      '${widget.item['status']}' == 'INACTIVE' ? 'INACTIVE' : 'ACTIVE';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _supplier.dispose();
    _gross.dispose();
    _stone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await StockRepository.updateItem(
        id: widget.item['id'] as int,
        name: _name.text,
        purity: _purity,
        grossWeight: double.tryParse(_gross.text.trim()) ?? 0,
        stoneWeight: double.tryParse(_stone.text.trim()) ?? 0,
        status: _status,
        supplierName: _supplier.text,
      );
      if (mounted) Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      setState(() {
        _error = '${e.message}';
        _saving = false;
      });
    } catch (_) {
      setState(() {
        _error = 'Could not save the changes.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit ${widget.item['item_code']}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Item Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _supplier,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Supplier Name (optional)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: StockRepository.purities.contains(_purity)
                    ? _purity
                    : null,
                decoration: const InputDecoration(labelText: 'Purity'),
                items: [
                  for (final p in StockRepository.purities)
                    DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (v) => setState(() => _purity = v ?? _purity),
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
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Item Status'),
                items: const [
                  DropdownMenuItem(value: 'ACTIVE', child: Text('ACTIVE')),
                  DropdownMenuItem(value: 'INACTIVE', child: Text('INACTIVE')),
                ],
                onChanged: (v) => setState(() => _status = v ?? _status),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
