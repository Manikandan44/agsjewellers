import 'package:flutter/material.dart';

import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';

/// Result of the customer picker.
/// [customer] is the chosen saved customer, or null when the user chose
/// "New Customer" (details will be typed directly in the estimation form).
class CustomerPickResult {
  final Map<String, dynamic>? customer;

  const CustomerPickResult.existing(Map<String, dynamic> this.customer);

  const CustomerPickResult.newCustomer() : customer = null;

  bool get isNew => customer == null;
}

/// Pick an existing customer (search by name / mobile) or choose New Customer.
/// Returns null when cancelled.
Future<CustomerPickResult?> showCustomerPicker(BuildContext context) async {
  final customers = await AgsLocalStorage.getCustomers();
  if (!context.mounted) return null;

  if (customers.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('No saved customers yet. Type the new customer details below.'),
      ),
    );
    return null;
  }

  return showDialog<CustomerPickResult>(
    context: context,
    builder: (_) => _CustomerPickerDialog(customers: customers),
  );
}

class _CustomerPickerDialog extends StatefulWidget {
  final List<Map<String, dynamic>> customers;

  const _CustomerPickerDialog({required this.customers});

  @override
  State<_CustomerPickerDialog> createState() => _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends State<_CustomerPickerDialog> {
  static const _maroon = Color(0xFF3F0908);
  static const _cream = Color(0xFFFFF8EE);

  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _filtered {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.customers;
    return widget.customers.where((customer) {
      final name = '${customer['name'] ?? ''}'.toLowerCase();
      final mobile = '${customer['mobile'] ?? ''}';
      return name.contains(query) || mobile.contains(query);
    }).toList();
  }

  Widget _customerCard(Map<String, dynamic> customer) {
    final name = '${customer['name'] ?? ''}'.trim();
    final mobile = '${customer['mobile'] ?? ''}'.trim();
    final location = '${customer['location'] ?? ''}'.trim();
    final initial = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.pop(context, CustomerPickResult.existing(customer)),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.gold.withValues(alpha: .3)),
          ),
          child: Row(children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: AppTheme.gold,
              child: Text(
                initial,
                style: const TextStyle(color: _maroon, fontSize: 20, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _maroon, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                Wrap(spacing: 16, runSpacing: 4, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.phone_outlined, size: 15, color: Color(0xFF7A5A4A)),
                    const SizedBox(width: 5),
                    Text(mobile, style: const TextStyle(color: Color(0xFF5A4038), fontSize: 13)),
                  ]),
                  if (location.isNotEmpty)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.location_on_outlined, size: 15, color: Color(0xFF7A5A4A)),
                      const SizedBox(width: 5),
                      Text(location, style: const TextStyle(color: Color(0xFF5A4038), fontSize: 13)),
                    ]),
                ]),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(color: AppTheme.gold, shape: BoxShape.circle),
              child: const Icon(Icons.chevron_right_rounded, color: _maroon),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;

    return Dialog(
      backgroundColor: _cream,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.of(context).size.height * .85,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 10, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF6B1A12), Color(0xFF4A0B09)]),
            ),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.people_alt_outlined, color: AppTheme.goldLight, size: 36),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      'Select Existing Customer',
                      style: TextStyle(color: AppTheme.goldLight, fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Search and choose a saved customer',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: AppTheme.goldLight),
                ),
              ]),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: TextField(
                  controller: _search,
                  onChanged: (value) => setState(() => _query = value),
                  style: const TextStyle(color: _maroon),
                  decoration: InputDecoration(
                    hintText: 'Search by customer name or mobile number...',
                    prefixIcon: const Icon(Icons.search_rounded, color: _maroon),
                    filled: true,
                    fillColor: _cream,
                    contentPadding: const EdgeInsets.symmetric(vertical: 15),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ]),
          ),
          Flexible(
            child: filtered.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(36),
                    child: Text('No matching customers.', style: TextStyle(color: Color(0xFF5A4038))),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, index) => _customerCard(filtered[index]),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Row(children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, const CustomerPickResult.newCustomer()),
                icon: const Icon(Icons.add_rounded),
                label: const Text('New Customer', style: TextStyle(fontWeight: FontWeight.w800)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _maroon,
                  side: const BorderSide(color: AppTheme.gold, width: 1.4),
                  minimumSize: const Size(0, 46),
                ),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(
                  backgroundColor: _maroon,
                  foregroundColor: AppTheme.goldLight,
                  minimumSize: const Size(120, 46),
                ),
                child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
