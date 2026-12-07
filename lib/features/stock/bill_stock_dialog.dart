import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'barcode_scanner_screen.dart';
import 'stock_outward_repository.dart';
import 'stock_repository.dart';

/// Result of the "stock item sold" step of Generate Bill.
class BillStockChoice {
  const BillStockChoice(this.item, {this.withoutStock = false});

  /// The stock item being sold (null when the bill is made without stock).
  final Map<String, dynamic>? item;

  /// A manual item (not in stock): the bill is made and no stock is reduced.
  final bool withoutStock;
}

/// Asks which stock item (by Item Code / Barcode) this bill sells. Only items
/// that were purchased and are still in stock can be found. Returns null if
/// the user cancels, so no bill is made.
///
/// [lockCode]: the estimation already has a stock item, so the worker cannot
/// change it (only the owner can). [estimationNetWeight] / [estimationItemName]
/// are used to warn when the chosen piece does not match the estimation.
Future<BillStockChoice?> askBillStockItem(BuildContext context,
    {required String billType,
    String? initialCode,
    bool lockCode = false,
    double? estimationNetWeight,
    String? estimationItemName}) {
  return showDialog<BillStockChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _BillStockDialog(
      billType: billType,
      initialCode: initialCode,
      lockCode: lockCode,
      estimationNetWeight: estimationNetWeight,
      estimationItemName: estimationItemName,
    ),
  );
}

class _BillStockDialog extends StatefulWidget {
  const _BillStockDialog({
    required this.billType,
    this.initialCode,
    this.lockCode = false,
    this.estimationNetWeight,
    this.estimationItemName,
  });

  final String billType;
  final String? initialCode;
  final bool lockCode;
  final double? estimationNetWeight;
  final String? estimationItemName;

  @override
  State<_BillStockDialog> createState() => _BillStockDialogState();
}

class _BillStockDialogState extends State<_BillStockDialog> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  List<Map<String, dynamic>> _all = [];
  Map<String, dynamic>? _item;
  String? _error;
  bool _loading = true;
  bool _withoutStock = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await StockOutwardRepository.listAvailableForBilling(
          billType: widget.billType);
      if (!mounted) return;
      setState(() {
        _all = rows;
        _loading = false;
      });
      final code = widget.initialCode?.trim().toUpperCase() ?? '';
      if (code.isNotEmpty) _pickByCode(code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  String _code(Map<String, dynamic> i) => '${i['item_code']}'.toUpperCase();

  bool _matchesCode(Map<String, dynamic> i, String key) =>
      _code(i) == key || '${i['barcode_value']}'.toUpperCase() == key;

  void _select(Map<String, dynamic> item) {
    setState(() {
      _item = item;
      _error = null;
      // Only the item name is shown on screen; the code is used internally.
      _text.text = '${item['item_name']}';
    });
  }

  void _pickByCode(String key) {
    final found = _all.where((i) => _matchesCode(i, key));
    if (found.isNotEmpty) {
      _select(found.first);
    } else {
      _notAvailable(key);
    }
  }

  static const _defaultMsg =
      'Not available: this item was not purchased, or is already sold.';

  /// Shows why the item cannot be used (sold, sent for sample / repair...).
  Future<void> _notAvailable(String key) async {
    setState(() {
      _item = null;
      _error = _defaultMsg;
    });
    try {
      final why = await StockOutwardRepository.unavailableReason(key,
          billType: widget.billType);
      if (mounted && why != null) setState(() => _error = why);
    } catch (_) {
      // Keep the default message.
    }
  }

  /// Enter key: an exact Item Code / Barcode (typed or scanned) picks that
  /// item; otherwise the first match for the typed name is used.
  void _submit(String value) {
    final key = value.trim().toUpperCase();
    if (key.isEmpty) return;
    final exact = _all.where((i) => _matchesCode(i, key));
    if (exact.isNotEmpty) return _select(exact.first);
    final matches = _options(value);
    if (matches.length == 1) return _select(matches.first);
    if (matches.isEmpty) {
      _notAvailable(key);
      return;
    }
    setState(() {
      _item = null;
      _error = 'Several items match. Pick one from the list.';
    });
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

  /// Warns when the chosen piece weighs differently from the estimation.
  Future<void> _useItem(Map<String, dynamic> item) async {
    final est = widget.estimationNetWeight;
    final net = ((item['net_weight'] as num?) ?? 0).toDouble();
    if (est != null && est > 0 && (net - est).abs() > 0.1) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 44),
          title: const Text('Item does not match', textAlign: TextAlign.center),
          content: Text(
            'Estimation: ${widget.estimationItemName ?? ''}, net ${est.toStringAsFixed(3)} g.\n'
            'Stock item: ${item['item_code']} - ${item['item_name']}, net ${net.toStringAsFixed(3)} g.\n\n'
            'Stock will be reduced for the stock item. Is this the correct piece?',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('No, go back')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Yes, continue')),
          ],
        ),
      );
      if (go != true) return;
    }
    if (mounted) Navigator.pop(context, BillStockChoice(item));
  }

  /// Camera scan of the tag barcode (Item Code). Mobile only.
  Future<void> _scan() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (code == null || !mounted) return;
    _text.text = code.trim().toUpperCase();
    _submit(_text.text);
  }

  String _w(dynamic v) => ((v as num?)?.toDouble() ?? 0).toStringAsFixed(3);

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return AlertDialog(
      title: const Text('Stock item sold'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.lockCode
                    ? 'This estimation was made with the stock item below, so it cannot be '
                        'changed here. Stock is reduced when the bill is generated. '
                        'Ask the owner if a different piece is being sold.'
                    : 'Type the item name and pick the piece being sold (match the Item Code on the '
                        'jewellery tag). Stock is reduced when the bill is generated. For a manual '
                        'item that is not in stock, tick "Bill without stock item".',
              ),
              // Manual item (no stock item in the estimation): the bill can be
              // made without taking any stock.
              if (!widget.lockCode)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  value: _withoutStock,
                  title: const Text('Bill without stock item (manual item)'),
                  subtitle: const Text('No stock is reduced for this bill.'),
                  onChanged: (v) => setState(() {
                    _withoutStock = v ?? false;
                    if (_withoutStock) {
                      _item = null;
                      _error = null;
                      _text.clear();
                    }
                  }),
                ),
              const SizedBox(height: 10),
              if (_withoutStock)
                const SizedBox.shrink()
              else if (_loading)
                const Center(child: CircularProgressIndicator())
              else
                RawAutocomplete<Map<String, dynamic>>(
                  textEditingController: _text,
                  focusNode: _focus,
                  optionsBuilder: (v) => _options(v.text),
                  displayStringForOption: (i) => '${i['item_name']}',
                  onSelected: _select,
                  fieldViewBuilder: (context, controller, focusNode, onSubmit) {
                    return TextField(
                      controller: controller,
                      focusNode: focusNode,
                      readOnly: widget.lockCode,
                      decoration: InputDecoration(
                        labelText: 'Item Name',
                        hintText: 'Type item name or Item Code',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: (widget.lockCode || kIsWeb)
                            ? null
                            : IconButton(
                                tooltip: 'Scan with camera',
                                icon: const Icon(Icons.qr_code_scanner),
                                onPressed: _scan,
                              ),
                      ),
                      onChanged: (_) {
                        if (_item != null) setState(() => _item = null);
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
                          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 420),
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
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              if (item != null)
                Card(
                  child: ListTile(
                    title: Text('${item['item_name']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${item['category']} | ${StockRepository.purityLabel('${item['purity']}')}\n'
                        'Gross ${_w(item['gross_weight'])} g | Stone ${_w(item['stone_weight'])} g | Net ${_w(item['net_weight'])} g'),
                    isThreeLine: true,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _withoutStock
              ? () => Navigator.pop(context, const BillStockChoice(null, withoutStock: true))
              : item == null
                  ? null
                  : () => _useItem(item),
          child: Text(_withoutStock
              ? 'Generate Bill (without stock)'
              : 'Use this item & Generate'),
        ),
      ],
    );
  }
}
