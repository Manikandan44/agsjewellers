import 'package:sqflite/sqflite.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';
import 'stock_movement.dart';

/// Stock Outward. Manual outward is Super Admin only; a bill sale uses
/// [recordBillSale] from inside the bill's own transaction.
/// Shown as plain text when an item cannot be used because it is out.
class StockUnavailableException implements Exception {
  const StockUnavailableException(this.message);
  final String message;
  @override
  String toString() => message;
}

class StockOutwardRepository {
  StockOutwardRepository._();

  static const reasons = [
    'Sale (without bill)',
    'Sent for repair / polish',
    'Sent for sample',
    'Return to supplier',
    'Melting / scrap',
    'Gift / sample',
    'Other',
  ];

  /// Reasons Admin may use (owner not available): sample or repair only.
  static const adminReasons = [
    'Sent for sample',
    'Sent for repair / polish',
  ];

  /// Owner (stock management) gets every reason; Admin only [adminReasons].
  static List<String> reasonsForUser() =>
      AuthSession.can(AppPermission.stockManagement) ? reasons : adminReasons;

  static void _requireOutward() {
    if (!AuthSession.can(AppPermission.stockManagement) &&
        !AuthSession.can(AppPermission.sampleOutward)) {
      throw const PermissionDeniedException(AppPermission.sampleOutward);
    }
  }

  static const _itemWithBalanceSql = '''
    SELECT i.*, b.quantity AS available_qty, b.gross_weight AS available_gross,
           b.stone_weight AS available_stone, b.net_weight AS available_net
    FROM item_master i
    JOIN stock_balance b ON b.item_id = i.id
    WHERE (UPPER(i.item_code) = ? OR UPPER(i.barcode_value) = ?)
      AND b.quantity > 0
    LIMIT 1
  ''';

  /// Item with available stock, for the Outward screen (Super Admin).
  static Future<Map<String, dynamic>?> findAvailable(String codeOrBarcode) async {
    _requireOutward();
    return _find(codeOrBarcode);
  }

  /// Items with available stock, for the Outward screen's item-name search.
  static Future<List<Map<String, dynamic>>> listAvailable() async {
    _requireOutward();
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT i.*, b.quantity AS available_qty, b.gross_weight AS available_gross,
             b.stone_weight AS available_stone, b.net_weight AS available_net
      FROM item_master i
      JOIN stock_balance b ON b.item_id = i.id
      WHERE b.quantity > 0
      ORDER BY i.item_name, i.item_code
    ''');
  }

  /// Same lookup for the billing screen. Whoever may create a bill may look
  /// an item up; it only returns items that are purchased and still in stock.
  static Future<Map<String, dynamic>?> findAvailableForBilling(
      String codeOrBarcode,
      {String? billType}) async {
    _requireBillingLookup(billType);
    return _find(codeOrBarcode);
  }

  /// All items that are purchased and still in stock, for the bill's item
  /// search. Same rights as [findAvailableForBilling].
  static Future<List<Map<String, dynamic>>> listAvailableForBilling(
      {String? billType}) async {
    _requireBillingLookup(billType);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT i.*, b.quantity AS available_qty, b.gross_weight AS available_gross,
             b.stone_weight AS available_stone, b.net_weight AS available_net
      FROM item_master i
      JOIN stock_balance b ON b.item_id = i.id
      WHERE b.quantity > 0
      ORDER BY i.item_name, i.item_code
    ''');
  }

  static void _requireBillingLookup(String? billType) {
    // Needs the scan right AND the right to bill this type (GST Admin: GST only).
    final canBill = AuthSession.can(AppPermission.createBills) ||
        (billType != null
            ? AuthSession.can(BillType.permissionFor(billType))
            : AuthSession.can(AppPermission.gstBilling) ||
                AuthSession.can(AppPermission.nonGstBilling));
    if (!AuthSession.can(AppPermission.stockScan) || !canBill) {
      throw const PermissionDeniedException(AppPermission.stockScan);
    }
    if (billType != null &&
        AuthSession.can(AppPermission.gstBilling) &&
        !AuthSession.can(AppPermission.createBills) &&
        billType != BillType.gst) {
      throw const PermissionDeniedException(AppPermission.nonGstBilling);
    }
  }

  static Future<Map<String, dynamic>?> _find(String codeOrBarcode) async {
    final key = codeOrBarcode.trim().toUpperCase();
    if (key.isEmpty) return null;
    final db = await AgsLocalStorage.database;
    final rows = await db.rawQuery(_itemWithBalanceSql, [key, key]);
    return rows.isEmpty ? null : rows.first;
  }

  /// All outward entries, newest first (Super Admin).
  static Future<List<Map<String, dynamic>>> history() async {
    _requireOutward();
    final db = await AgsLocalStorage.database;
    return db.query('stock_outward', orderBy: 'id DESC');
  }

  /// Why an item is not available: sold on a bill, or out (sample, repair...)
  /// and not returned yet. Null when the item does not exist or is in stock.
  static Future<String?> unavailableReason(String codeOrBarcode,
      {String? billType}) async {
    _requireBillingLookup(billType);
    final key = codeOrBarcode.trim().toUpperCase();
    if (key.isEmpty) return null;
    final db = await AgsLocalStorage.database;
    final items = await db.rawQuery('''
      SELECT i.id, i.item_code, COALESCE(b.quantity, 0) AS qty
      FROM item_master i LEFT JOIN stock_balance b ON b.item_id = i.id
      WHERE UPPER(i.item_code) = ? OR UPPER(i.barcode_value) = ? LIMIT 1
    ''', [key, key]);
    if (items.isEmpty) return null;
    final item = items.first;
    if (((item['qty'] as num?) ?? 0) > 0) return null;
    final out = await db.query('stock_outward',
        where: 'item_id = ?',
        whereArgs: [item['id']],
        orderBy: 'id DESC',
        limit: 1);
    final code = item['item_code'];
    if (out.isEmpty) {
      return '$code is not in stock (not purchased / inwarded yet).';
    }
    final o = out.first;
    final date = '${o['outward_date']}';
    if ('${o['source']}' == 'BILL') {
      return '$code is already sold (bill on $date).';
    }
    final by = o['created_by_name'] == null ? '' : ', by ${o['created_by_name']}';
    return '$code is out: ${o['reason']} on $date (ref ${o['reference_no']}$by). '
        'It must be returned to stock first.';
  }

  /// Records an outward, updates the balance and writes the ledger entry in
  /// one transaction.
  static Future<int> saveOutward({
    required int itemId,
    required DateTime date,
    required String referenceNo,
    required String reason,
    required int quantity,
    required double grossWeight,
    required double stoneWeight,
    String remarks = '',
  }) async {
    _requireOutward();
    final ref = referenceNo.trim();
    if (ref.isEmpty) throw ArgumentError('Reference number is required.');
    if (!reasonsForUser().contains(reason)) throw ArgumentError('Select a reason.');
    final today = DateTime.now();
    if (date.isAfter(DateTime(today.year, today.month, today.day, 23, 59, 59))) {
      throw ArgumentError('Date cannot be in the future.');
    }
    if (quantity <= 0) throw ArgumentError('Quantity must be at least 1.');
    if (grossWeight <= 0) throw ArgumentError('Gross weight must be more than 0.');
    if (stoneWeight < 0 || stoneWeight > grossWeight) {
      throw ArgumentError('Stone weight cannot be more than gross weight.');
    }
    final net = StockMovement.r3(grossWeight - stoneWeight);
    final user = AuthSession.user;
    final db = await AgsLocalStorage.database;

    return db.transaction((txn) async {
      final id = await _insertOutward(
        txn,
        itemId: itemId,
        dateText: date.toIso8601String().substring(0, 10),
        referenceNo: ref,
        reason: reason,
        source: 'MANUAL',
        billId: null,
        quantity: quantity,
        gross: grossWeight,
        stone: stoneWeight,
        net: net,
        remarks: remarks.trim(),
        userId: user?.id,
        userName: user?.displayName,
      );
      return id;
    });
  }

  /// Sells [quantity] piece(s) of an item on a bill. Call it INSIDE the
  /// transaction that saves the bill: if anything here throws, the bill is
  /// rolled back too, and if the bill fails, nothing is taken from stock.
  /// If the whole remaining stock is sold, the exact remaining weights go out;
  /// otherwise the item's own weights x quantity.
  static Future<void> recordBillSale(
    DatabaseExecutor txn, {
    required int itemId,
    required int quantity,
    required int billId,
    required String invoiceNo,
    required String customerName,
  }) async {
    if (quantity <= 0) throw ArgumentError('Quantity must be at least 1.');
    final items =
        await txn.query('item_master', where: 'id = ?', whereArgs: [itemId]);
    if (items.isEmpty) throw ArgumentError('Item not found in Item Master.');
    final item = items.first;
    if ('${item['status']}' == 'INACTIVE') {
      throw ArgumentError('This item is inactive and cannot be sold.');
    }
    final bal = await StockMovement.balanceOf(txn, itemId);
    final available = bal['quantity']!.toInt();
    if (available < quantity) {
      throw ArgumentError(available == 0
          ? '${item['item_code']} is not available (sold out or never purchased).'
          : 'Only $available piece(s) of ${item['item_code']} available.');
    }
    double gross, stone;
    if (available == quantity) {
      gross = bal['gross_weight']!.toDouble();
      stone = bal['stone_weight']!.toDouble();
    } else {
      gross = StockMovement.r3(((item['gross_weight'] as num?) ?? 0).toDouble() * quantity);
      stone = StockMovement.r3(((item['stone_weight'] as num?) ?? 0).toDouble() * quantity);
    }
    final user = AuthSession.user;
    await _insertOutward(
      txn,
      itemId: itemId,
      dateText: DateTime.now().toIso8601String().substring(0, 10),
      referenceNo: invoiceNo,
      reason: 'Sale (bill) - $customerName',
      source: 'BILL',
      billId: billId,
      quantity: quantity,
      gross: gross,
      stone: stone,
      net: StockMovement.r3(gross - stone),
      remarks: 'Bill $invoiceNo',
      userId: user?.id,
      userName: user?.displayName,
    );
  }

  static Future<int> _insertOutward(
    DatabaseExecutor txn, {
    required int itemId,
    required String dateText,
    required String referenceNo,
    required String reason,
    required String source,
    required int? billId,
    required int quantity,
    required double gross,
    required double stone,
    required double net,
    required String remarks,
    required int? userId,
    required String? userName,
  }) async {
    final items =
        await txn.query('item_master', where: 'id = ?', whereArgs: [itemId]);
    if (items.isEmpty) throw ArgumentError('Item not found in Item Master.');
    final item = items.first;

    final dup = await txn.query('stock_outward',
        columns: ['id'],
        where: 'LOWER(reference_no) = LOWER(?) AND item_id = ?',
        whereArgs: [referenceNo, itemId]);
    if (dup.isNotEmpty) {
      throw ArgumentError(
          'Outward for ${item['item_code']} with reference "$referenceNo" is already recorded.');
    }

    final id = await txn.insert('stock_outward', {
      'outward_date': dateText,
      'reference_no': referenceNo,
      'reason': reason,
      'source': source,
      'bill_id': billId,
      'item_id': itemId,
      'item_code': item['item_code'],
      'item_name': item['item_name'],
      'quantity': quantity,
      'gross_weight': gross,
      'stone_weight': stone,
      'net_weight': net,
      'remarks': remarks,
      'created_by': userId,
      'created_by_name': userName,
      'created_at': DateTime.now().toIso8601String(),
    });

    await StockMovement.apply(
      txn,
      itemId: itemId,
      txnType: 'OUTWARD',
      refType: source == 'BILL' ? 'BILL' : 'OUTWARD',
      refId: id,
      dQty: -quantity,
      dGross: -gross,
      dStone: -stone,
      remarks: '$reason | Ref: $referenceNo',
    );
    return id;
  }
}
