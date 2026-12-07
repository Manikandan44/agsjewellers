import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/paged_table.dart';
import 'stock_inward_rules.dart';
import 'stock_report_repository.dart';
import 'stock_repository.dart';

enum _Report {
  period('Stock Summary (Opening + Inward - Outward = Closing)', true),
  summary('Current Stock Summary', false),
  category('Category-wise Stock', false),
  purity('Purity-wise Stock', false),
  purchases('Purchase Report', true),
  inward('Stock Inward Report (all sources)', true),
  outward('Outward / Sales Report', true),
  ledger('Stock Ledger Report', true);

  const _Report(this.label, this.usesDates);
  final String label;
  final bool usesDates;
}

/// Stock Reports (Super Admin only) with date range and totals.
class StockReportsScreen extends StatefulWidget {
  const StockReportsScreen({super.key});

  @override
  State<StockReportsScreen> createState() => _StockReportsScreenState();
}

class _StockReportsScreenState extends State<StockReportsScreen> {
  _Report _report = _Report.period;
  final _search = TextEditingController();
  String? _cat;
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _mismatch = [];
  bool _loading = true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    List<Map<String, dynamic>> rows;
    switch (_report) {
      case _Report.period:
        rows = await StockReportRepository.periodSummary(_from, _to);
      case _Report.summary:
        rows = await StockReportRepository.currentStock();
      case _Report.category:
        rows = await StockReportRepository.byCategory();
      case _Report.purity:
        rows = await StockReportRepository.byPurity();
      case _Report.purchases:
        rows = await StockReportRepository.purchases(_from, _to);
      case _Report.inward:
        rows = await StockReportRepository.inward(_from, _to);
      case _Report.outward:
        rows = await StockReportRepository.outwards(_from, _to);
      case _Report.ledger:
        rows = await StockReportRepository.ledger(_from, _to);
    }
    final mismatch = await StockReportRepository.reconcile();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _mismatch = mismatch;
      _loading = false;
    });
  }

  Future<void> _pick(bool from) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? _from : _to,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() => from ? _from = picked : _to = picked);
    _load();
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
  num _n(dynamic v) => (v as num?) ?? 0;
  String _w(dynamic v) => _n(v).toDouble().toStringAsFixed(3);
  num _sum(String key) => _rows.fold<num>(0, (a, r) => a + _n(r[key]));

  /// Totals line: quantity and weights, using the report's own columns.
  String get _totals {
    switch (_report) {
      case _Report.ledger:
        return 'Qty in ${_sum('qty_in')} | Qty out ${_sum('qty_out')} | '
            'Net in ${_sum('net_weight_in').toDouble().toStringAsFixed(3)} g | '
            'Net out ${_sum('net_weight_out').toDouble().toStringAsFixed(3)} g';
      default:
        return 'Qty ${_sum('quantity')} | Gross ${_sum('gross_weight').toDouble().toStringAsFixed(3)} g | '
            'Stone ${_sum('stone_weight').toDouble().toStringAsFixed(3)} g | '
            'Net ${_sum('net_weight').toDouble().toStringAsFixed(3)} g';
    }
  }

  (String, String) _line(Map<String, dynamic> r) {
    switch (_report) {
      case _Report.period:
        return ('', '');
      case _Report.summary:
        return (
          '${r['item_code']}  -  ${r['item_name']}',
          '${r['category']} | ${StockRepository.purityLabel('${r['purity']}')} | Qty ${r['quantity']} | '
              'Gross ${_w(r['gross_weight'])} | Stone ${_w(r['stone_weight'])} | Net ${_w(r['net_weight'])}'
        );
      case _Report.category:
      case _Report.purity:
        return (
          '${r['label']}',
          '${r['items']} item(s) | Qty ${r['quantity']} | Gross ${_w(r['gross_weight'])} | '
              'Stone ${_w(r['stone_weight'])} | Net ${_w(r['net_weight'])}'
        );
      case _Report.purchases:
        return (
          '${r['purchase_date']} | ${r['item_code']} | ${r['supplier_name']}',
          'Invoice ${r['supplier_invoice_no']} | ${r['source']}${'${r['ref_no']}'.isEmpty ? '' : ' ${r['ref_no']}'} | Qty ${r['quantity']} | Gross ${_w(r['gross_weight'])} | '
              'Stone ${_w(r['stone_weight'])} | Net ${_w(r['net_weight'])}'
        );
      case _Report.inward:
        return (
          '${StockRepository.formatTime(r['created_at'])} | ${r['item_code']} | ${StockInwardRules.sourceLabel('${r['ref_type']}')}',
          'Qty ${r['quantity']} | Gross ${_w(r['gross_weight'])} | Stone ${_w(r['stone_weight'])} | Net ${_w(r['net_weight'])}\n${r['remarks'] ?? ''}'
        );
      case _Report.outward:
        return (
          '${r['outward_date']} | ${r['item_code']} | Ref ${r['reference_no']}',
          '${r['reason']} | Qty ${r['quantity']} | Gross ${_w(r['gross_weight'])} | '
              'Stone ${_w(r['stone_weight'])} | Net ${_w(r['net_weight'])}'
        );
      case _Report.ledger:
        return (
          '${StockRepository.formatTime(r['created_at'])} | ${r['item_code']} | ${r['txn_type']} (${StockInwardRules.sourceLabel('${r['ref_type']}')})',
          'In ${r['qty_in']} / Out ${r['qty_out']} | Net in ${_w(r['net_weight_in'])} / out ${_w(r['net_weight_out'])} | '
              'Balance ${r['balance_qty']} pcs, ${_w(r['balance_net_weight'])} g'
        );
    }
  }

  num _closeQty(Map<String, dynamic> r) => _n(r['open_qty']) + _n(r['in_qty']) - _n(r['out_qty']);
  num _closeNet(Map<String, dynamic> r) => _n(r['open_net']) + _n(r['in_net']) - _n(r['out_net']);

  Widget _card(String title, num qty, num grams, Color color) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('$qty pcs',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                Text('${grams.toDouble().toStringAsFixed(3)} g'),
              ],
            ),
          ),
        ),
      );

  Widget _periodView() {
    final q = _search.text.trim().toLowerCase();
    final cats = {for (final r in _rows) '${r['category']}'}.toList()..sort();
    final rows = [
      for (final r in _rows)
        if ((q.isEmpty ||
                '${r['item_name']}'.toLowerCase().contains(q) ||
                '${r['item_code']}'.toLowerCase().contains(q)) &&
            (_cat == null || '${r['category']}' == _cat))
          r,
    ];
    num s(num Function(Map<String, dynamic>) f) => rows.fold<num>(0, (a, r) => a + f(r));
    final oq = s((r) => _n(r['open_qty'])), on = s((r) => _n(r['open_net']));
    final iq = s((r) => _n(r['in_qty'])), inn = s((r) => _n(r['in_net']));
    final xq = s((r) => _n(r['out_qty'])), xn = s((r) => _n(r['out_net']));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('AGS Jewellers - Stock Report  (${_date(_from)} to ${_date(_to)})',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        Row(children: [
          _card('Opening Stock', oq, on, Colors.blueGrey),
          _card('Stock Inward', iq, inn, Colors.green.shade700),
          _card('Stock Outward', xq, xn, Colors.red.shade700),
          _card('Closing Stock', oq + iq - xq, on + inn - xn, AppTheme.primary),
        ]),
        Wrap(spacing: 10, runSpacing: 10, children: [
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
            width: 180,
            child: DropdownButtonFormField<String?>(
              key: ValueKey('cat-$_cat'),
              initialValue: _cat,
              isDense: true,
              decoration: const InputDecoration(
                  isDense: true, border: OutlineInputBorder(), labelText: 'Category'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('All categories')),
                for (final c in cats) DropdownMenuItem<String?>(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _cat = v),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No records.')))
        else
          PagedTable(
            key: ValueKey('P|$_cat|${_search.text}|$_from|$_to'),
            minWidth: 1100,
            columns: const [
              PagedColumn('Item Name', flex: 3),
              PagedColumn('Category', flex: 2),
              PagedColumn('Open Qty'),
              PagedColumn('In Qty'),
              PagedColumn('Out Qty'),
              PagedColumn('Close Qty'),
              PagedColumn('Open (g)', flex: 2),
              PagedColumn('In (g)', flex: 2),
              PagedColumn('Out (g)', flex: 2),
              PagedColumn('Close (g)', flex: 2),
            ],
            rows: [
              for (final r in rows)
                [
                  Text('${r['item_code']}  ${r['item_name']}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${r['category']}'),
                  Text('${_n(r['open_qty'])}'),
                  Text('${_n(r['in_qty'])}'),
                  Text('${_n(r['out_qty'])}'),
                  Text('${_closeQty(r)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(_w(r['open_net'])),
                  Text(_w(r['in_net'])),
                  Text(_w(r['out_net'])),
                  Text(_closeNet(r).toDouble().toStringAsFixed(3),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ],
            ],
          ),
        const SizedBox(height: 8),
        const Text(
            'Closing Stock = stock at the To date. Use "Current Stock Summary" for today\'s balance. '
            'Quantity (pieces) and net weight (grams) are shown separately.',
            style: TextStyle(fontSize: 12)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return RoleGuard(
      permission: AppPermission.stockReports,
      child: Scaffold(
        appBar: AppBar(title: const Text('Stock Reports'), actions: const [DashboardButton()]),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: DropdownButtonFormField<_Report>(
                initialValue: _report,
                decoration: const InputDecoration(labelText: 'Report'),
                items: [
                  for (final r in _Report.values)
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _report = v);
                  _load();
                },
              ),
            ),
            if (_report.usesDates)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pick(true),
                        icon: const Icon(Icons.date_range),
                        label: Text('From ${_date(_from)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pick(false),
                        icon: const Icon(Icons.date_range),
                        label: Text('To ${_date(_to)}'),
                      ),
                    ),
                  ],
                ),
              ),
            if (_mismatch.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(10),
                color: Colors.red.shade50,
                child: Text(
                  'Balance and ledger do NOT match for: '
                  '${_mismatch.map((m) => m['item_code']).join(', ')}',
                  style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700),
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _report == _Report.period
                      ? _periodView()
                  : _rows.isEmpty
                      ? const Center(child: Text('No records.'))
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: _rows.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final (title, sub) = _line(_rows[i]);
                            return Card(
                              child: ListTile(
                                title: Text(title,
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(sub),
                              ),
                            );
                          },
                        ),
            ),
            if (!_loading && _rows.isNotEmpty && _report != _Report.period)
              Container(
                width: double.infinity,
                color: AppTheme.primary,
                padding: const EdgeInsets.all(12),
                child: Text('Total: $_totals',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w800)),
              ),
          ],
        ),
      ),
    );
  }
}
