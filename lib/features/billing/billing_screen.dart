import 'package:flutter/material.dart';
import '../../core/utils/dashboard_button.dart';

import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/auth/role_guard.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/estimation/presentation/screens/estimation_dashboard_screen.dart';

import 'bill_pdf_screen.dart';
import 'bill_utils.dart';

class BillingScreen extends StatefulWidget {
  /// [BillType.gst] or [BillType.nonGst] to show one kind of bill, or null
  /// for every kind the signed-in user may see.
  final String? billType;

  /// Text to put in the search box when the screen opens.
  final String initialSearch;

  const BillingScreen({super.key, this.billType, this.initialSearch = ''});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  List<Map<String, dynamic>> _bills = [];
  bool _loading = true;
  String? _error;
  late final TextEditingController _search = TextEditingController(text: widget.initialSearch);

  List<Map<String, dynamic>> get _shownBills {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _bills;
    return _bills
        .where((b) =>
            '${b['invoice_no']} ${billCode(b)} ${b['customer_name']} ${b['mobile']} ${b['item_name']}'
                .toLowerCase()
                .contains(q))
        .toList();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadBills();
  }

  Future<void> _loadBills() async {
    try {
      final rows = await AgsLocalStorage.getBills(billType: widget.billType);
      if (mounted) {
        setState(() {
          _bills = rows;
          _error = null;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('BILL LOAD ERROR: $e');
      if (mounted) {
        setState(() {
          _error = 'Bills could not be loaded: $e';
          _loading = false;
        });
      }
    }
  }

  // A new bill starts from the normal estimation flow.
  Future<void> _newBill() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const RoleGuard(
          permission: AppPermission.estimation,
          child: EstimationScreen(),
        ),
      ),
    );
    await _loadBills();
  }

  void _openBill(Map<String, dynamic> bill) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => BillPdfScreen(bill: bill)),
    );
  }

  String _date(dynamic value) {
    final date = DateTime.tryParse('$value');
    if (date == null) return '';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  bool get _allowed => widget.billType == null
      ? (AuthSession.can(AppPermission.gstBilling) ||
          AuthSession.can(AppPermission.nonGstBilling))
      : AuthSession.canViewBillType(widget.billType);

  String get _title {
    switch (widget.billType) {
      case BillType.gst:
        // GST Admin has only this one kind, so it is just "Billing".
        return AuthSession.can(AppPermission.nonGstBilling)
            ? 'GST Billing'
            : 'Billing';
      case BillType.nonGst:
        return 'Non-GST Billing';
      default:
        return 'Billing';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) return const AccessDeniedScreen();

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(
        title: Text(
          _title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: const [DashboardButton()],
      ),
      // New bills start from an estimation, so only roles that may use
      // Estimation see this button.
      floatingActionButton: AuthSession.can(AppPermission.estimation)
          ? FloatingActionButton.extended(
              onPressed: _newBill,
              backgroundColor: AppTheme.primary,
              foregroundColor: AppTheme.gold,
              icon: const Icon(Icons.add),
              label: const Text('New Bill'),
            )
          : null,
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null || _bills.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error ?? 'No bills found.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.secondaryText),
          ),
        ),
      );
    }

    final shown = _shownBills;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search invoice, customer, mobile or item',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
      ),
      Expanded(
        child: shown.isEmpty
            ? const Center(child: Text('No matching bills.'))
            : _billList(shown),
      ),
    ]);
  }

  Widget _billList(List<Map<String, dynamic>> shown) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: shown.length,
      itemBuilder: (_, index) {
        final bill = shown[index];
        final total = (bill['total'] as num?)?.toDouble() ?? 0;
        final createdBy = '${bill['created_by_name'] ?? ''}';
        return Card(
          child: ListTile(
            onTap: () => _openBill(bill),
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
              '${billCode(bill)} • ${BillType.label(bill['bill_type'] as String?)} • '
              '${bill['item_name'] ?? ''} • ${_date(bill['created_at'])}'
              '${createdBy.isEmpty ? '' : ' • by $createdBy'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              '₹${formatIndian(total)}',
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                color: AppTheme.primary,
              ),
            ),
          ),
        );
      },
    );
  }
}
