import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/role_guard.dart';
import 'purchase_entry_screen.dart';
import 'purchase_history_screen.dart';
import 'purchase_repository.dart';
import 'supplier_screen.dart';

/// Purchase Management home (Super Admin only).
class PurchaseDashboardScreen extends StatefulWidget {
  const PurchaseDashboardScreen({super.key});

  @override
  State<PurchaseDashboardScreen> createState() => _PurchaseDashboardScreenState();
}

class _PurchaseDashboardScreenState extends State<PurchaseDashboardScreen> {
  Map<String, num>? _summary;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await PurchaseRepository.confirmedSummary();
    if (mounted) setState(() => _summary = s);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  static const _maroon = Color(0xFF5A1816);
  static const _gold = Color(0xFFE8B83F);

  Widget _tile(IconData icon, String title, String sub, Widget screen,
      {bool primary = false}) {
    final bg = primary ? _gold : _maroon;
    final fg = primary ? const Color(0xFF3F0908) : Colors.white;
    final accent = primary ? const Color(0xFF3F0908) : _gold;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(screen),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: accent, size: 26),
              const SizedBox(height: 14),
              Text(title,
                  style: TextStyle(
                      color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(sub,
                  style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 12)),
              const Spacer(),
              Align(
                alignment: Alignment.centerRight,
                child: Icon(Icons.arrow_forward, color: accent, size: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return RoleGuard(
      permission: AppPermission.purchaseManagement,
      child: Scaffold(
        appBar: AppBar(title: const Text('Purchase Management'), actions: const [DashboardButton()]),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Purchase Operations',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            LayoutBuilder(builder: (context, box) {
              final cols = box.maxWidth >= 560 ? 2 : 1;
              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: cols == 2 ? 2.6 : 2.8,
                children: [
                  _tile(Icons.add_circle_outline, 'New Purchase',
                      'Enter supplier invoice', const PurchaseEntryScreen(),
                      primary: true),
                  _tile(Icons.store_outlined, 'Suppliers', 'Manage suppliers',
                      const SupplierScreen()),
                  _tile(Icons.history, 'Purchase History', 'View all purchases',
                      const PurchaseHistoryScreen()),
                  _tile(Icons.pending_actions, 'Pending Verification',
                      'Review pending bills',
                      const PurchaseHistoryScreen(pendingOnly: true)),
                ],
              );
            }),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: s == null
                    ? const LinearProgressIndicator()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Confirmed Purchase Summary',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 6),
                          Text('Purchases: ${s['bills']!.toInt()}'),
                          Text('Gross: ${s['gross']!.toStringAsFixed(3)} g'),
                          Text('Net: ${s['net']!.toStringAsFixed(3)} g'),
                          Text('Total: ₹${s['total']!.toStringAsFixed(2)}'),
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
