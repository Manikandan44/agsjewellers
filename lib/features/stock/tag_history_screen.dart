import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/auth/role_guard.dart';
import 'stock_repository.dart';

/// Owner-only list of every tag print / export / reprint.
class TagHistoryScreen extends StatefulWidget {
  const TagHistoryScreen({super.key});

  @override
  State<TagHistoryScreen> createState() => _TagHistoryScreenState();
}

class _TagHistoryScreenState extends State<TagHistoryScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;

  bool get _isOwner => AuthSession.user?.role == AppRole.superAdmin;

  @override
  void initState() {
    super.initState();
    if (_isOwner) _load();
  }

  Future<void> _load() async {
    final rows = await StockRepository.getTagLog();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_isOwner) return const AccessDeniedScreen();
    return Scaffold(
      appBar: AppBar(title: const Text('Tag Print History'), actions: const [DashboardButton()]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
              ? const Center(child: Text('No tags printed or exported yet.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: _rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final r = _rows[i];
                    final print = r['action'] == 'PRINT';
                    return Card(
                      child: ListTile(
                        leading: Icon(print ? Icons.print : Icons.download),
                        title: Text('${r['item_code']}  -  ${print ? 'Printed' : 'Exported PDF'}',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            'By ${r['printed_by'] ?? '-'} on ${StockRepository.formatTime(r['printed_at'])}'),
                      ),
                    );
                  },
                ),
    );
  }
}
