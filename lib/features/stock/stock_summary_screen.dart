import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dashboard_button.dart';
import '../../core/utils/paged_table.dart';
import 'stock_report_repository.dart';

/// Stock Summary: Opening + Inward - Outward = Closing, category-wise or
/// item-wise, for a chosen date range. Quantity (pieces) and net weight (grams)
/// are kept separate.
class StockSummaryScreen extends StatefulWidget {
  const StockSummaryScreen({super.key});

  @override
  State<StockSummaryScreen> createState() => _StockSummaryScreenState();
}

class _StockSummaryScreenState extends State<StockSummaryScreen> {
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _byCategory = true;
  String? _cat;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await StockReportRepository.periodSummary(_from, _to);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _pick(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: from ? _from : _to,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1),
    );
    if (d == null) return;
    setState(() => from ? _from = d : _to = d);
    _load();
  }

  void _quick(DateTime from, DateTime to) {
    setState(() {
      _from = from;
      _to = to;
    });
    _load();
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
  num _n(dynamic v) => (v as num?) ?? 0;
  String _g(num v) => v.toDouble().toStringAsFixed(3);

  List<Map<String, dynamic>> get _filtered {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final r in _rows)
        if ((q.isEmpty ||
                '${r['item_name']}'.toLowerCase().contains(q) ||
                '${r['item_code']}'.toLowerCase().contains(q)) &&
            (_cat == null || '${r['category']}' == _cat))
          r,
    ];
  }

  /// One row per category (sums of the item rows).
  List<Map<String, dynamic>> _grouped(List<Map<String, dynamic>> rows) {
    final map = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      final k = '${r['category']}';
      final m = map.putIfAbsent(k, () => {
            'label': k,
            'items': 0,
            'open_qty': 0,
            'open_net': 0.0,
            'in_qty': 0,
            'in_net': 0.0,
            'out_qty': 0,
            'out_net': 0.0,
          });
      m['items'] = (m['items'] as int) + 1;
      for (final c in const ['open_qty', 'in_qty', 'out_qty']) {
        m[c] = (m[c] as num) + _n(r[c]);
      }
      for (final c in const ['open_net', 'in_net', 'out_net']) {
        m[c] = (m[c] as num) + _n(r[c]);
      }
    }
    return map.values.toList()
      ..sort((a, b) => '${a['label']}'.compareTo('${b['label']}'));
  }

  num _closeQty(Map<String, dynamic> r) =>
      _n(r['open_qty']) + _n(r['in_qty']) - _n(r['out_qty']);
  num _closeNet(Map<String, dynamic> r) =>
      _n(r['open_net']) + _n(r['in_net']) - _n(r['out_net']);

  Widget _card(String title, num qty, num grams, Color bg, Color fg) => SizedBox(
        width: 200,
        child: Card(
          color: bg,
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('$qty pcs',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                Text('${_g(grams)} g'),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final cats = {for (final r in _rows) '${r['category']}'}.toList()..sort();
    num s(num Function(Map<String, dynamic>) f) =>
        rows.fold<num>(0, (a, r) => a + f(r));
    final oq = s((r) => _n(r['open_qty'])), on = s((r) => _n(r['open_net']));
    final iq = s((r) => _n(r['in_qty'])), inn = s((r) => _n(r['in_net']));
    final xq = s((r) => _n(r['out_qty'])), xn = s((r) => _n(r['out_net']));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final shown = _byCategory ? _grouped(rows) : rows;

    return RoleGuard(
      permission: AppPermission.stockManagement,
      child: Scaffold(
        appBar: AppBar(title: const Text('Stock Summary'), actions: const [DashboardButton()]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: true, label: Text('Category-wise')),
                          ButtonSegment(value: false, label: Text('Item-wise')),
                        ],
                        selected: {_byCategory},
                        onSelectionChanged: (v) => setState(() => _byCategory = v.first),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _pick(true),
                        icon: const Icon(Icons.event, size: 18),
                        label: Text('From ${_date(_from)}'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _pick(false),
                        icon: const Icon(Icons.event, size: 18),
                        label: Text('To ${_date(_to)}'),
                      ),
                      ActionChip(label: const Text('Today'), onPressed: () => _quick(today, today)),
                      ActionChip(
                          label: const Text('This month'),
                          onPressed: () => _quick(DateTime(now.year, now.month, 1), today)),
                      ActionChip(
                          label: const Text('This year'),
                          onPressed: () => _quick(DateTime(now.year, 1, 1), today)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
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
                              border: OutlineInputBorder()),
                        ),
                      ),
                      SizedBox(
                        width: 190,
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey('cat-$_cat'),
                          initialValue: _cat,
                          isDense: true,
                          decoration: const InputDecoration(
                              isDense: true,
                              border: OutlineInputBorder(),
                              labelText: 'Category'),
                          items: [
                            const DropdownMenuItem<String?>(
                                value: null, child: Text('All categories')),
                            for (final c in cats)
                              DropdownMenuItem<String?>(value: c, child: Text(c)),
                          ],
                          onChanged: (v) => setState(() => _cat = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('AGS Jewellers - Stock Summary  (${_date(_from)} to ${_date(_to)})',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    _card('Opening Stock', oq, on, const Color(0xFFE8F0FA), Colors.blueGrey),
                    _card('Stock Inward', iq, inn, const Color(0xFFE5F3EA), Colors.green.shade800),
                    _card('Stock Outward', xq, xn, const Color(0xFFF8EDE4), Colors.red.shade800),
                    _card('Closing Stock', oq + iq - xq, on + inn - xn,
                        const Color(0xFFFFF3D6), AppTheme.primary),
                  ]),
                  const SizedBox(height: 12),
                  Text(_byCategory ? 'Category-wise Stock' : 'Item-wise Stock',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 6),
                  if (shown.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('No stock records for these filters.')))
                  else
                    PagedTable(
                      key: ValueKey('$_byCategory|$_cat|${_search.text}|$_from|$_to'),
                      minWidth: 1100,
                      columns: [
                        PagedColumn(_byCategory ? 'Category' : 'Item Name', flex: 3),
                        PagedColumn(_byCategory ? 'Items' : 'Category', flex: 2),
                        const PagedColumn('Open Qty'),
                        const PagedColumn('In Qty'),
                        const PagedColumn('Out Qty'),
                        const PagedColumn('Close Qty'),
                        const PagedColumn('Open (g)', flex: 2),
                        const PagedColumn('In (g)', flex: 2),
                        const PagedColumn('Out (g)', flex: 2),
                        const PagedColumn('Close (g)', flex: 2),
                      ],
                      rows: [
                        for (final r in shown)
                          [
                            Text(
                                _byCategory
                                    ? '${r['label']}'
                                    : '${r['item_code']}  ${r['item_name']}',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(_byCategory ? '${r['items']}' : '${r['category']}'),
                            Text('${_n(r['open_qty'])}'),
                            Text('${_n(r['in_qty'])}'),
                            Text('${_n(r['out_qty'])}'),
                            Text('${_closeQty(r)}',
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(_g(_n(r['open_net']))),
                            Text(_g(_n(r['in_net']))),
                            Text(_g(_n(r['out_net']))),
                            Text(_g(_closeNet(r)),
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                          ],
                      ],
                    ),
                  const SizedBox(height: 8),
                  const Text(
                      'Opening = stock before the From date. Closing = stock at the To date. '
                      'Quantity is in pieces, weight is net grams.',
                      style: TextStyle(fontSize: 12)),
                ],
              ),
      ),
    );
  }
}
