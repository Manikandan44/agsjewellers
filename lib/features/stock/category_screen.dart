import 'package:flutter/material.dart';
import '../../core/utils/dashboard_button.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import 'stock_repository.dart';

/// Super Admin: see the item categories and add new ones. A new category
/// gets its own Item Code series, e.g. letter P -> AGSGP-0001.
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  List<ItemCategory> _categories = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await StockRepository.getCategories();
    if (!mounted) return;
    setState(() {
      _categories = rows;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => const _AddCategoryDialog(),
    );
    if (added == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return RoleGuard(
      permission: AppPermission.stockManagement,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Item Categories'),
          actions: const [DashboardButton()],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.add),
          label: const Text('Add Category'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                itemCount: _categories.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final c = _categories[i];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.category_outlined,
                          color: AppTheme.primary),
                      title: Text(c.name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('Code series: ${c.codeFor(1)}, ${c.codeFor(2)} ...'),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _AddCategoryDialog extends StatefulWidget {
  const _AddCategoryDialog();

  @override
  State<_AddCategoryDialog> createState() => _AddCategoryDialogState();
}

class _AddCategoryDialogState extends State<_AddCategoryDialog> {
  final _name = TextEditingController();
  final _letter = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _letter.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await StockRepository.addCategory(_name.text, _letter.text);
      if (mounted) Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      setState(() => _error = '${e.message}');
    } catch (_) {
      setState(() => _error = 'Could not save the category.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final letter = _letter.text.trim().toUpperCase();
    return AlertDialog(
      title: const Text('Add Category'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Category Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _letter,
              maxLength: 2,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                  labelText: 'Code Letter (1-2 letters)', counterText: ''),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Item codes will look like: AGSG${letter.isEmpty ? '?' : letter}-0001',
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
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
