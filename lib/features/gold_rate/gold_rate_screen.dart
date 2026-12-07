import '../../core/utils/dashboard_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';

class GoldRateScreen extends StatefulWidget {
  const GoldRateScreen({super.key});

  @override
  State<GoldRateScreen> createState() => _GoldRateScreenState();
}

class _GoldRateScreenState extends State<GoldRateScreen> {
  static const _maroon = Color(0xFF3F0908);
  static const _panel = Color(0xFF5A100D);
  final _formKey = GlobalKey<FormState>();
  final _rate24 = TextEditingController();
  final _rate22 = TextEditingController();
  final _rate18 = TextEditingController();
  DateTime _date = DateTime.now();
  bool _saving = false;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _loadDate(_date);
    _loadHistory();
  }

  @override
  void dispose() {
    _rate24.dispose();
    _rate22.dispose();
    _rate18.dispose();
    super.dispose();
  }

  String _dateLabel(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<void> _pickDate() async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'Select Gold Rate Date',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: const ColorScheme.light(primary: _maroon, secondary: AppTheme.gold)),
        child: child!,
      ),
    );
    if (chosen == null) return;
    setState(() => _date = DateTime(chosen.year, chosen.month, chosen.day));
    await _loadDate(_date);
  }

  Future<void> _loadDate(DateTime date) async {
    final rates = await AgsLocalStorage.getGoldRate(date);
    if (!mounted) return;
    setState(() {
      final rate24 = rates?['24K'];
      final rate22 = rates?['22K'];
      final rate18 = rates?['18K'];
      _rate24.text = rate24 == null || rate24 <= 0 ? '' : rate24.toStringAsFixed(2);
      _rate22.text = rate22 == null || rate22 <= 0 ? '' : rate22.toStringAsFixed(2);
      _rate18.text = rate18 == null || rate18 <= 0 ? '' : rate18.toStringAsFixed(2);
    });
  }

  Future<void> _loadHistory() async {
    final history = await AgsLocalStorage.getGoldRateHistory();
    if (mounted) setState(() => _history = history);
  }

  String? _validateRate(String? value, {required bool required}) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return required ? 'Required' : null;
    final number = double.tryParse(text);
    if (number == null || number <= 0) return 'Enter a valid rate';
    return null;
  }

  double _optionalRate(TextEditingController controller) {
    final value = controller.text.trim();
    if (value.isEmpty) return 0;
    return double.parse(value);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await AgsLocalStorage.saveGoldRate(
        _date,
        rate24K: _optionalRate(_rate24),
        rate22K: double.parse(_rate22.text.trim()),
        rate18K: _optionalRate(_rate18),
      );
      await _loadHistory();
      if (!mounted) return;

      final shouldReturnToDashboard = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          icon: const Icon(Icons.check_circle_rounded, color: AppTheme.gold, size: 52),
          title: const Text(
            'Gold Rate Saved Successfully',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900),
          ),
          content: Text(
            '22K KDM-916 rate saved for ${_dateLabel(_date)}.',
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

      if (shouldReturnToDashboard == true && mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e, st) {
      debugPrint('GOLD RATE SAVE ERROR: $e\n$st');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save rates: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String label) => InputDecoration(
    // Option 3: placeholder-only; no floating label while typing.
    floatingLabelBehavior: FloatingLabelBehavior.never,
    isDense: false,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
    hintText: label,
    hintStyle: const TextStyle(fontSize: 14, height: 1.25, color: Color(0xFF806A61)),
    prefixIcon: const Icon(Icons.currency_rupee_rounded, color: AppTheme.primary),
    filled: true,
    fillColor: const Color(0xFFFFF8EE),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: AppTheme.gold.withValues(alpha: .6))),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: AppTheme.gold, width: 1.5)),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _maroon,
      appBar: AppBar(
        backgroundColor: _maroon,
        foregroundColor: AppTheme.gold,
        surfaceTintColor: Colors.transparent,
        title: const Text('Gold Rate', style: TextStyle(fontWeight: FontWeight.w900)), actions: const [DashboardButton()]),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                gradient: const LinearGradient(colors: [Color(0xFF6B1A12), Color(0xFF4A0B09)]),
                border: Border.all(color: AppTheme.gold.withValues(alpha: .55)),
              ),
              child: const Row(children: [
                CircleAvatar(backgroundColor: AppTheme.gold, child: Icon(Icons.trending_up_rounded, color: _maroon)),
                SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Daily Gold Rate', style: TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900, fontSize: 17)),
                  SizedBox(height: 4),
                  Text('Enter rate per gram. Estimation will use the saved rate for its selected date and purity.', style: TextStyle(color: Colors.white70, fontSize: 12)),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppTheme.gold.withValues(alpha: .55))),
              child: Form(
                key: _formKey,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Rate Entry', style: TextStyle(color: AppTheme.goldLight, fontSize: 18, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 14),
                  const Padding(
                    padding: EdgeInsets.only(left: 4, bottom: 6),
                    child: Text('Rate Date', style: TextStyle(color: AppTheme.goldLight, fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(13),
                    child: InputDecorator(
                      decoration: _decoration('').copyWith(prefixIcon: const Icon(Icons.calendar_month_outlined, color: AppTheme.primary), suffixIcon: const Icon(Icons.arrow_drop_down, color: _maroon)),
                      child: Text(_dateLabel(_date), style: const TextStyle(color: _maroon, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _rateField(_rate24, '24K Gold Rate / gram'),
                  const SizedBox(height: 12),
                  _rateField(_rate22, '22K Gold Rate / gram', required: true),
                  const SizedBox(height: 12),
                  _rateField(_rate18, '18K Gold Rate / gram'),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 50,
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(backgroundColor: AppTheme.gold, foregroundColor: _maroon, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                      icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_rounded),
                      label: Text(_saving ? 'Saving...' : 'Save Gold Rates', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 22),
            const Text('Saved Rate History', style: TextStyle(color: AppTheme.goldLight, fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            if (_history.isEmpty)
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14)),
                child: const Center(child: Text('No gold rates saved yet.', style: TextStyle(color: Colors.white70))),
              )
            else
              ..._history.map((row) {
                final date = row['date'] as String;
                final selected = date == AgsLocalStorage.dateKey(_date);
                return Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: selected ? AppTheme.gold : AppTheme.gold.withValues(alpha: .25))),
                  child: ListTile(
                    onTap: () {
                      final parts = date.split('-').map(int.parse).toList();
                      setState(() => _date = DateTime(parts[0], parts[1], parts[2]));
                      _loadDate(_date);
                    },
                    leading: const CircleAvatar(backgroundColor: AppTheme.gold, child: Icon(Icons.calendar_today, color: _maroon, size: 18)),
                    title: Text(date, style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      '24K ${_historyRateLabel(row['24K'])}  •  22K ${_historyRateLabel(row['22K'])}  •  18K ${_historyRateLabel(row['18K'])}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: AppTheme.gold),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  String _historyRateLabel(dynamic value) {
    final rate = value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    return rate <= 0 ? '—' : '₹${rate.toStringAsFixed(2)}';
  }

  Widget _rateField(
    TextEditingController controller,
    String label, {
    bool required = false,
  }) => TextFormField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
    validator: (value) => _validateRate(value, required: required),
    style: const TextStyle(color: _maroon),
    decoration: _decoration(required ? '$label *' : '$label (optional)'),
  );
}
