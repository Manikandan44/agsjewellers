
import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';
import 'stock_inward_rules.dart';
import 'stock_movement.dart';

/// Purchase / Stock Inward, Stock Balance and Stock Ledger.
/// Every method is Super Admin only (AppPermission.stockManagement), checked
/// here in the data layer as well as in the screens.
class StockInwardRepository {
  StockInwardRepository._();

  /// Every Item Master item, for the item-name search boxes.
  static Future<List<Map<String, dynamic>>> listAllItems() async {
    AuthSession.requireAny(const [
      AppPermission.stockManagement,
      AppPermission.purchaseManagement,
      AppPermission.purchaseInward,
      AppPermission.manualInward,
    ]);
    final db = await AgsLocalStorage.database;
    return db.query('item_master', orderBy: 'item_name, item_code');
  }

  /// Finds an existing Item Master record by Item Code or Barcode value.
  /// Purchases can only be made against existing items, so a purchase never
  /// creates an Item Master record.
  static Future<Map<String, dynamic>?> findItem(String codeOrBarcode) async {
    AuthSession.requireAny(const [
      AppPermission.stockManagement,
      AppPermission.purchaseManagement,
      AppPermission.purchaseInward,
      AppPermission.manualInward,
    ]);
    final key = codeOrBarcode.trim().toUpperCase();
    if (key.isEmpty) return null;
    final db = await AgsLocalStorage.database;
    final rows = await db.query(
      'item_master',
      where: 'UPPER(item_code) = ? OR UPPER(barcode_value) = ?',
      whereArgs: [key, key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Saves a purchase, adds it to the Stock Balance and writes a Stock Ledger
  /// entry, all in one transaction: either all three happen or none.
  static Future<int> savePurchase({
    required String supplierName,
    required String supplierInvoiceNo,
    required DateTime purchaseDate,
    required int itemId,
    required double grossWeight,
    required double stoneWeight,
    required int quantity,
    double? purchaseRate,
    String remarks = '',
  }) async {
    AuthSession.require(AppPermission.purchaseInward);
    final supplier = supplierName.trim();
    final invoice = supplierInvoiceNo.trim();
    if (supplier.isEmpty) throw ArgumentError('Supplier name is required.');
    if (invoice.isEmpty) {
      throw ArgumentError('Supplier invoice number is required.');
    }
    final today = DateTime.now();
    if (purchaseDate.isAfter(DateTime(today.year, today.month, today.day, 23, 59, 59))) {
      throw ArgumentError('Purchase date cannot be in the future.');
    }
    if (quantity <= 0) throw ArgumentError('Quantity must be at least 1.');
    if (grossWeight <= 0) {
      throw ArgumentError('Gross weight must be more than 0.');
    }
    if (stoneWeight < 0 || stoneWeight > grossWeight) {
      throw ArgumentError('Stone weight cannot be more than gross weight.');
    }
    if (purchaseRate != null && purchaseRate < 0) {
      throw ArgumentError('Purchase rate cannot be negative.');
    }
    final net = double.parse((grossWeight - stoneWeight).toStringAsFixed(3));
    final user = AuthSession.user;
    final now = DateTime.now().toIso8601String();
    final db = await AgsLocalStorage.database;

    return db.transaction((txn) async {
      final items =
          await txn.query('item_master', where: 'id = ?', whereArgs: [itemId]);
      if (items.isEmpty) {
        throw ArgumentError('Item not found in Item Master.');
      }
      final item = items.first;
      if ('${item['status']}' == 'INACTIVE') {
        throw ArgumentError('This item is inactive. Make it active first.');
      }
      // The same supplier invoice may not also be confirmed in the new
      // Purchase Management screen (would add the stock twice).
      final newBill = await txn.rawQuery('''
        SELECT b.purchase_no FROM purchase_bills b
        JOIN suppliers s ON s.id = b.supplier_id
        WHERE LOWER(s.name) = LOWER(?) AND b.normalized_invoice_no = ?
          AND b.status = 'CONFIRMED' LIMIT 1
      ''', [supplier, StockInwardRules.normalizeInvoice(invoice)]);
      if (newBill.isNotEmpty) {
        throw ArgumentError(
            'This supplier invoice is already confirmed in Purchase Management as ${newBill.first['purchase_no']}.');
      }
      final dup = await txn.rawQuery(
        'SELECT id FROM purchases WHERE LOWER(supplier_name) = LOWER(?) '
        'AND LOWER(supplier_invoice_no) = LOWER(?) AND item_id = ?',
        [supplier, invoice, itemId],
      );
      if (dup.isNotEmpty) {
        throw ArgumentError(
            'This item is already entered for this supplier invoice.');
      }

      final purchaseId = await txn.insert('purchases', {
        'supplier_name': supplier,
        'supplier_invoice_no': invoice,
        'purchase_date': purchaseDate.toIso8601String().substring(0, 10),
        'item_id': itemId,
        'item_code': item['item_code'],
        'item_name': item['item_name'],
        'category': item['category'],
        'purity': item['purity'],
        'gross_weight': grossWeight,
        'stone_weight': stoneWeight,
        'net_weight': net,
        'quantity': quantity,
        'purchase_rate': purchaseRate,
        'remarks': remarks.trim(),
        'created_by': user?.id,
        'created_by_name': user?.displayName,
        'created_at': now,
      });

      // Balance + ledger are written together by the one stock-movement
      // function, so they always agree.
      await StockMovement.apply(
        txn,
        itemId: itemId,
        txnType: 'INWARD',
        refType: 'PURCHASE',
        refId: purchaseId,
        dQty: quantity,
        dGross: grossWeight,
        dStone: stoneWeight,
        remarks: 'Supplier: $supplier, Invoice: $invoice',
      );
      return purchaseId;
    });
  }

  /// Current stock of every item that has had a stock movement.
  static Future<List<Map<String, dynamic>>> getBalances() async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT b.*, i.item_code, i.item_name, i.category, i.purity
      FROM stock_balance b
      JOIN item_master i ON i.id = b.item_id
      ORDER BY i.item_code
    ''');
  }

  /// Stock Ledger, newest first. Pass [itemId] to see one item only.
  static Future<List<Map<String, dynamic>>> getLedger({int? itemId}) async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.query(
      'stock_ledger',
      where: itemId == null ? null : 'item_id = ?',
      whereArgs: itemId == null ? null : [itemId],
      orderBy: 'id DESC',
    );
  }
}
