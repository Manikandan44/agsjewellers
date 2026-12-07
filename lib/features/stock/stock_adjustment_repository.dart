import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';
import 'stock_movement.dart';

/// Stock Adjustments (Super Admin only). Each adjustment is saved in
/// `stock_adjustments` AND applied through [StockMovement.apply], which writes
/// the ledger entry. Adjustments are never edited or deleted, so the history
/// is a complete audit trail.
class StockAdjustmentRepository {
  StockAdjustmentRepository._();

  static const increaseReasons = [
    'Opening stock',
    'Found in physical count',
    'Entry correction',
    'Returned by customer',
    'Other',
  ];
  static const decreaseReasons = [
    'Lost / missing',
    'Damaged',
    'Found short in physical count',
    'Entry correction',
    'Other',
  ];

  static Future<int> save({
    required int itemId,
    required bool increase,
    required int quantity,
    required double grossWeight,
    required double stoneWeight,
    required String reason,
    String remarks = '',
    required bool confirmed,
  }) async {
    AuthSession.require(AppPermission.stockManagement);
    final allowed = increase ? increaseReasons : decreaseReasons;
    if (!allowed.contains(reason)) {
      throw ArgumentError('Select the reason for this adjustment.');
    }
    if (reason == 'Other' && remarks.trim().isEmpty) {
      throw ArgumentError('Remarks are required when the reason is "Other".');
    }
    if (!confirmed) throw ArgumentError('Please confirm the adjustment.');
    if (quantity < 0) throw ArgumentError('Quantity cannot be negative.');
    if (grossWeight < 0 || stoneWeight < 0 || stoneWeight > grossWeight) {
      throw ArgumentError('Check the weights: stone cannot be more than gross.');
    }
    if (quantity == 0 && grossWeight == 0) {
      throw ArgumentError('Enter a quantity or a weight to adjust.');
    }
    final sign = increase ? 1 : -1;
    final user = AuthSession.user;
    final db = await AgsLocalStorage.database;

    return db.transaction((txn) async {
      final items =
          await txn.query('item_master', where: 'id = ?', whereArgs: [itemId]);
      if (items.isEmpty) throw ArgumentError('Item not found in Item Master.');
      final item = items.first;
      final now = DateTime.now().toIso8601String();
      final id = await txn.insert('stock_adjustments', {
        'adjustment_date': now.substring(0, 10),
        'item_id': itemId,
        'item_code': item['item_code'],
        'item_name': item['item_name'],
        'direction': increase ? 'INCREASE' : 'DECREASE',
        'quantity': quantity,
        'gross_weight': grossWeight,
        'stone_weight': stoneWeight,
        'net_weight': StockMovement.r3(grossWeight - stoneWeight),
        'reason': reason,
        'remarks': remarks.trim(),
        'created_by': user?.id,
        'created_by_name': user?.displayName,
        'created_at': now,
      });
      await StockMovement.apply(
        txn,
        itemId: itemId,
        txnType: increase ? 'ADJ_INCREASE' : 'ADJ_DECREASE',
        refType: 'ADJUSTMENT',
        refId: id,
        dQty: sign * quantity,
        dGross: sign * grossWeight,
        dStone: sign * stoneWeight,
        remarks: '$reason${remarks.trim().isEmpty ? '' : ' - ${remarks.trim()}'}',
      );
      return id;
    });
  }

  static Future<List<Map<String, dynamic>>> history() async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.query('stock_adjustments', orderBy: 'id DESC');
  }
}
