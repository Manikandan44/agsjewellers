import 'package:sqflite/sqflite.dart';

/// A stock rule was broken (shown to the user as plain text).
class StockRuleException implements Exception {
  const StockRuleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Rules shared by every way of bringing a jewellery piece into stock
/// (Supplier Purchase, Opening Stock, Manual Stock Inward), so they cannot
/// drift apart. One Item Code = one piece = quantity 1, stocked only once.
class StockInwardRules {
  StockInwardRules._();

  static const opening = 'OPENING_STOCK';
  static const manual = 'MANUAL_INWARD';
  static const purchaseBill = 'PURCHASE_BILL';
  static const oldPurchase = 'PURCHASE';

  /// Normal form of an invoice number: letters and digits only, upper case.
  static String normalizeInvoice(String s) =>
      s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Readable name of a ledger `ref_type`.
  static String sourceLabel(String? refType) {
    switch (refType) {
      case opening:
        return 'Opening Stock';
      case manual:
        return 'Manual Inward';
      case purchaseBill:
        return 'Supplier Purchase';
      case oldPurchase:
        return 'Purchase (old screen)';
      case 'BILL':
        return 'Bill sale';
      case 'OUTWARD':
        return 'Manual Outward';
      case 'ADJUSTMENT':
        return 'Adjustment';
      default:
        return refType ?? '-';
    }
  }

  static Future<bool> _exists(
          DatabaseExecutor db, String sql, List<Object?> args) async =>
      (await db.rawQuery(sql, args)).isNotEmpty;

  /// Returns the Item Master row if the item may be stocked now. Throws
  /// [StockRuleException] when it is missing, inactive, or has ANY earlier
  /// stock record (stocked before, sold, adjusted, or in an old purchase).
  /// [checkPendingPurchases]: also refuse an item that sits in another draft /
  /// pending purchase bill ([exceptPurchaseId] is the bill being worked on).
  static Future<Map<String, Object?>> requireEligibleItem(
    DatabaseExecutor db,
    int itemId, {
    bool checkPendingPurchases = true,
    int? exceptPurchaseId,
  }) async {
    final items =
        await db.query('item_master', where: 'id = ?', whereArgs: [itemId]);
    if (items.isEmpty) {
      throw const StockRuleException('Item not found in Item Master.');
    }
    final item = items.first;
    final code = '${item['item_code']}';
    if ('${item['status']}' == 'INACTIVE') {
      throw StockRuleException('$code is inactive.');
    }
    final a = [itemId];
    final moved = await _exists(db, 'SELECT 1 FROM stock_ledger WHERE item_id = ? LIMIT 1', a) ||
        await _exists(db, 'SELECT 1 FROM stock_balance WHERE item_id = ? LIMIT 1', a) ||
        await _exists(db, 'SELECT 1 FROM stock_outward WHERE item_id = ? LIMIT 1', a) ||
        await _exists(db, 'SELECT 1 FROM stock_adjustments WHERE item_id = ? LIMIT 1', a) ||
        await _exists(db, 'SELECT 1 FROM purchases WHERE item_id = ? LIMIT 1', a) ||
        await _exists(db, 'SELECT 1 FROM stock_inward_entry_items WHERE item_id = ? LIMIT 1', a);
    if (moved) {
      throw StockRuleException(
          '$code already has a stock record (stocked or sold before). '
          'Each jewellery piece can be stocked only once - use a new Item Code.');
    }
    if (checkPendingPurchases) {
      final pending = await db.rawQuery('''
        SELECT b.purchase_no FROM purchase_details d
        JOIN purchase_bills b ON b.id = d.purchase_id
        WHERE d.item_id = ? AND b.status IN ('DRAFT', 'PENDING_VERIFICATION')
          AND b.id <> ? LIMIT 1
      ''', [itemId, exceptPurchaseId ?? -1]);
      if (pending.isNotEmpty) {
        throw StockRuleException(
            '$code is already in purchase ${pending.first['purchase_no']} (not confirmed yet).');
      }
    }
    return item;
  }

  /// Gross / stone / net of an item exactly as in Item Master (never edited
  /// during inward). Throws if they are not usable.
  static ({double gross, double stone, double net}) weightsOf(
      Map<String, Object?> item) {
    final gross = ((item['gross_weight'] as num?) ?? 0).toDouble();
    final stone = ((item['stone_weight'] as num?) ?? 0).toDouble();
    if (gross <= 0) {
      throw StockRuleException(
          '${item['item_code']} has no gross weight in Item Master.');
    }
    if (stone < 0 || stone > gross) {
      throw StockRuleException(
          '${item['item_code']} has an invalid stone weight in Item Master.');
    }
    return (
      gross: gross,
      stone: stone,
      net: double.parse((gross - stone).toStringAsFixed(3)),
    );
  }
}
