import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key, this.listOnly = false, this.initialSearch = ''});

  /// true: show only the saved customers list (no add-customer form).
  final bool listOnly;

  /// Text to put in the customer list search box when the screen opens.
  final String initialSearch;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  static const _maroon = Color(0xFF3F0908);
  static const _panel = Color(0xFF5A100D);
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _mobile = TextEditingController();
  final _idProof = TextEditingController();
  final _dobText = TextEditingController();
  final _anniversaryText = TextEditingController();
  DateTime? _dob;
  DateTime? _anniversary;
  String _idProofType = 'Aadhaar';
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _estimates = [];
  bool _saving = false;
  int _page = 0;
  int _pageSize = 10;
  final _scroll = ScrollController();
  late final TextEditingController _search = TextEditingController(text: widget.initialSearch);

  List<Map<String, dynamic>> get _shownCustomers {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _customers;
    return _customers
        .where((r) => '${r['name']} ${r['mobile']} ${r['location']}'.toLowerCase().contains(q))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _mobile.dispose();
    _idProof.dispose();
    _dobText.dispose();
    _anniversaryText.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await AgsLocalStorage.getCustomers();
    var estimates = <Map<String, dynamic>>[];
    try {
      estimates = await AgsLocalStorage.getEstimations();
    } catch (e) {
      debugPrint('CUSTOMER ESTIMATES LOAD ERROR: $e');
    }
    if (mounted) {
      setState(() {
        _customers = rows;
        _estimates = estimates;
      });
    }
  }

  Future<void> _chooseDate({required bool anniversary}) async {
    final current = anniversary ? _anniversary : _dob;
    final now = DateTime.now();
    final chosen = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year - (anniversary ? 1 : 18), now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: anniversary ? 'Select Anniversary Date' : 'Select Date of Birth',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(primary: _maroon, secondary: AppTheme.gold),
        ),
        child: child!,
      ),
    );
    if (chosen == null) return;
    setState(() {
      if (anniversary) {
        _anniversary = chosen;
        _anniversaryText.text = _formatDate(chosen);
      } else {
        _dob = chosen;
        _dobText.text = _formatDate(chosen);
      }
    });
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await AgsLocalStorage.saveCustomer({
        'name': _name.text.trim(),
        'location': _location.text.trim(),
        'mobile': _mobile.text.trim(),
        'idProofType': _idProof.text.trim().isEmpty ? '' : _idProofType,
        'idProof': _idProof.text.trim(),
        'dob': _dob == null ? '' : AgsLocalStorage.dateKey(_dob!),
        'anniversary': _anniversary == null ? '' : AgsLocalStorage.dateKey(_anniversary!),
        'updatedAt': DateTime.now().toIso8601String(),
      });
      await _load();
      if (!mounted) return;
      final savedName = _name.text.trim();
      _name.clear();
      _location.clear();
      _mobile.clear();
      _idProof.clear();
      _dob = null;
      _anniversary = null;
      _dobText.clear();
      _anniversaryText.clear();
      setState(() {});
      final returnToDashboard = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          icon: const Icon(Icons.check_circle_rounded, color: AppTheme.gold, size: 52),
          title: const Text(
            'Customer Added Successfully',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900),
          ),
          content: Text(
            '$savedName has been added to the customer list.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.gold,
                foregroundColor: _maroon,
                minimumSize: const Size(120, 46),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      );

      if (returnToDashboard == true && mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save customer: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String label, IconData icon, {String? hint}) {
    return InputDecoration(
      // Option 3: keep the placeholder inside the field; never float it above.
      floatingLabelBehavior: FloatingLabelBehavior.never,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      hintText: (hint != null && hint.trim().isNotEmpty) ? hint : label,
      hintStyle: const TextStyle(fontSize: 14, height: 1.0, color: Color(0xFF806A61)),
      prefixIcon: Icon(icon, size: 21, color: AppTheme.primary),
      prefixIconConstraints: const BoxConstraints(minWidth: 52, minHeight: 58),
      filled: true,
      fillColor: const Color(0xFFFFF8EE),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: AppTheme.gold.withValues(alpha: .6))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppTheme.gold, width: 1.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _maroon,
      appBar: AppBar(
        backgroundColor: _maroon,
        foregroundColor: AppTheme.gold,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.listOnly ? 'Customer List' : 'Customers', style: const TextStyle(fontWeight: FontWeight.w900)), actions: const [DashboardButton()]),
      body: SafeArea(
        child: Scrollbar(
          controller: _scroll,
          thumbVisibility: true,
          child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(18),
          children: [
            if (!widget.listOnly) ...[
            _heading(),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppTheme.gold.withValues(alpha: .55))),
              child: Form(
                key: _formKey,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Customer Details', style: TextStyle(color: AppTheme.goldLight, fontSize: 18, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 16),
                  _field(_name, 'Customer Name *', Icons.person_outline, validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null, capitalization: TextCapitalization.words),
                  const SizedBox(height: 12),
                  _field(_location, 'Location *', Icons.location_on_outlined, validator: (v) => (v == null || v.trim().isEmpty) ? 'Location is required' : null, capitalization: TextCapitalization.words),
                  const SizedBox(height: 12),
                  _field(_mobile, 'Phone Number *', Icons.phone_android_rounded,
                    keyboardType: TextInputType.number,
                    formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                    validator: (v) {
                      final phone = v?.trim() ?? '';
                      if (phone.length != 10) return 'Enter exactly 10 digits';
                      if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) return 'Enter a valid Indian mobile number';
                      return null;
                    }),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _idProofType,
                    decoration: _decoration('ID Proof Type (optional)', Icons.badge_outlined),
                    dropdownColor: const Color(0xFFFFF8EE),
                    items: const [
                      DropdownMenuItem(value: 'Aadhaar', child: Text('Aadhaar')),
                      DropdownMenuItem(value: 'PAN', child: Text('PAN')),
                      DropdownMenuItem(value: 'Driving Licence', child: Text('Driving Licence')),
                      DropdownMenuItem(value: 'Voter ID', child: Text('Voter ID')),
                      DropdownMenuItem(value: 'Other', child: Text('Other')),
                    ],
                    onChanged: (v) => setState(() => _idProofType = v ?? 'Aadhaar'),
                  ),
                  const SizedBox(height: 12),
                  _field(_idProof, 'ID Proof Number (optional)', Icons.verified_user_outlined),
                  const SizedBox(height: 12),
                  LayoutBuilder(builder: (context, constraints) {
                    final dob = _dateField(_dobText, 'Date of Birth (optional)', () => _chooseDate(anniversary: false));
                    final anniversary = _dateField(_anniversaryText, 'Anniversary (optional)', () => _chooseDate(anniversary: true));
                    if (constraints.maxWidth < 520) {
                      return Column(children: [dob, const SizedBox(height: 12), anniversary]);
                    }
                    return Row(children: [Expanded(child: dob), const SizedBox(width: 12), Expanded(child: anniversary)]);
                  }),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(backgroundColor: AppTheme.gold, foregroundColor: _maroon, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                      icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_rounded),
                      label: Text(_saving ? 'Saving...' : 'Save Customer', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 22),
            ],
            if (widget.listOnly) ...[
            Row(children: [
              const Expanded(child: Text('Saved Customers', style: TextStyle(color: AppTheme.goldLight, fontSize: 18, fontWeight: FontWeight.w900))),
              Text('${_shownCustomers.length}', style: const TextStyle(color: AppTheme.gold, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              style: const TextStyle(color: _maroon),
              onChanged: (_) => setState(() => _page = 0),
              decoration: InputDecoration(
                hintText: 'Search name, mobile or location',
                prefixIcon: const Icon(Icons.search_rounded, color: _maroon),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear, color: _maroon),
                        onPressed: () => setState(_search.clear),
                      ),
                filled: true,
                fillColor: const Color(0xFFFFF8EE),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            if (_shownCustomers.isEmpty)
              _EmptyState(text: _customers.isEmpty ? 'No customers saved yet.' : 'No matching customers.')
            else
              _customerTable(),
            ],
          ],
        ),
        ),
      ),
    );
  }

  Widget _heading() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(17),
      gradient: const LinearGradient(colors: [Color(0xFF6B1A12), Color(0xFF4A0B09)]),
      border: Border.all(color: AppTheme.gold.withValues(alpha: .55)),
    ),
    child: const Row(children: [
      CircleAvatar(backgroundColor: AppTheme.gold, child: Icon(Icons.people_alt_outlined, color: _maroon)),
      SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Customer Management', style: TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900, fontSize: 17)),
        SizedBox(height: 4),
        Text('Required: name, location and 10-digit mobile number', style: TextStyle(color: Colors.white70, fontSize: 12)),
      ])),
    ]),
  );

  Widget _field(TextEditingController controller, String label, IconData icon, {
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
    TextCapitalization capitalization = TextCapitalization.none,
  }) {
    return TextFormField(
      controller: controller,
      validator: validator,
      keyboardType: keyboardType,
      inputFormatters: formatters,
      textCapitalization: capitalization,
      style: const TextStyle(color: _maroon),
      decoration: _decoration(label, icon),
    );
  }

  Widget _dateField(TextEditingController controller, String label, VoidCallback onTap) {
    return TextFormField(
      controller: controller,
      readOnly: true,
      onTap: onTap,
      style: const TextStyle(color: _maroon),
      decoration: _decoration(label, Icons.calendar_month_outlined).copyWith(suffixIcon: const Icon(Icons.arrow_drop_down, color: _maroon)),
    );
  }

  List<Map<String, dynamic>> _estimatesFor(Map<String, dynamic> customer) {
    final id = customer['id'];
    final mobile = '${customer['mobile'] ?? ''}'.trim();
    return _estimates.where((e) {
      final sameId = e['customer_id'] != null && e['customer_id'] == id;
      final sameMobile = mobile.isNotEmpty && '${e['mobile'] ?? ''}'.trim() == mobile;
      return sameId || sameMobile;
    }).toList();
  }

  String _dash(dynamic value) {
    final text = '${value ?? ''}'.trim();
    return text.isEmpty ? '—' : text;
  }

  // Saved dates are yyyy-MM-dd; shown as dd-MM-yyyy.
  String _dateLabel(dynamic value) {
    final text = '${value ?? ''}'.trim();
    if (text.isEmpty) return '—';
    final parts = text.split('-');
    if (parts.length == 3 && parts[0].length == 4) {
      return '${parts[2]}-${parts[1]}-${parts[0]}';
    }
    return text;
  }

  Widget _tableCell(String text, int flex, {bool header = false}) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: header
              ? const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w800, fontSize: 13)
              : const TextStyle(color: Color(0xFFFFF1E0), fontSize: 13),
        ),
      ),
    );
  }

  // Row based table so it stretches to the full screen width
  // (scrolls sideways only when the screen is narrower than the table).
  Widget _customerTable() {
    final all = _shownCustomers;
    final pages = (all.length / _pageSize).ceil().clamp(1, 100000);
    if (_page >= pages) _page = pages - 1;
    final start = _page * _pageSize;
    final end = (start + _pageSize).clamp(0, all.length);
    final pageRows = all.sublist(start, end);
    const pageStyle = TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w700);
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppTheme.gold.withValues(alpha: .5)),
      ),
      child: LayoutBuilder(builder: (context, box) {
        final tableWidth = box.maxWidth < 980 ? 980.0 : box.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Column(children: [
              Container(
                color: const Color(0xFF6A1B16),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(children: [
                  _tableCell('Name', 2, header: true),
                  _tableCell('Mobile', 2, header: true),
                  _tableCell('Location', 2, header: true),
                  _tableCell('Date of Birth', 2, header: true),
                  _tableCell('Anniversary', 2, header: true),
                  _tableCell('ID Proof', 3, header: true),
                  _tableCell('Estimates', 1, header: true),
                  _tableCell('Action', 2, header: true),
                ]),
              ),
              ...pageRows.map((row) {
                final proof = '${row['idProof'] ?? ''}'.trim();
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: AppTheme.gold.withValues(alpha: .25))),
                  ),
                  child: Row(children: [
                    _tableCell(_dash(row['name']), 2),
                    _tableCell(_dash(row['mobile']), 2),
                    _tableCell(_dash(row['location']), 2),
                    _tableCell(_dateLabel(row['dob']), 2),
                    _tableCell(_dateLabel(row['anniversary']), 2),
                    _tableCell(proof.isEmpty ? '—' : '${row['idProofType'] ?? ''}: $proof', 3),
                    _tableCell('${_estimatesFor(row).length}', 1),
                    Expanded(
                      flex: 2,
                      child: Row(children: [
                        IconButton(
                          tooltip: 'View',
                          onPressed: () => _viewCustomer(row),
                          icon: const Icon(Icons.visibility_outlined, color: AppTheme.gold, size: 20),
                        ),
                        IconButton(
                          tooltip: 'Edit',
                          onPressed: () => _editCustomer(row),
                          icon: const Icon(Icons.edit_outlined, color: AppTheme.gold, size: 20),
                        ),
                        if (AuthSession.can(AppPermission.corrections))
                          IconButton(
                            tooltip: 'Delete',
                            onPressed: () => _deleteCustomer(row),
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                          ),
                      ]),
                    ),
                  ]),
                );
              }),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  const Text('Rows per page:', style: pageStyle),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: _pageSize,
                    dropdownColor: _panel,
                    style: pageStyle,
                    underline: const SizedBox.shrink(),
                    items: const [5, 10, 20, 50].map((n) => DropdownMenuItem(value: n, child: Text('$n'))).toList(),
                    onChanged: (v) => setState(() {
                      _pageSize = v ?? 10;
                      _page = 0;
                    }),
                  ),
                  const SizedBox(width: 16),
                  Text('${start + 1}-$end of ${all.length}', style: pageStyle),
                  IconButton(
                    tooltip: 'Previous',
                    onPressed: _page > 0 ? () => setState(() => _page--) : null,
                    icon: const Icon(Icons.chevron_left, color: AppTheme.goldLight),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    onPressed: _page < pages - 1 ? () => setState(() => _page++) : null,
                    icon: const Icon(Icons.chevron_right, color: AppTheme.goldLight),
                  ),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
  }

  Widget _detail(String label, dynamic value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12))),
        Expanded(child: Text(_dash(value), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  Future<void> _editCustomer(Map<String, dynamic> row) async {
    final name = TextEditingController(text: '${row['name'] ?? ''}');
    final location = TextEditingController(text: '${row['location'] ?? ''}');
    final mobile = TextEditingController(text: '${row['mobile'] ?? ''}');
    final proof = TextEditingController(text: '${row['idProof'] ?? ''}');
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Customer'),
        content: SizedBox(
          width: 380,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
                ),
                TextFormField(
                  controller: location,
                  decoration: const InputDecoration(labelText: 'Location'),
                ),
                TextFormField(
                  controller: mobile,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  decoration: const InputDecoration(labelText: 'Mobile'),
                  validator: (v) => RegExp(r'^[6-9]\d{9}$').hasMatch(v?.trim() ?? '') ? null : 'Enter a valid 10 digit mobile',
                ),
                TextFormField(
                  controller: proof,
                  decoration: InputDecoration(labelText: 'ID Proof (${row['idProofType'] ?? 'optional'})'),
                ),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await AgsLocalStorage.updateCustomer(
        row['id'] as int,
        name: name.text,
        location: location.text,
        mobile: mobile.text,
        idProofType: row['idProofType'] as String?,
        idProof: proof.text,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Customer updated.')));
    }
    name.dispose();
    location.dispose();
    mobile.dispose();
    proof.dispose();
  }

  Future<void> _deleteCustomer(Map<String, dynamic> row) async {
    final count = _estimatesFor(row).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete customer?'),
        content: Text(
            'Delete ${row['name']}? ${count > 0 ? 'Their $count estimate(s) stay saved. ' : ''}This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await AgsLocalStorage.deleteCustomer(row['id'] as int);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Customer deleted.')));
  }

  void _viewCustomer(Map<String, dynamic> row) {
    final estimates = _estimatesFor(row);
    final proof = '${row['idProof'] ?? ''}'.trim();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text(
          _dash(row['name']),
          style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detail('Mobile', row['mobile']),
                _detail('Location', row['location']),
                _detail('ID Proof', proof.isEmpty ? '' : '${row['idProofType'] ?? ''}: $proof'),
                _detail('Date of Birth', _dateLabel(row['dob'])),
                _detail('Anniversary', _dateLabel(row['anniversary'])),
                const Divider(color: Colors.white24, height: 24),
                Text(
                  'Estimations (${estimates.length})',
                  style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w800),
                ),
                if (estimates.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('No estimations yet.', style: TextStyle(color: Colors.white70)),
                  )
                else
                  ...estimates.map((e) {
                    final total = (e['final_total'] as num?) ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'EST-${'${e['id']}'.padLeft(4, '0')} • ${e['item_name'] ?? ''} • ₹${total.toStringAsFixed(2)}',
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close', style: TextStyle(color: AppTheme.gold)),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String text;
  const _EmptyState({required this.text});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: const Color(0xFF5A100D), borderRadius: BorderRadius.circular(14)),
    child: Center(child: Text(text, style: const TextStyle(color: Colors.white70))),
  );
}
