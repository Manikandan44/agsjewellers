import '../../core/utils/dashboard_button.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/auth/role_guard.dart';
import '../../core/storage/ags_local_storage.dart';
import '../../core/theme/app_theme.dart';
import '../billing/bill_utils.dart';
import 'report_transfer.dart';

/// Bills (sales) and Estimation reports for a day, a week or a month, split
/// into GST and Non-GST. Super Admin only. Shown on screen, nothing to print.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

enum _Period { daily, weekly, monthly }

class _Stat {
  final String label;
  final int count;
  final double amount;

  const _Stat(this.label, this.count, this.amount);
}

class _ReportsScreenState extends State<ReportsScreen> {
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  _Period _period = _Period.daily;
  // Any date inside the day / week / month being shown.
  DateTime _anchor = _dateOnly(DateTime.now());
  List<Map<String, dynamic>> _bills = [];
  List<Map<String, dynamic>> _estimations = [];
  bool _loading = true;
  String? _error;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ------------------------------------------------------------- date range

  ({DateTime start, DateTime end}) _rangeFor(DateTime anchor) {
    switch (_period) {
      case _Period.daily:
        return (start: anchor, end: anchor);
      case _Period.weekly:
        final start = _dateOnly(anchor.subtract(Duration(days: anchor.weekday - 1)));
        return (start: start, end: _dateOnly(start.add(const Duration(days: 6))));
      case _Period.monthly:
        return (
          start: DateTime(anchor.year, anchor.month, 1),
          end: DateTime(anchor.year, anchor.month + 1, 0),
        );
    }
  }

  DateTime _step(DateTime anchor, int direction) {
    switch (_period) {
      case _Period.daily:
        return _dateOnly(anchor.add(Duration(days: direction)));
      case _Period.weekly:
        return _dateOnly(anchor.add(Duration(days: 7 * direction)));
      case _Period.monthly:
        return DateTime(anchor.year, anchor.month + direction, 1);
    }
  }

  DateTime get _today => _dateOnly(DateTime.now());

  bool get _canGoNext => !_rangeFor(_step(_anchor, 1)).start.isAfter(_today);

  bool get _containsToday {
    final range = _rangeFor(_anchor);
    return !_today.isBefore(range.start) && !_today.isAfter(range.end);
  }

  String _short(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]}';

  String get _rangeLabel {
    final range = _rangeFor(_anchor);
    switch (_period) {
      case _Period.daily:
        return '${_weekdays[range.start.weekday - 1]}, ${_short(range.start)} ${range.start.year}';
      case _Period.weekly:
        return '${_short(range.start)} - ${_short(range.end)} ${range.end.year}';
      case _Period.monthly:
        return '${_monthNames[range.start.month - 1]} ${range.start.year}';
    }
  }

  String get _currentTag {
    switch (_period) {
      case _Period.daily:
        return 'Today';
      case _Period.weekly:
        return 'This week';
      case _Period.monthly:
        return 'This month';
    }
  }

  // ------------------------------------------------------------------- data

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final range = _rangeFor(_anchor);
      final bills = await AgsLocalStorage.getBillsBetween(range.start, range.end);
      final estimations =
          await AgsLocalStorage.getEstimationsBetween(range.start, range.end);
      if (!mounted) return;
      setState(() {
        _bills = bills;
        _estimations = estimations;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      debugPrint('REPORT LOAD ERROR: $e');
      if (!mounted) return;
      setState(() {
        _error = 'Report could not be loaded: $e';
        _loading = false;
      });
    }
  }

  void _shift(int direction) {
    if (direction > 0 && !_canGoNext) return;
    setState(() => _anchor = _step(_anchor, direction));
    _load();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _anchor,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() => _anchor = _dateOnly(picked));
    await _load();
  }

  double _num(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toDouble() ?? 0;

  double _sum(Iterable<Map<String, dynamic>> rows, String key) =>
      rows.fold(0.0, (total, row) => total + _num(row, key));

  String _rupees(num value) => '₹${formatIndian(value)}';

  // ------------------------------------------------------ export / import

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export(String kind) async {
    final range = _rangeFor(_anchor);
    try {
      if (kind == 'csv') {
        await ReportTransfer.exportCsv(range.start, range.end);
      } else {
        await ReportTransfer.exportJson(range.start, range.end);
      }
      _toast('Exported: $_rangeLabel');
    } catch (e) {
      _toast('Export failed: $e');
    }
  }

  Future<void> _import() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true, // needed on Chrome / Android
      );
      final bytes = picked?.files.single.bytes;
      if (bytes == null) return;

      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import report data?'),
          content: Text(
            'File: ${picked!.files.single.name}\n\n'
            'Only new estimations and bills are added. Nothing that already '
            'exists is changed or deleted.',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Import')),
          ],
        ),
      );
      if (ok != true) return;

      final summary = await ReportTransfer.importJson(bytes);
      await _load();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Import finished'),
          content: Text('$summary'),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
    } catch (e) {
      _toast('Import failed: $e');
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    if (!AuthSession.can(AppPermission.reports)) {
      return const AccessDeniedScreen();
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppTheme.cream,
        appBar: AppBar(
          title: const Text('Reports', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            const DashboardButton(),
            // Super Admin only (checked again inside ReportTransfer).
            if (AuthSession.can(AppPermission.dataTransfer))
              PopupMenuButton<String>(
                tooltip: 'Export / Import',
                icon: const Icon(Icons.import_export_rounded),
                onSelected: (value) =>
                    value == 'import' ? _import() : _export(value),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'csv', child: Text('Export Excel (CSV)')),
                  PopupMenuItem(
                      value: 'json', child: Text('Export Backup (JSON)')),
                  PopupMenuDivider(),
                  PopupMenuItem(
                      value: 'import', child: Text('Import Backup (JSON)')),
                ],
              ),
          ],
          bottom: const TabBar(
            labelColor: AppTheme.gold,
            unselectedLabelColor: Colors.white70,
            indicatorColor: AppTheme.gold,
            tabs: [
              Tab(text: 'Bills (Sales)'),
              Tab(text: 'Estimations'),
            ],
          ),
        ),
        body: Column(
          children: [
            _periodBar(),
            _dateBar(),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(_error!, textAlign: TextAlign.center),
                          ),
                        )
                      : TabBarView(children: [_billsTab(), _estimationsTab()]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _periodBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<_Period>(
          segments: const [
            ButtonSegment(value: _Period.daily, label: Text('Daily')),
            ButtonSegment(value: _Period.weekly, label: Text('Weekly')),
            ButtonSegment(value: _Period.monthly, label: Text('Monthly')),
          ],
          selected: {_period},
          onSelectionChanged: (value) {
            setState(() => _period = value.first);
            _load();
          },
        ),
      ),
    );
  }

  Widget _dateBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Card(
        margin: EdgeInsets.zero,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Previous',
              onPressed: () => _shift(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: InkWell(
                onTap: _pickDate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.calendar_month_outlined, size: 18, color: AppTheme.primary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _containsToday ? '$_currentTag • $_rangeLabel' : _rangeLabel,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next',
              onPressed: _canGoNext ? () => _shift(1) : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- bills tab

  Widget _billsTab() {
    bool isGst(Map<String, dynamic> bill) => bill['bill_type'] == BillType.gst;
    final gst = _bills.where(isGst).toList();
    final nonGst = _bills.where((b) => !isGst(b)).toList();
    final gstTax = _sum(gst, 'cgst') + _sum(gst, 'sgst');

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _statsRow([
          _Stat('Total sales', _bills.length, _sum(_bills, 'total')),
          _Stat('GST', gst.length, _sum(gst, 'total')),
          _Stat('Non-GST', nonGst.length, _sum(nonGst, 'total')),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          child: Text(
            'GST collected on GST bills: ${_rupees(gstTax)}',
            style: const TextStyle(color: AppTheme.secondaryText, fontSize: 12),
          ),
        ),
        ..._dayWise(_bills, 'total', isGst),
        _sectionTitle('GST Bills', gst.length),
        if (gst.isEmpty) _empty('No GST bills in this period.'),
        for (final bill in gst) _billTile(bill),
        _sectionTitle('Non-GST Bills', nonGst.length),
        if (nonGst.isEmpty) _empty('No Non-GST bills in this period.'),
        for (final bill in nonGst) _billTile(bill),
      ],
    );
  }

  Widget _billTile(Map<String, dynamic> bill) {
    final createdBy = '${bill['created_by_name'] ?? ''}';
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: ListTile(
        dense: true,
        leading: const CircleAvatar(
          backgroundColor: AppTheme.peach,
          child: Icon(Icons.receipt_rounded, color: AppTheme.primary),
        ),
        title: Text(
          '${bill['customer_name'] ?? ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '${billCode(bill)} • ${_dateOf(bill)} • ${bill['item_name'] ?? ''}'
          '${createdBy.isEmpty ? '' : ' • by $createdBy'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          _rupees(_num(bill, 'total')),
          style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
        ),
      ),
    );
  }

  // ------------------------------------------------------- estimations tab

  Widget _estimationsTab() {
    final gst = _estimations.where(AgsLocalStorage.isGstEstimation).toList();
    final nonGst =
        _estimations.where((e) => !AgsLocalStorage.isGstEstimation(e)).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _statsRow([
          _Stat('Total estimates', _estimations.length, _sum(_estimations, 'final_total')),
          _Stat('GST', gst.length, _sum(gst, 'final_total')),
          _Stat('No GST', nonGst.length, _sum(nonGst, 'final_total')),
        ]),
        ..._dayWise(_estimations, 'final_total', AgsLocalStorage.isGstEstimation),
        _sectionTitle('GST Estimations', gst.length),
        if (gst.isEmpty) _empty('No GST estimations in this period.'),
        for (final row in gst) _estimationTile(row),
        _sectionTitle('No GST Estimations', nonGst.length),
        if (nonGst.isEmpty) _empty('No Non-GST estimations in this period.'),
        for (final row in nonGst) _estimationTile(row),
      ],
    );
  }

  Widget _estimationTile(Map<String, dynamic> row) {
    final code = 'EST-${'${row['id']}'.padLeft(4, '0')}';
    final weight = _num(row, 'net_gold_weight').toStringAsFixed(3);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: ListTile(
        dense: true,
        leading: const CircleAvatar(
          backgroundColor: AppTheme.peach,
          child: Icon(Icons.receipt_long_rounded, color: AppTheme.primary),
        ),
        title: Text(
          '${row['customer_name'] ?? ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '$code • ${_dateOf(row)} • ${row['item_name'] ?? ''} • $weight g • ${row['purity'] ?? ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          _rupees(_num(row, 'final_total')),
          style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ day-wise

  String _dateOf(Map<String, dynamic> row) {
    final date = DateTime.tryParse('${row['created_at']}');
    return date == null ? '' : _short(date);
  }

  /// One line per day (newest first) for weekly and monthly views.
  List<Widget> _dayWise(
    List<Map<String, dynamic>> rows,
    String amountKey,
    bool Function(Map<String, dynamic>) isGst,
  ) {
    if (_period == _Period.daily || rows.isEmpty) return const [];

    final days = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final created = '${row['created_at']}';
      if (created.length < 10) continue;
      days.putIfAbsent(created.substring(0, 10), () => []).add(row);
    }
    final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));

    return [
      _sectionTitle('Day-wise', keys.length),
      for (final key in keys) _dayCard(key, days[key]!, amountKey, isGst),
    ];
  }

  Widget _dayCard(
    String key,
    List<Map<String, dynamic>> rows,
    String amountKey,
    bool Function(Map<String, dynamic>) isGst,
  ) {
    final date = DateTime.parse(key);
    final gst = rows.where(isGst).toList();
    final nonGst = rows.where((r) => !isGst(r)).toList();
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: ListTile(
        dense: true,
        title: Text(
          '${_weekdays[date.weekday - 1]}, ${_short(date)}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          'GST ${_rupees(_sum(gst, amountKey))} (${gst.length})  •  '
          'Non-GST ${_rupees(_sum(nonGst, amountKey))} (${nonGst.length})',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          _rupees(_sum(rows, amountKey)),
          style: const TextStyle(fontWeight: FontWeight.w900, color: AppTheme.primary),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- pieces

  Widget _statsRow(List<_Stat> stats) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          for (var i = 0; i < stats.length; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stats[i].label,
                          style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _rupees(stats[i].amount),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${stats[i].count} ${stats[i].count == 1 ? 'entry' : 'entries'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: Text(
        '$title ($count)',
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w900,
          color: AppTheme.darkTerracotta,
        ),
      ),
    );
  }

  Widget _empty(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Text(text, style: const TextStyle(color: AppTheme.secondaryText)),
    );
  }
}
