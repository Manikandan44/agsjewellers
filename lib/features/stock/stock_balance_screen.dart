import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/utils/paged_table.dart';
import 'stock_inward_repository.dart';
import 'stock_inward_rules.dart';
import 'stock_repository.dart';

/// Stock Balance and Stock Ledger (Super Admin only), read-only.
class StockBalanceScreen extends StatefulWidget {
  const StockBalanceScreen({super.key});

  @override
  State<StockBalanceScreen> createState() => _StockBalanceScreenState();
}

class _StockBalanceScreenState extends State<StockBalanceScreen> {
  List<Map<String, dynamic>> _balances = [];
  List<Map<String, dynamic>> _ledger = [];
  bool _loading = true;
  final _search = TextEditingController();
  String _status = 'All'; // All / Available / Sold (Balance tab)
  String? _category;
  DateTime? _from;
  DateTime? _to;
  final _balScroll = ScrollController();
  final _ledScroll = ScrollController();

  @override
  void dispose() {
    _balScroll.dispose();
    _ledScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final b = await StockInwardRepository.getBalances();
    final l = await StockInwardRepository.getLedger();
    if (!mounted) return;
    setState(() {
      _balances = b;
      _ledger = l;
      _loading = false;
    });
  }

  List<String> get _categories => {
        for (final b in _balances) '${b['category']}',
      }.toList()
        ..sort();

  bool _inDates(dynamic ts) {
    if (_from == null && _to == null) return true;
    final d = DateTime.tryParse('${ts ?? ''}');
    if (d == null) return false;
    final day = DateTime(d.year, d.month, d.day);
    if (_from != null && day.isBefore(_from!)) return false;
    if (_to != null && day.isAfter(_to!)) return false;
    return true;
  }

  bool _matchesText(String code, String name) {
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty ||
        code.toLowerCase().contains(q) ||
        name.toLowerCase().contains(q);
  }

  List<Map<String, dynamic>> get _filteredBalances => [
        for (final r in _balances)
          if (_matchesText('${r['item_code']}', '${r['item_name']}') &&
              (_category == null || '${r['category']}' == _category) &&
              _inDates(r['updated_at']) &&
              (_status == 'All' ||
                  (_status == 'Available'
                      ? ((r['quantity'] as num?) ?? 0) > 0
                      : ((r['quantity'] as num?) ?? 0) <= 0)))
            r,
      ];

  List<Map<String, dynamic>> get _filteredLedger {
    final info = {for (final b in _balances) '${b['item_code']}': b};
    return [
      for (final r in _ledger)
        if (_matchesText('${r['item_code']}',
                '${info['${r['item_code']}']?['item_name'] ?? ''}') &&
            (_category == null ||
                '${info['${r['item_code']}']?['category']}' == _category) &&
            _inDates(r['created_at']))
          r,
    ];
  }

  Future<void> _pick(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _from : _to) ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1),
    );
    if (d == null) return;
    setState(() => from ? _from = d : _to = d);
  }

  String _ds(DateTime? d) => d == null
      ? ''
      : '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  Widget _filterBar() {
    final hasFilter = _search.text.isNotEmpty ||
        _category != null ||
        _from != null ||
        _to != null ||
        _status != 'All';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 260,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Search item name / code',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String?>(
              key: ValueKey('cat-$_category'),
              initialValue: _category,
              isDense: true,
              decoration: const InputDecoration(
                  isDense: true, border: OutlineInputBorder(), labelText: 'Category'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('All categories')),
                for (final c in _categories) DropdownMenuItem<String?>(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _category = v),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _pick(true),
            icon: const Icon(Icons.event, size: 18),
            label: Text(_from == null ? 'From date' : 'From ${_ds(_from)}'),
          ),
          OutlinedButton.icon(
            onPressed: () => _pick(false),
            icon: const Icon(Icons.event, size: 18),
            label: Text(_to == null ? 'To date' : 'To ${_ds(_to)}'),
          ),
          if (hasFilter)
            TextButton.icon(
              onPressed: () => setState(() {
                _search.clear();
                _category = null;
                _from = null;
                _to = null;
                _status = 'All';
              }),
              icon: const Icon(Icons.clear),
              label: const Text('Clear'),
            ),
        ],
      ),
    );
  }

  String _w(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);

  @override
  Widget build(BuildContext context) {
    return RoleGuard(
      permission: AppPermission.stockManagement,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Stock Balance & Ledger'),
            bottom: const TabBar(tabs: [Tab(text: 'Balance'), Tab(text: 'Ledger')]), actions: const [DashboardButton()]),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  _filterBar(),
                  Expanded(
                      child: TabBarView(
                          children: [_balanceList(), _ledgerList()])),
                ]),
        ),
      ),
    );
  }

  Widget _balanceList() {
    if (_balances.isEmpty) {
      return const Center(child: Text('No stock yet. Add a purchase first.'));
    }
    final rows = _filteredBalances;
    return Scrollbar(
      controller: _balScroll,
      thumbVisibility: true,
      child: ListView(
        controller: _balScroll,
        padding: const EdgeInsets.all(12),
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final st in const ['All', 'Available', 'Sold'])
                ChoiceChip(
                  label: Text(st),
                  selected: _status == st,
                  onSelected: (_) => setState(() => _status = st),
                ),
              Text('${rows.length} item(s)'),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No items match the filters.')),
            )
          else
          PagedTable(
            key: ValueKey('$_status|$_category|${_search.text}|$_from|$_to'),
            columns: const [
              PagedColumn('Item Code', flex: 2),
              PagedColumn('Item Name', flex: 3),
              PagedColumn('Category', flex: 2),
              PagedColumn('Purity', flex: 2),
              PagedColumn('Qty'),
              PagedColumn('Gross (g)', flex: 2),
              PagedColumn('Stone (g)', flex: 2),
              PagedColumn('Status', flex: 2),
              PagedColumn('Net (g)', flex: 2),
            ],
            rows: [
              for (final r in rows)
                [
                  Text('${r['item_code']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${r['item_name']}'),
                  Text('${r['category']}'),
                  Text(StockRepository.purityLabel('${r['purity']}')),
                  Text('${r['quantity']}'),
                  Text(_w(r['gross_weight'])),
                  Text(_w(r['stone_weight'])),
                  Text(((r['quantity'] as num?) ?? 0) > 0 ? 'Available' : 'Sold',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: ((r['quantity'] as num?) ?? 0) > 0
                              ? Colors.green.shade700
                              : Colors.red.shade700)),
                  Text(_w(r['net_weight'])),
                ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _ledgerList() {
    if (_ledger.isEmpty) return const Center(child: Text('No ledger entries yet.'));
    final rows = _filteredLedger;
    if (rows.isEmpty) return const Center(child: Text('No ledger entries match the filters.'));
    return Scrollbar(
      controller: _ledScroll,
      thumbVisibility: true,
      child: ListView(
        controller: _ledScroll,
        padding: const EdgeInsets.all(12),
        children: [
          PagedTable(
            key: ValueKey('L|$_category|${_search.text}|$_from|$_to'),
            minWidth: 1100,
            columns: const [
              PagedColumn('Date', flex: 3),
              PagedColumn('Item Code', flex: 2),
              PagedColumn('Type', flex: 3),
              PagedColumn('In'),
              PagedColumn('Out'),
              PagedColumn('Bal Qty'),
              PagedColumn('Bal Net (g)', flex: 2),
              PagedColumn('Remarks', flex: 3),
              PagedColumn('By', flex: 2),
            ],
            rows: [
              for (final r in rows)
                [
                  Text(StockRepository.formatTime(r['created_at'])),
                  Text('${r['item_code']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${r['txn_type']} (${StockInwardRules.sourceLabel('${r['ref_type']}')})'),
                  Text('${(r['qty_in'] as num?)?.toInt() ?? 0}'),
                  Text('${(r['qty_out'] as num?)?.toInt() ?? 0}'),
                  Text('${r['balance_qty']}'),
                  Text(_w(r['balance_net_weight'])),
                  Text('${r['remarks'] ?? ''}'),
                  Text('${r['created_by_name'] ?? '-'}'),
                ],
            ],
          ),
        ],
      ),
    );
  }
}
