import 'package:flutter/material.dart';

import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/auth_service.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/auth/role_guard.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/core/utils/occasion_notifications.dart';
import 'package:gold_shop_app/features/dashboard/presentation/widgets/occasion_wish_dialog.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/auth/presentation/screens/login_screen.dart';
import 'package:gold_shop_app/features/billing/billing_screen.dart';
import 'package:gold_shop_app/features/corrections/correction_flow.dart';
import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/gold_rate/gold_rate_screen.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:gold_shop_app/features/purchase/purchase_dashboard_screen.dart';
import 'package:gold_shop_app/features/stock/stock_inward_entry_screen.dart';
import 'package:gold_shop_app/features/stock/stock_inward_rules.dart';
import 'package:gold_shop_app/features/stock/purchase_screen.dart';
import 'package:gold_shop_app/features/stock/stock_adjustment_screen.dart';
import 'package:gold_shop_app/features/stock/stock_outward_screen.dart';
import 'package:gold_shop_app/features/stock/stock_reports_screen.dart';
import 'package:gold_shop_app/features/stock/stock_balance_screen.dart';
import 'package:gold_shop_app/features/stock/stock_summary_screen.dart';
import 'package:gold_shop_app/features/stock/stock_repository.dart';
import 'package:gold_shop_app/features/stock/stock_screen.dart';
import 'package:gold_shop_app/features/stock/tag_print_screen.dart';
import 'package:gold_shop_app/features/sync/sync_settings_screen.dart';
import 'package:gold_shop_app/features/users/user_management_screen.dart';
import 'package:gold_shop_app/features/estimation/presentation/screens/estimation_dashboard_screen.dart';
import 'package:gold_shop_app/features/estimation/presentation/screens/pdf_preview_screen.dart';
import 'package:gold_shop_app/features/estimation/presentation/screens/preview_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _sidebarCollapsed = false;
  // Side menu groups (Sales, Stock) that are currently expanded.
  final Set<String> _openGroups = {};

  static const _maroon = Color(0xFF3F0908);
  static const _maroonCard = Color(0xFF5A100D);

  List<Map<String, dynamic>> _estimates = [];
  int _estPage = 0;
  int _estPageSize = 10;
  List<Occasion> _occasions = [];

  @override
  void initState() {
    super.initState();
    _loadEstimates();
    _loadOccasions();
    AuthSession.grantsChanged.addListener(_onFeatureChanged);
    AuthSession.loadGrants();
  }

  void _onFeatureChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AuthSession.grantsChanged.removeListener(_onFeatureChanged);
    super.dispose();
  }

  // Customers whose birthday / anniversary is today (shown on the bell icon).
  Future<void> _loadOccasions() async {
    if (!AuthSession.can(AppPermission.estimation)) return;
    try {
      final customers = await AgsLocalStorage.getCustomers();
      if (mounted) setState(() => _occasions = todaysOccasions(customers));
    } catch (e) {
      debugPrint('OCCASION LOAD ERROR: $e');
    }
  }

  Future<void> _loadEstimates() async {
    if (!AuthSession.can(AppPermission.estimation)) return;
    try {
      final rows = await AgsLocalStorage.getEstimations();
      if (mounted) setState(() => _estimates = rows);
    } catch (e) {
      debugPrint('ESTIMATE LOAD ERROR: $e');
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await _loadEstimates();
    await _loadOccasions();
  }

  /// Opens [screen] only if the signed-in user has [permission]. The screen is
  /// also wrapped in a RoleGuard, so it checks again when it is built.
  Future<void> _openGuarded(AppPermission permission, Widget screen) {
    if (!AuthSession.can(permission)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You do not have permission to open this page.')),
      );
      return Future.value();
    }
    return _open(RoleGuard(permission: permission, child: screen));
  }

  String get _userName => AuthSession.user?.displayName ?? '';

  // One "Billing" menu for everyone. It lists only the bills the user may
  // see: GST Admin gets GST bills, Admin and Super Admin get both kinds.
  bool get _canBill =>
      AuthSession.can(AppPermission.gstBilling) ||
      AuthSession.can(AppPermission.nonGstBilling);

  AppPermission get _billingPermission => AuthSession.can(AppPermission.gstBilling)
      ? AppPermission.gstBilling
      : AppPermission.nonGstBilling;

  String get _userInitial => _userName.isEmpty ? '?' : _userName[0].toUpperCase();

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _inr(num value) {
    final parts = value.toStringAsFixed(2).split('.');
    final digits = parts[0];
    final last3 = digits.length > 3 ? digits.substring(digits.length - 3) : digits;
    var rest = digits.length > 3 ? digits.substring(0, digits.length - 3) : '';
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    return '₹${[...groups, last3].join(',')}.${parts[1]}';
  }

  String _estimateDate(dynamic value) {
    final date = DateTime.tryParse('$value');
    if (date == null) return '';
    return '${date.day.toString().padLeft(2, '0')} ${_months[date.month - 1]} ${date.year}';
  }

  String _estimateCode(Map<String, dynamic> row) =>
      'EST-${'${row['id']}'.padLeft(4, '0')}';

  String _estimateDetails(Map<String, dynamic> row) {
    final gross = (row['gross_weight'] as num?)?.toDouble() ?? 0;
    return '${gross.toStringAsFixed(3)} g | ${row['purity'] ?? ''}';
  }

  String _imageForItem(String item) {
    if (item.contains('Ring')) return 'assets/images/ags_ui/ring.jpg';
    if (item.contains('Earrings')) return 'assets/images/ags_ui/earrings.jpg';
    if (item.contains('Bangle')) return 'assets/images/ags_ui/bangle.jpg';
    if (item.contains('Chain')) return 'assets/images/ags_ui/chain.jpg';
    return 'assets/images/ags_ui/necklace.jpg';
  }

  double _num(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toDouble() ?? 0;

  // Values are rebuilt from the saved estimation row.
  void _viewEstimate(Map<String, dynamic> row) {
    final net = _num(row, 'net_gold_weight');
    final rate = _num(row, 'gold_rate');
    final wastagePercentage = _num(row, 'wastage_percentage');
    _open(PreviewScreen(
      estimationId: row['id'] as int?,
      stockItemCode: row['stock_item_code'] as String?,
      customerName: '${row['customer_name'] ?? ''}',
      mobileNumber: '${row['mobile'] ?? ''}',
      itemName: '${row['item_name'] ?? ''}',
      purity: '${row['purity'] ?? ''}',
      goldRate: rate,
      grossWeight: _num(row, 'gross_weight'),
      stoneWeight: _num(row, 'stone_weight'),
      netGoldWeight: net,
      wastagePercentage: wastagePercentage,
      wastageWeight: net * wastagePercentage / 100,
      wastageValue: _num(row, 'wastage'),
      makingChargeType: '${row['making_type'] ?? 'No Making Charge'}',
      makingChargeInput: _num(row, 'making_input'),
      makingCharges: _num(row, 'making_charges'),
      gstType: '${row['gst_type'] ?? 'No GST'}',
      gstValue: _num(row, 'gst'),
      goldValue: net * rate,
      subtotal: _num(row, 'subtotal'),
      discount: _num(row, 'discount'),
      estimatedTotal: _num(row, 'final_total'),
      exchangeWeight: _num(row, 'exchange_weight'),
      exchangeWastage: _num(row, 'exchange_wastage_percentage'),
      exchangeRate: _num(row, 'exchange_rate'),
      exchangeAmount: _num(row, 'exchange_amount'),
    ));
  }

  void _pdfEstimate(Map<String, dynamic> row) {
    final net = _num(row, 'net_gold_weight');
    final rate = _num(row, 'gold_rate');
    final wastagePercentage = _num(row, 'wastage_percentage');
    _open(PdfPreviewScreen(
      customerName: '${row['customer_name'] ?? ''}',
      mobileNumber: '${row['mobile'] ?? ''}',
      itemName: '${row['item_name'] ?? ''}',
      purity: '${row['purity'] ?? ''}',
      goldRate: rate,
      grossWeight: _num(row, 'gross_weight'),
      stoneWeight: _num(row, 'stone_weight'),
      netGoldWeight: net,
      wastagePercentage: wastagePercentage,
      wastageWeight: net * wastagePercentage / 100,
      wastageValue: _num(row, 'wastage'),
      makingChargeType: '${row['making_type'] ?? 'No Making Charge'}',
      makingChargeInput: _num(row, 'making_input'),
      makingCharges: _num(row, 'making_charges'),
      gstType: '${row['gst_type'] ?? 'No GST'}',
      gstValue: _num(row, 'gst'),
      goldValue: net * rate,
      subtotal: _num(row, 'subtotal'),
      discount: _num(row, 'discount'),
      estimatedTotal: _num(row, 'final_total'),
      exchangeWeight: _num(row, 'exchange_weight'),
      exchangeWastage: _num(row, 'exchange_wastage_percentage'),
      exchangeRate: _num(row, 'exchange_rate'),
      exchangeAmount: _num(row, 'exchange_amount'),
    ));
  }

  Widget _statusChip(String status) {
    final key = status.toLowerCase();
    Color background = AppTheme.gold;
    Color foreground = _maroon;
    if (key == 'saved' || key == 'confirmed') {
      background = const Color(0xFF1B6B2F);
      foreground = Colors.white;
    } else if (key == 'draft') {
      background = const Color(0xFF1558B0);
      foreground = Colors.white;
    } else if (key == 'pending') {
      background = const Color(0xFFE8B83F);
      foreground = _maroon;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(7)),
      child: Text(status, style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w800)),
    );
  }

  /// Full-width, paged "All Estimates" table.
  Widget _estimatesTable() {
    final pages = (_estimates.length / _estPageSize).ceil().clamp(1, 100000);
    if (_estPage >= pages) _estPage = pages - 1;
    final start = _estPage * _estPageSize;
    final end = (start + _estPageSize).clamp(0, _estimates.length);
    final rows = _estimates.sublist(start, end);
    const heads = ['Code', 'Customer', 'Item', 'Details', 'Price', 'Status', 'Date', 'Action'];
    const headStyle = TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w800);
    const cellStyle = TextStyle(color: Color(0xFFFFF1E0), fontSize: 13);
    Widget pad(Widget w) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Align(alignment: Alignment.centerLeft, child: w));
    final pageBtnStyle = const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w700);
    return Column(children: [
      LayoutBuilder(builder: (context, box) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: SizedBox(
              width: box.maxWidth < 950 ? 950 : box.maxWidth,
              child: DefaultTextStyle(
                style: cellStyle,
                child: Table(
                  columnWidths: const {
                    0: FlexColumnWidth(1.1),
                    1: FlexColumnWidth(1.5),
                    2: FlexColumnWidth(1.4),
                    3: FlexColumnWidth(2.2),
                    4: FlexColumnWidth(1.4),
                    5: FlexColumnWidth(1.1),
                    6: FlexColumnWidth(1.3),
                    7: FlexColumnWidth(1.9),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  border: TableBorder(horizontalInside: BorderSide(color: AppTheme.gold.withValues(alpha: .25))),
                  children: [
                    TableRow(
                      decoration: const BoxDecoration(color: Color(0xFF6A1B16)),
                      children: [for (final h in heads) pad(Text(h, style: headStyle))],
                    ),
                    for (final r in rows)
                      TableRow(children: [for (final c in _estimateRow(r).cells) pad(c.child)]),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('Rows per page:', style: pageBtnStyle),
            DropdownButton<int>(
              value: _estPageSize,
              dropdownColor: _maroonCard,
              style: pageBtnStyle,
              underline: const SizedBox.shrink(),
              items: const [5, 10, 20, 50].map((n) => DropdownMenuItem(value: n, child: Text('$n'))).toList(),
              onChanged: (v) => setState(() {
                _estPageSize = v ?? 10;
                _estPage = 0;
              }),
            ),
            Text(_estimates.isEmpty ? '0' : '${start + 1}-$end of ${_estimates.length}', style: pageBtnStyle),
            IconButton(
              tooltip: 'Previous',
              onPressed: _estPage > 0 ? () => setState(() => _estPage--) : null,
              icon: const Icon(Icons.chevron_left, color: AppTheme.goldLight),
            ),
            IconButton(
              tooltip: 'Next',
              onPressed: _estPage < pages - 1 ? () => setState(() => _estPage++) : null,
              icon: const Icon(Icons.chevron_right, color: AppTheme.goldLight),
            ),
          ],
        ),
      ),
    ]);
  }

  DataRow _estimateRow(Map<String, dynamic> row) {
    final total = (row['final_total'] as num?)?.toDouble() ?? 0;
    return DataRow(cells: [
      DataCell(Text(_estimateCode(row))),
      DataCell(Text('${row['customer_name'] ?? ''}')),
      DataCell(Text('${row['item_name'] ?? ''}')),
      DataCell(Text(_estimateDetails(row))),
      DataCell(Text(_inr(total))),
      DataCell(_statusChip('${row['status'] ?? 'Saved'}')),
      DataCell(Text(_estimateDate(row['created_at']))),
      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'View',
          onPressed: () => _viewEstimate(row),
          icon: const Icon(Icons.visibility_outlined, color: AppTheme.gold, size: 20),
        ),
        if (AuthSession.can(AppPermission.estimation))
          IconButton(
            tooltip: 'Edit',
            onPressed: () async {
              await openEstimationCorrection(context, row['id'] as int?);
              await _loadEstimates();
            },
            icon: const Icon(Icons.edit_outlined, color: AppTheme.gold, size: 20),
          ),
        IconButton(
          tooltip: 'PDF',
          onPressed: () => _pdfEstimate(row),
          icon: const Icon(Icons.picture_as_pdf_outlined, color: AppTheme.gold, size: 20),
        ),
      ])),
    ]);
  }

  /// Loads everything the user may search and opens the search page.
  Future<void> _openSearch() async {
    final entries = <_SearchEntry>[];
    try {
      if (AuthSession.can(AppPermission.estimation)) {
        for (final c in await AgsLocalStorage.getCustomers()) {
          entries.add(_SearchEntry(
            kind: 'Customer',
            title: '${c['name'] ?? ''}',
            subtitle: '${c['mobile'] ?? ''}  ${c['location'] ?? ''}',
            icon: Icons.person_outline,
            onOpen: () => _openGuarded(AppPermission.estimation, CustomersScreen(listOnly: true, initialSearch: '${c['name'] ?? ''}')),
          ));
        }
        for (final e in await AgsLocalStorage.getEstimations()) {
          entries.add(_SearchEntry(
            kind: 'Estimate',
            title: '${_estimateCode(e)} - ${e['customer_name'] ?? ''}',
            subtitle: '${e['mobile'] ?? ''}  ${e['item_name'] ?? ''}',
            icon: Icons.receipt_long_rounded,
            onOpen: () => _pdfEstimate(e),
          ));
        }
      }
      if (_canBill) {
        for (final b in await AgsLocalStorage.getBills()) {
          entries.add(_SearchEntry(
            kind: 'Bill',
            title: '${b['invoice_no'] ?? ''} - ${b['customer_name'] ?? ''}',
            subtitle: '${b['mobile'] ?? ''}  ${b['item_name'] ?? ''}',
            icon: Icons.receipt_rounded,
            onOpen: () => _openGuarded(_billingPermission, BillingScreen(initialSearch: '${b['invoice_no'] ?? ''}')),
          ));
        }
      }
      if (AuthSession.can(AppPermission.stock)) {
        for (final i in await StockRepository.getItems()) {
          entries.add(_SearchEntry(
            kind: 'Item',
            title: '${i['item_code'] ?? ''} - ${i['item_name'] ?? ''}',
            subtitle: '${i['category'] ?? ''} ${i['purity'] ?? ''}',
            icon: Icons.diamond_outlined,
            onOpen: () => _openGuarded(AppPermission.stock, StockScreen(initialSearch: '${i['item_code'] ?? ''}')),
          ));
        }
      }
    } catch (_) {
      // Show whatever could be loaded.
    }
    if (!mounted) return;
    final picked = await showSearch<_SearchEntry?>(
      context: context,
      delegate: _DashboardSearchDelegate(entries),
    );
    if (picked != null && mounted) picked.onOpen();
  }

  void _showNotifications() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _maroonCard,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * .7),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Notifications', style: TextStyle(color: AppTheme.goldLight, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                if (_occasions.isEmpty)
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.notifications_none, color: AppTheme.gold),
                    title: Text('You are all caught up.', style: TextStyle(color: Colors.white)),
                    subtitle: Text('Customer birthdays and anniversaries will appear here.', style: TextStyle(color: Colors.white70)),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: _occasions.map((occasion) {
                        final birthday = occasion.type == OccasionType.birthday;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.gold,
                            child: Icon(birthday ? Icons.cake_rounded : Icons.favorite_rounded, color: _maroon, size: 20),
                          ),
                          title: Text(
                            '${occasion.name} - ${occasion.title} today',
                            style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${occasion.mobile}${occasion.location.isEmpty ? '' : ' • ${occasion.location}'} • ${occasion.dateLabel}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.gold),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            showDialog<void>(
                              context: context,
                              builder: (_) => OccasionWishDialog(occasion: occasion),
                            );
                          },
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 800;
        final mobile = constraints.maxWidth < 600;

        return Scaffold(
          backgroundColor: _maroon,
          drawer: desktop
              ? null
              : Drawer(
                  backgroundColor: _maroon,
                  child: SafeArea(
                    child: _sidebar(collapsed: false, inDrawer: true),
                  ),
                ),
          body: SafeArea(
            child: desktop
                // Desktop: sidebar starts at the top; header belongs to the
                // main content area, with centered title and right notification.
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sidebar(
                        collapsed: _sidebarCollapsed,
                        inDrawer: false,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _header(desktop: true, mobile: false),
                            Expanded(child: _dashboardBody(mobile: false)),
                          ],
                        ),
                      ),
                    ],
                  )
                // Mobile: keep menu left, title centered, notification right.
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(desktop: false, mobile: mobile),
                      Expanded(child: _dashboardBody(mobile: true)),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Widget _header({required bool desktop, required bool mobile}) {
    return SizedBox(
      width: double.infinity,
      height: mobile ? 60 : 72,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: mobile ? 4 : 16),
        decoration: const BoxDecoration(
          color: _maroon,
          border: Border(
            bottom: BorderSide(color: AppTheme.gold, width: 1.2),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (desktop)
              Center(child: _brand(compact: false))
            else
              Row(
                children: [
                  Builder(
                    builder: (headerContext) => IconButton(
                      tooltip: 'Open navigation menu',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => Scaffold.of(headerContext).openDrawer(),
                      icon: const Icon(
                        Icons.menu_rounded,
                        color: AppTheme.gold,
                        size: 26,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Flexible(child: _brand(compact: true)),
                  const Spacer(),
                  const SizedBox(width: 44),
                ],
              ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: IconButton(
                tooltip: 'Notifications',
                constraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                padding: EdgeInsets.zero,
                onPressed: _showNotifications,
                icon: Badge(
                  isLabelVisible: _occasions.isNotEmpty,
                  label: Text('${_occasions.length}'),
                  child: const Icon(
                    Icons.notifications_active_outlined,
                    color: AppTheme.gold,
                    size: 23,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brand({required bool compact}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: compact ? 34 : 42,
          height: compact ? 38 : 46,
          child: Image.asset(
            'assets/images/ags_logo_gold_original.png',
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(Icons.diamond, color: AppTheme.gold, size: 32),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          compact ? 'AGS' : 'AGS JEWELLERS',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppTheme.gold,
            fontSize: compact ? 15 : 24,
            fontWeight: FontWeight.w900,
            letterSpacing: compact ? .2 : .6,
          ),
        ),
      ],
    );
  }

  Widget _sidebar({required bool collapsed, required bool inDrawer}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: collapsed ? 76 : 235,
      decoration: const BoxDecoration(
        color: _maroon,
        border: Border(right: BorderSide(color: AppTheme.gold, width: 1)),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.fromLTRB(collapsed ? 8 : 14, 10, collapsed ? 8 : 14, 8),
            child: Column(
              children: [
              if (collapsed && !inDrawer)
                Align(
                  alignment: Alignment.center,
                  child: IconButton(
                    tooltip: 'Expand sidebar',
                    onPressed: () => setState(() => _sidebarCollapsed = false),
                    icon: const Icon(Icons.menu_rounded, color: AppTheme.gold),
                  ),
                ),
              if (!collapsed)
                Row(
                  children: [
                    SizedBox(
                      width: 48,
                      height: 52,
                      child: Image.asset(
                        'assets/images/ags_logo_gold_original.png',
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(Icons.diamond, color: AppTheme.gold, size: 35),
                      ),
                    ),
                    const SizedBox(width: 7),
                    const Expanded(
                      child: Text('AGS\nJEWELLERS', style: TextStyle(color: AppTheme.gold, fontWeight: FontWeight.w900, height: 1.1)),
                    ),
                    if (!inDrawer)
                      IconButton(
                        tooltip: collapsed ? 'Expand sidebar' : 'Collapse sidebar',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 40),
                        onPressed: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                        icon: const Icon(Icons.menu_rounded, color: AppTheme.gold, size: 22),
                      ),
                  ],
                ),
              const SizedBox(height: 20),
              if (collapsed)
                CircleAvatar(backgroundColor: AppTheme.gold, child: Text(_userInitial, style: const TextStyle(color: _maroon)))
              else
                Row(
                  children: [
                    CircleAvatar(radius: 22, backgroundColor: AppTheme.gold, child: Text(_userInitial, style: const TextStyle(color: _maroon, fontWeight: FontWeight.w800))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_userName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(AuthSession.user?.role.label ?? '', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ])),
                  ],
                ),
              const SizedBox(height: 22),
              ..._sideMenu(collapsed),
              const SizedBox(height: 12),
              const Divider(color: AppTheme.gold),
              if (AuthSession.can(AppPermission.settings))
                _nav(Icons.wifi_tethering, 'Wi-Fi Sync', collapsed, onTap: () => SyncSettingsScreen.open(context)),
                _nav(Icons.logout_rounded, 'Logout', collapsed, onTap: _logout),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Side menu: Home, then Sales and Stock as expandable groups, then the
  /// single items. Every entry keeps its own permission check and the same
  /// guarded screen as before. A group with only one visible item (for
  /// example Admin's Stock) is shown as a plain item.
  List<Widget> _sideMenu(bool collapsed) {
    final sales = <_Leaf>[
      if (AuthSession.can(AppPermission.estimation))
        _Leaf(Icons.receipt_long_rounded, 'Estimation', () => _openGuarded(AppPermission.estimation, const EstimationScreen())),
      if (_canBill)
        _Leaf(Icons.receipt_rounded, 'Billing', () => _openGuarded(_billingPermission, const BillingScreen())),
      if (AuthSession.can(AppPermission.estimation)) ...[
        _Leaf(Icons.people_alt_outlined, 'Customers', () => _openGuarded(AppPermission.estimation, const CustomersScreen())),
        _Leaf(Icons.list_alt_rounded, 'Customer List', () => _openGuarded(AppPermission.estimation, const CustomersScreen(listOnly: true))),
        _Leaf(Icons.trending_up_rounded, 'Gold Rate', () => _openGuarded(AppPermission.estimation, const GoldRateScreen())),
      ],
    ];
    final stock = <_Leaf>[
      if (AuthSession.can(AppPermission.tagPrint) && !AuthSession.can(AppPermission.stock))
        _Leaf(Icons.label_outline, 'Print Tags', () => _openGuarded(AppPermission.tagPrint, const TagPrintScreen())),
      if (AuthSession.can(AppPermission.stock))
        _Leaf(Icons.inventory_2_outlined, 'Items and Tags', () => _openGuarded(AppPermission.stock, const StockScreen()), flatLabel: 'Stock & Tags'),
      // Stock menu: Items & Tags, Opening Stock, Manual Inward, Adjustment.
      if (AuthSession.can(AppPermission.stockManagement)) ...[
        _Leaf(Icons.inventory_rounded, 'Opening Stock', () => _openGuarded(AppPermission.stockManagement, const StockInwardEntryScreen(type: StockInwardRules.opening))),
        _Leaf(Icons.tune_rounded, 'Adjustment', () => _openGuarded(AppPermission.stockManagement, const StockAdjustmentScreen())),
      ],
      if (AuthSession.can(AppPermission.manualInward))
        _Leaf(Icons.move_to_inbox_outlined, 'Manual Inward', () => _openGuarded(AppPermission.manualInward, const StockInwardEntryScreen(type: StockInwardRules.manual))),
      if (AuthSession.can(AppPermission.stockManagement)) ...[
        _Leaf(Icons.fact_check_outlined, 'Stock List', () => _openGuarded(AppPermission.stockManagement, const StockBalanceScreen())),
        _Leaf(Icons.summarize_outlined, 'Stock Summary', () => _openGuarded(AppPermission.stockManagement, const StockSummaryScreen())),
      ],
      if (AuthSession.can(AppPermission.stockReports))
        _Leaf(Icons.assessment_outlined, 'Stock Reports', () => _openGuarded(AppPermission.stockReports, const StockReportsScreen())),
      // Outward (sample / repair only for Admin).
      if (AuthSession.can(AppPermission.sampleOutward))
        _Leaf(Icons.outbox_rounded, 'Outward', () => _openGuarded(AppPermission.sampleOutward, const StockOutwardScreen())),
    ];
    final inOut = <_Leaf>[
      // Purchase screens: only for users the Super Admin switched them on for.
      if (AuthSession.can(AppPermission.purchaseManagement))
        _Leaf(Icons.shopping_bag_outlined, 'Purchase Management', () => _openGuarded(AppPermission.purchaseManagement, const PurchaseDashboardScreen())),
      if (AuthSession.can(AppPermission.purchaseInward))
        _Leaf(Icons.add_shopping_cart_rounded, 'Purchase / Inward', () => _openGuarded(AppPermission.purchaseInward, const PurchaseScreen())),
    ];
    return [
      _nav(Icons.home_rounded, 'Home', collapsed, selected: true, onTap: () {}),
      ..._group('sales', Icons.receipt_long_rounded, 'Sales', sales, collapsed),
      ..._group('stock', Icons.inventory_2_outlined, 'Stock', stock, collapsed),
      if (inOut.isNotEmpty)
        ..._group('inout', Icons.swap_vert_rounded, 'Inward / Outward', inOut, collapsed),
      if (AuthSession.can(AppPermission.reports))
        _nav(Icons.bar_chart_rounded, 'Reports', collapsed, onTap: () => _openGuarded(AppPermission.reports, const ReportsScreen())),
      if (AuthSession.can(AppPermission.userManagement))
        _nav(Icons.manage_accounts_outlined, 'User Management', collapsed, onTap: () => _openGuarded(AppPermission.userManagement, const UserManagementScreen())),
    ];
  }

  List<Widget> _group(String key, IconData icon, String label, List<_Leaf> leaves, bool collapsed) {
    if (leaves.isEmpty) return const [];
    if (leaves.length == 1) {
      final leaf = leaves.first;
      return [_nav(leaf.icon, leaf.flatLabel ?? leaf.label, collapsed, onTap: leaf.onTap)];
    }
    final open = _openGroups.contains(key) && !collapsed;
    return [
      _groupHeader(icon, label, open: open, collapsed: collapsed, onTap: () {
        setState(() {
          if (collapsed) {
            // Icons only: open the full sidebar with this group expanded.
            _sidebarCollapsed = false;
            _openGroups.add(key);
          } else if (!_openGroups.remove(key)) {
            _openGroups.add(key);
          }
        });
      }),
      if (open)
        Container(
          margin: const EdgeInsets.only(left: 22, bottom: 7),
          padding: const EdgeInsets.only(left: 6),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: AppTheme.gold.withValues(alpha: 0.35))),
          ),
          child: Column(children: [for (final leaf in leaves) _subNav(leaf.label, leaf.onTap)]),
        ),
    ];
  }

  Widget _groupHeader(IconData icon, String label, {required bool open, required bool collapsed, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Tooltip(
        message: collapsed ? label : '',
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(13),
            child: SizedBox(
              height: 45,
              child: Row(
                mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  const SizedBox(width: 13),
                  Icon(icon, color: AppTheme.gold, size: 21),
                  if (!collapsed) ...[
                    const SizedBox(width: 13),
                    Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13))),
                    Icon(open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: AppTheme.gold, size: 20),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _subNav(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 38,
          child: Row(
            children: [
              const SizedBox(width: 10),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12.5))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nav(IconData icon, String label, bool collapsed, {bool selected = false, VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Tooltip(
        message: collapsed ? label : '',
        child: Material(
          color: selected ? AppTheme.gold : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(13),
            child: SizedBox(
              height: 45,
              child: Row(
                mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  const SizedBox(width: 13),
                  Icon(icon, color: selected ? _maroon : AppTheme.gold, size: 21),
                  if (!collapsed) ...[
                    const SizedBox(width: 13),
                    Expanded(child: Text(label, style: TextStyle(color: selected ? _maroon : Colors.white, fontWeight: FontWeight.w700, fontSize: 13))),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _logout() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFFFF4E3),
        title: const Text('Logout?'),
        content: const Text('Are you sure you want to logout?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
            onPressed: () {
              Navigator.pop(dialogContext);
              // Ends the session only; no data is deleted.
              AuthService.logout();
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
            },
            child: const Text('Logout'),
          ),
        ],
      ),
    );
  }

  Widget _dashboardBody({required bool mobile}) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(mobile ? 12 : 22, 14, mobile ? 12 : 22, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _welcomeBanner(mobile),
          const SizedBox(height: 12),
          TextField(
            readOnly: true,
            onTap: _openSearch,
            style: const TextStyle(color: _maroon),
            decoration: InputDecoration(
              hintText: 'Search jewellery, customer, estimate...',
              prefixIcon: const Icon(Icons.search_rounded, color: _maroon),
              suffixIcon: const Icon(Icons.tune_rounded, color: _maroon),
              filled: true,
              fillColor: const Color(0xFFFFF8EE),
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, box) {
            final narrow = box.maxWidth < 520;
            // Super Admin sees only the four daily tiles here; everything else
            // (stock, purchase, users...) is in the side bar.
            final isOwner = AuthSession.user?.role == AppRole.superAdmin;
            final actions = [
              if (AuthSession.can(AppPermission.estimation))
                ('Estimation', 'Create new estimate', Icons.receipt_long_rounded, () => _openGuarded(AppPermission.estimation, const EstimationScreen())),
              if (_canBill)
                ('Billing', 'View & print bills', Icons.receipt_rounded, () => _openGuarded(_billingPermission, const BillingScreen())),
              if (AuthSession.can(AppPermission.estimation)) ...[
                ('Customers', 'Add new customer', Icons.people_alt_outlined, () => _openGuarded(AppPermission.estimation, const CustomersScreen())),
                if (!isOwner)
                  ('Customer List', 'View & manage customers', Icons.list_alt_rounded, () => _openGuarded(AppPermission.estimation, const CustomersScreen(listOnly: true))),
                ('Gold Rate', 'Update gold rates', Icons.trending_up_rounded, () => _openGuarded(AppPermission.estimation, const GoldRateScreen())),
              ],
              if (!isOwner && AuthSession.can(AppPermission.tagPrint) && !AuthSession.can(AppPermission.stock))
                ('Print Tags', 'Print / reprint item tags', Icons.label_outline, () => _openGuarded(AppPermission.tagPrint, const TagPrintScreen())),
              if (!isOwner && AuthSession.can(AppPermission.stock))
                ('Stock & Tags', 'Item master & loop tags', Icons.inventory_2_outlined, () => _openGuarded(AppPermission.stock, const StockScreen())),
              if (!isOwner && AuthSession.can(AppPermission.stockReports))
                ('Stock Reports', 'Summary, purchase, sales, ledger', Icons.assessment_outlined, () => _openGuarded(AppPermission.stockReports, const StockReportsScreen())),
              if (!isOwner && AuthSession.can(AppPermission.manualInward))
                ('Manual Stock Inward', 'Stock without supplier invoice', Icons.move_to_inbox_outlined, () => _openGuarded(AppPermission.manualInward, const StockInwardEntryScreen(type: StockInwardRules.manual))),
              if (!isOwner && AuthSession.can(AppPermission.purchaseManagement))
                ('Purchase Management', 'Suppliers, bills & verification', Icons.shopping_bag_outlined, () => _openGuarded(AppPermission.purchaseManagement, const PurchaseDashboardScreen())),
              if (!isOwner && AuthSession.can(AppPermission.purchaseInward))
                ('Purchase / Inward', 'Add purchased stock', Icons.add_shopping_cart_rounded, () => _openGuarded(AppPermission.purchaseInward, const PurchaseScreen())),
              if (!isOwner && AuthSession.can(AppPermission.stockManagement)) ...[
                ('Opening Stock', 'Jewellery already in the shop', Icons.inventory_rounded, () => _openGuarded(AppPermission.stockManagement, const StockInwardEntryScreen(type: StockInwardRules.opening))),
                ('Stock List', 'Balance & ledger', Icons.fact_check_outlined, () => _openGuarded(AppPermission.stockManagement, const StockBalanceScreen())),
                ('Stock Summary', 'Opening + Inward - Outward = Closing', Icons.summarize_outlined, () => _openGuarded(AppPermission.stockManagement, const StockSummaryScreen())),
                ('Stock Outward', 'Record stock going out', Icons.outbox_rounded, () => _openGuarded(AppPermission.sampleOutward, const StockOutwardScreen())),
                ('Stock Adjustment', 'Increase / decrease stock', Icons.tune_rounded, () => _openGuarded(AppPermission.stockManagement, const StockAdjustmentScreen())),
              ],
              if (!isOwner && AuthSession.can(AppPermission.userManagement))
                ('User Management', 'Create & manage users', Icons.manage_accounts_outlined, () => _openGuarded(AppPermission.userManagement, const UserManagementScreen())),
            ];
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: actions.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: narrow ? 2 : 4, crossAxisSpacing: 10, mainAxisSpacing: 10, mainAxisExtent: narrow ? 108 : 96,
              ),
              itemBuilder: (_, index) {
                final item = actions[index];
                final selected = index == 0;
                final titleColor = selected ? _maroon : Colors.white;
                final accent = selected ? _maroon : AppTheme.gold;
                final subtitleColor = selected ? const Color(0xFF5A2A12) : Colors.white70;
                return Material(
                  color: selected ? AppTheme.gold : _maroonCard,
                  borderRadius: BorderRadius.circular(17),
                  child: InkWell(
                    onTap: item.$4,
                    borderRadius: BorderRadius.circular(17),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: narrow
                          ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(item.$3, color: accent, size: 26),
                              const SizedBox(height: 5),
                              Text(item.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: titleColor, fontSize: 13, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 2),
                              Text(item.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: subtitleColor, fontSize: 11)),
                            ])
                          : Row(children: [
                              Icon(item.$3, color: accent, size: 34),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(item.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: titleColor, fontSize: 16, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text(item.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: subtitleColor, fontSize: 12)),
                                ]),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                                child: Icon(Icons.chevron_right_rounded, size: 20, color: selected ? AppTheme.gold : _maroon),
                              ),
                            ]),
                    ),
                  ),
                );
              },
            );
          }),
          if (AuthSession.can(AppPermission.estimation)) ...[
          const SizedBox(height: 18),
          Row(children: [
            const Expanded(child: Text('Recent Estimates', style: TextStyle(color: AppTheme.goldLight, fontSize: 19, fontWeight: FontWeight.w900))),
            TextButton(onPressed: () => _openGuarded(AppPermission.estimation, const EstimationScreen()), child: const Text('View All →', style: TextStyle(color: AppTheme.gold))),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 205,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: _estimates.isEmpty
                  ? [
                      Container(
                        width: mobile ? 260 : 320,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _maroonCard,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.gold.withValues(alpha: .4)),
                        ),
                        child: const Text('No estimates saved yet.', style: TextStyle(color: Colors.white70)),
                      ),
                    ]
                  : _estimates.take(8).map((row) {
                      final total = (row['final_total'] as num?)?.toDouble() ?? 0;
                      return _JewelleryCard(
                        image: _imageForItem('${row['item_name'] ?? ''}'),
                        title: '${row['item_name'] ?? ''}',
                        subtitle: _estimateDetails(row),
                        amount: _inr(total),
                        cardWidth: mobile ? 205 : 245,
                      );
                    }).toList(),
            ),
          ),
          const SizedBox(height: 18),
          const Text('All Estimates', style: TextStyle(color: AppTheme.goldLight, fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(color: _maroonCard, borderRadius: BorderRadius.circular(15), border: Border.all(color: AppTheme.gold.withValues(alpha: .5))),
            child: _estimatesTable(),
          ),
          ],
        ],
      ),
    );
  }

  Widget _welcomeBanner(bool mobile) {
    return Container(
      height: mobile ? 120 : 175,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _maroon,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.gold.withValues(alpha: .7)),
      ),
      child: Stack(fit: StackFit.expand, children: [
        Image.asset(
          'assets/images/ags_ui/bangle.jpg',
          fit: BoxFit.cover,
          alignment: Alignment.centerRight,
          errorBuilder: (_, _, _) => const ColoredBox(color: _maroonCard),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft, end: Alignment.centerRight,
              stops: [0, .38, .66, 1],
              colors: [Color(0xF03F0908), Color(0xD93F0908), Color(0x703F0908), Color(0x123F0908)],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: mobile ? 16 : 28, vertical: 14),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Welcome,', style: TextStyle(color: Color(0xFFFFE6A0), fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(_userName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.goldLight, fontSize: mobile ? 22 : 30, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text('Let’s create beautiful moments', style: TextStyle(color: const Color(0xFFFFF1D0), fontSize: mobile ? 11 : 14)),
              const SizedBox(height: 12),
              Container(width: 120, height: 2, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, AppTheme.gold, Colors.transparent]))),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _JewelleryCard extends StatelessWidget {
  final String image;
  final String title;
  final String subtitle;
  final String amount;
  final double cardWidth;
  const _JewelleryCard({required this.image, required this.title, required this.subtitle, required this.amount, this.cardWidth = 245});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: cardWidth,
      margin: const EdgeInsets.only(right: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: _DashboardScreenState._maroonCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.gold.withValues(alpha: .4))),
      child: Stack(fit: StackFit.expand, children: [
        Image.asset(image, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Center(child: Icon(Icons.diamond, color: AppTheme.gold, size: 42))),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xE6200504)], stops: [.4, 1]))),
        Positioned(left: 12, right: 12, bottom: 10, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 3),
          Text(amount, style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900)),
        ])),
      ]),
    );
  }
}

/// One entry inside a side menu group.
class _Leaf {
  const _Leaf(this.icon, this.label, this.onTap, {this.flatLabel});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Name to show when the group has just this one item and is shown flat.
  final String? flatLabel;
}

class _SearchEntry {
  const _SearchEntry({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onOpen,
  });

  final String kind;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onOpen;
}

/// Full page search over customers, estimates, bills and stock items.
class _DashboardSearchDelegate extends SearchDelegate<_SearchEntry?> {
  _DashboardSearchDelegate(this.entries)
      : super(searchFieldLabel: 'Search jewellery, customer, estimate...');

  final List<_SearchEntry> entries;

  @override
  List<Widget> buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
      ];

  @override
  Widget buildLeading(BuildContext context) =>
      IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) => _list(context);

  @override
  Widget buildSuggestions(BuildContext context) => _list(context);

  Widget _list(BuildContext context) {
    final q = query.trim().toLowerCase();
    final found = q.isEmpty
        ? entries.take(30).toList()
        : entries
            .where((e) => '${e.kind} ${e.title} ${e.subtitle}'.toLowerCase().contains(q))
            .take(100)
            .toList();
    if (found.isEmpty) {
      return const Center(child: Text('No results found'));
    }
    return ListView.builder(
      itemCount: found.length,
      itemBuilder: (context, i) {
        final e = found[i];
        return ListTile(
          leading: Icon(e.icon),
          title: Text(e.title),
          subtitle: Text('${e.kind}  ${e.subtitle}'.trim()),
          onTap: () => close(context, e),
        );
      },
    );
  }
}
