import 'package:sqflite/sqflite.dart';

import '../../core/auth/auth_session.dart';

/// The ONE place that changes Stock Balance. Every change (purchase, outward,
/// bill sale, adjustment) goes through [apply], which updates `stock_balance`
/// and writes the matching `stock_ledger` row, so balance and ledger can never
/// disagree. It must be called inside a database transaction and does no
/// permission check itself: the caller (purchase / outward / adjustment
/// repository, or saveBill) checks permissions first.
class StockMovement {
  StockMovement._();

  static const _tolerance = 0.0005;

  static double r3(double v) => double.parse(v.toStringAsFixed(3));

  /// Applies signed changes. Positive = stock in, negative = stock out.
  /// Throws [ArgumentError] (and so rolls the transaction back) when the
  /// result would be negative, or when no pieces remain but weight does.
  static Future<void> apply(
    DatabaseExecutor txn, {
    required int itemId,
    required String txnType,
    required String refType,
    int? refId,
    required int dQty,
    required double dGross,
    required double dStone,
    String? remarks,
  }) async {
    final items = await txn.query('item_master',
        columns: ['item_code'], where: 'id = ?', whereArgs: [itemId]);
    if (items.isEmpty) throw ArgumentError('Item not found in Item Master.');
    final code = '${items.first['item_code']}';

    final rows = await txn
        .query('stock_balance', where: 'item_id = ?', whereArgs: [itemId]);
    int oldQty = 0;
    double oldGross = 0, oldStone = 0;
    if (rows.isNotEmpty) {
      oldQty = (rows.first['quantity'] as num).toInt();
      oldGross = (rows.first['gross_weight'] as num).toDouble();
      oldStone = (rows.first['stone_weight'] as num).toDouble();
    }

    final newQty = oldQty + dQty;
    var newGross = r3(oldGross + dGross);
    var newStone = r3(oldStone + dStone);
    var newNet = r3(newGross - newStone);

    if (newQty < 0) {
      throw ArgumentError('Not enough stock. Available quantity: $oldQty.');
    }
    if (newGross < -_tolerance || newStone < -_tolerance || newNet < -_tolerance) {
      throw ArgumentError('Weight cannot be more than the available stock weight.');
    }
    if (newQty == 0) {
      if (newGross.abs() > _tolerance || newStone.abs() > _tolerance) {
        throw ArgumentError(
            'No pieces would remain, so the weights must match the remaining stock weight exactly.');
      }
      newGross = 0;
      newStone = 0;
      newNet = 0;
    }

    final dNet = r3(dGross - dStone);
    double pos(double v) => v > 0 ? v : 0;
    double neg(double v) => v < 0 ? -v : 0;
    final now = DateTime.now().toIso8601String();
    final user = AuthSession.user;

    await txn.insert(
      'stock_balance',
      {
        'item_id': itemId,
        'quantity': newQty,
        'gross_weight': newGross,
        'stone_weight': newStone,
        'net_weight': newNet,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    await txn.insert('stock_ledger', {
      'item_id': itemId,
      'item_code': code,
      'txn_type': txnType,
      'ref_type': refType,
      'ref_id': refId,
      'qty_in': dQty > 0 ? dQty : 0,
      'qty_out': dQty < 0 ? -dQty : 0,
      'gross_weight_in': pos(dGross),
      'gross_weight_out': neg(dGross),
      'stone_weight_in': pos(dStone),
      'stone_weight_out': neg(dStone),
      'net_weight_in': pos(dNet),
      'net_weight_out': neg(dNet),
      'balance_qty': newQty,
      'balance_net_weight': newNet,
      'remarks': remarks,
      'created_by': user?.id,
      'created_by_name': user?.displayName,
      'created_at': now,
    });
  }

  /// Current balance of one item inside a transaction (zeros if none).
  static Future<Map<String, num>> balanceOf(
      DatabaseExecutor txn, int itemId) async {
    final rows = await txn
        .query('stock_balance', where: 'item_id = ?', whereArgs: [itemId]);
    if (rows.isEmpty) {
      return {'quantity': 0, 'gross_weight': 0, 'stone_weight': 0, 'net_weight': 0};
    }
    return {
      'quantity': rows.first['quantity'] as num,
      'gross_weight': rows.first['gross_weight'] as num,
      'stone_weight': rows.first['stone_weight'] as num,
      'net_weight': rows.first['net_weight'] as num,
    };
  }
}
