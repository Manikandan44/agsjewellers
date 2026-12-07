import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'barcode_scanner_screen.dart';
import 'stock_repository.dart';

/// Code / barcode box with a Find button and an item details card. A barcode
/// scanner types into the box like a keyboard, so Enter also searches.
class ItemLookupField extends StatefulWidget {
  const ItemLookupField({
    super.key,
    required this.finder,
    required this.onChanged,
    this.allowCamera = true,
    this.initialCode,
    this.lister,
    this.notFoundMessage = 'No item found for this Item Code / Barcode.',
  });

  final Future<Map<String, dynamic>?> Function(String code) finder;
  final void Function(Map<String, dynamic>? item) onChanged;
  final String notFoundMessage;

  /// Shows a camera Scan button (mobile only). Used inside billing.
  final bool allowCamera;

  /// Code to fill in and look up as soon as the field opens.
  final String? initialCode;

  /// When given, the box becomes an item-name search: typing a name (or part
  /// of a code) lists the matching items with their codes, and picking one
  /// selects it. A typed or scanned exact code and Enter still work.
  final Future<List<Map<String, dynamic>>> Function()? lister;

  @override
  State<ItemLookupField> createState() => _ItemLookupFieldState();
}

class _ItemLookupFieldState extends State<ItemLookupField> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  List<Map<String, dynamic>> _all = [];
  Map<String, dynamic>? _item;
  String? _error;

  bool get _byName => widget.lister != null;

  @override
  void initState() {
    super.initState();
    _loadList();
    final code = widget.initialCode?.trim() ?? '';
    if (code.isNotEmpty) {
      _code.text = code.toUpperCase();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _find();
      });
    }
  }

  Future<void> _loadList() async {
    final lister = widget.lister;
    if (lister == null) return;
    try {
      final rows = await lister();
      if (mounted) setState(() => _all = rows);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Iterable<Map<String, dynamic>> _options(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _all.where((i) =>
        '${i['item_name']}'.toLowerCase().contains(q) ||
        '${i['item_code']}'.toLowerCase().contains(q) ||
        '${i['barcode_value']}'.toLowerCase().contains(q) ||
        '${i['category']}'.toLowerCase().contains(q));
  }

  /// Enter: an exact code picks that item, a single name match picks it,
  /// otherwise the user is asked to choose from the list.
  Future<void> _submit(String value) async {
    if (!_byName) return _find();
    final key = value.trim().toUpperCase();
    if (key.isEmpty) return;
    final exact = _all.where((i) =>
        '${i['item_code']}'.toUpperCase() == key ||
        '${i['barcode_value']}'.toUpperCase() == key);
    if (exact.isNotEmpty) return _find(code: '${exact.first['item_code']}');
    final matches = _options(value).toList();
    if (matches.length == 1) return _find(code: '${matches.first['item_code']}');
    setState(() {
      _item = null;
      _error = matches.isEmpty
          ? widget.notFoundMessage
          : 'Several items match. Pick one from the list.';
    });
    widget.onChanged(null);
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _find({String? code}) async {
    Map<String, dynamic>? found;
    String? error;
    try {
      found = await widget.finder(code ?? _code.text);
      if (found == null) error = widget.notFoundMessage;
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _item = found;
      _error = error;
      if (_byName && found != null) _code.text = '${found['item_name']}';
    });
    widget.onChanged(found);
  }

  Future<void> _scan() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (code == null || !mounted) return;
    _code.text = code.trim().toUpperCase();
    await _find(code: code.trim());
  }

  String _w(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);

  void _clearPick() {
    if (_item != null) {
      setState(() => _item = null);
      widget.onChanged(null);
    }
  }

  Widget _codeField() {
    return TextField(
      controller: _code,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(
        labelText: 'Item Code / Barcode',
        hintText: 'Type or scan, e.g. AGSGC-0001',
      ),
      onChanged: (_) => _clearPick(),
      onSubmitted: (_) => _find(),
    );
  }

  Widget _nameField() {
    return RawAutocomplete<Map<String, dynamic>>(
      textEditingController: _code,
      focusNode: _focus,
      optionsBuilder: (v) => _options(v.text),
      displayStringForOption: (i) => '${i['item_name']}',
      onSelected: (i) => _find(code: '${i['item_code']}'),
      fieldViewBuilder: (context, controller, focusNode, onSubmit) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          decoration: const InputDecoration(
            labelText: 'Item Name',
            hintText: 'Type item name or Item Code',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (_) {
            _clearPick();
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: _submit,
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 520),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final i in options)
                    ListTile(
                      dense: true,
                      title: Text('${i['item_code']}  -  ${i['item_name']}'),
                      subtitle: Text(
                          '${i['category']} | Gross ${_w(i['gross_weight'])} g | Stone ${_w(i['stone_weight'])} g'),
                      onTap: () => onSelected(i),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _byName ? _nameField() : _codeField()),
            const SizedBox(width: 8),
            if (widget.allowCamera && !kIsWeb) ...[
              IconButton.filledTonal(
                tooltip: 'Scan with camera',
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner),
              ),
              const SizedBox(width: 4),
            ],
            if (!_byName) FilledButton(onPressed: _find, child: const Text('Find')),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
        if (item != null)
          Card(
            child: ListTile(
              title: Text('${item['item_code']}  -  ${item['item_name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${item['category']} | ${StockRepository.purityLabel('${item['purity']}')}\n'
                  'Item: Gross ${_w(item['gross_weight'])} g | Stone ${_w(item['stone_weight'])} g | Net ${_w(item['net_weight'])} g'
                  '${item['available_qty'] != null ? '\nAvailable: ${item['available_qty']} pcs | Gross ${_w(item['available_gross'])} g | Stone ${_w(item['available_stone'])} g | Net ${_w(item['available_net'])} g' : ''}'),
              isThreeLine: true,
            ),
          ),
      ],
    );
  }
}
