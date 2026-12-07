import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';

/// Read-only stock reports (Super Admin only).
class StockReportRepository {
  StockReportRepository._();

  static String _d(DateTime d) => d.toIso8601String().substring(0, 10);

  /// Current stock of every item with a balance (as of now).
  static Future<List<Map<String, dynamic>>> currentStock() async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT i.item_code, i.item_name, i.category, i.purity,
             b.quantity, b.gross_weight, b.stone_weight, b.net_weight
      FROM stock_balance b JOIN item_master i ON i.id = b.item_id
      ORDER BY i.item_code
    ''');
  }

  /// Period summary per item from the Stock Ledger:
  /// Opening (before [from]) + Inward - Outward (from..to) = Closing (at [to]).
  /// Quantity (pieces) and net weight (grams) are kept separate.
  static Future<List<Map<String, dynamic>>> periodSummary(DateTime from, DateTime to) async {
    AuthSession.requireAny(const [AppPermission.stockManagement, AppPermission.stockReports]);
    final db = await AgsLocalStorage.database;
    final f = _d(from), t = _d(to);
    return db.rawQuery('''
      SELECT i.item_code, i.item_name, i.category,
        SUM(CASE WHEN SUBSTR(l.created_at,1,10) < ? THEN l.qty_in - l.qty_out ELSE 0 END) AS open_qty,
        SUM(CASE WHEN SUBSTR(l.created_at,1,10) < ? THEN l.net_weight_in - l.net_weight_out ELSE 0 END) AS open_net,
        SUM(CASE WHEN SUBSTR(l.created_at,1,10) BETWEEN ? AND ? THEN l.qty_in ELSE 0 END) AS in_qty,
        SUM(CASE WHEN SUBSTR(l.created_at,1,10) BETWEEN ? AND ? THEN l.net_weight_in ELSE 0 END) AS in_net,
        SUM(CASE WHEN SUBSTR(l.created_at,1,10) BETWEEN ? AND ? THEN l.qty_out ELSE 0 END) AS out_qty,
        SUM(CASE WHEN SUBSTR(l.created_at,1,10) BETWEEN ? AND ? THEN l.net_weight_out ELSE 0 END) AS out_net
      FROM stock_ledger l JOIN item_master i ON i.id = l.item_id
      WHERE SUBSTR(l.created_at,1,10) <= ?
      GROUP BY l.item_id ORDER BY i.item_code
    ''', [f, f, f, t, f, t, f, t, f, t, t]);
  }

  static Future<List<Map<String, dynamic>>> _grouped(String column) async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT i.$column AS label, COUNT(*) AS items,
             SUM(b.quantity) AS quantity, SUM(b.gross_weight) AS gross_weight,
             SUM(b.stone_weight) AS stone_weight, SUM(b.net_weight) AS net_weight
      FROM stock_balance b JOIN item_master i ON i.id = b.item_id
      GROUP BY i.$column ORDER BY i.$column
    ''');
  }

  static Future<List<Map<String, dynamic>>> byCategory() => _grouped('category');
  static Future<List<Map<String, dynamic>>> byPurity() => _grouped('purity');

  /// Supplier purchases: the old Purchase / Inward screen rows plus CONFIRMED
  /// Purchase Management bills. They live in different tables, so no row is
  /// counted twice. Opening Stock / Manual Inward are not purchases (see
  /// [inward]).
  static Future<List<Map<String, dynamic>>> purchases(DateTime from, DateTime to) async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT purchase_date, item_code, supplier_name, supplier_invoice_no,
             quantity, gross_weight, stone_weight, net_weight,
             'Purchase (old screen)' AS source, '' AS ref_no
      FROM purchases WHERE purchase_date BETWEEN ? AND ?
      UNION ALL
      SELECT b.invoice_date, d.item_code, s.name, b.supplier_invoice_no,
             1, d.gross_weight, d.stone_weight, d.net_weight,
             'Supplier Purchase', b.purchase_no
      FROM purchase_bills b
      JOIN purchase_details d ON d.purchase_id = b.id
      JOIN suppliers s ON s.id = b.supplier_id
      WHERE b.status = 'CONFIRMED' AND b.invoice_date BETWEEN ? AND ?
      ORDER BY purchase_date DESC
    ''', [_d(from), _d(to), _d(from), _d(to)]);
  }

  /// Every stock inward from the Stock Ledger (the single source of truth):
  /// old purchase screen, Supplier Purchase, Opening Stock, Manual Inward.
  static Future<List<Map<String, dynamic>>> inward(DateTime from, DateTime to) async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT created_at, item_code, ref_type, ref_id, remarks,
             qty_in AS quantity, gross_weight_in AS gross_weight,
             stone_weight_in AS stone_weight, net_weight_in AS net_weight
      FROM stock_ledger
      WHERE ref_type IN ('PURCHASE', 'PURCHASE_BILL', 'OPENING_STOCK', 'MANUAL_INWARD')
        AND qty_in > 0 AND SUBSTR(created_at, 1, 10) BETWEEN ? AND ?
      ORDER BY id DESC
    ''', [_d(from), _d(to)]);
  }

  static Future<List<Map<String, dynamic>>> outwards(DateTime from, DateTime to) async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.query('stock_outward',
        where: 'outward_date BETWEEN ? AND ?',
        whereArgs: [_d(from), _d(to)],
        orderBy: 'outward_date DESC, id DESC');
  }

  static Future<List<Map<String, dynamic>>> ledger(DateTime from, DateTime to) async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.query('stock_ledger',
        where: 'SUBSTR(created_at, 1, 10) BETWEEN ? AND ?',
        whereArgs: [_d(from), _d(to)],
        orderBy: 'id DESC');
  }

  /// Items whose Stock Balance does not equal the sum of their ledger
  /// entries. An empty list means balance and ledger reconcile.
  static Future<List<Map<String, dynamic>>> reconcile() async {
    AuthSession.require(AppPermission.stockReports);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT i.item_code,
             COALESCE(b.quantity, 0) AS balance_qty,
             COALESCE(b.net_weight, 0) AS balance_net,
             COALESCE(l.qty, 0) AS ledger_qty,
             COALESCE(l.net, 0) AS ledger_net
      FROM item_master i
      LEFT JOIN stock_balance b ON b.item_id = i.id
      LEFT JOIN (
        SELECT item_id, SUM(qty_in - qty_out) AS qty,
               SUM(net_weight_in - net_weight_out) AS net
        FROM stock_ledger GROUP BY item_id
      ) l ON l.item_id = i.id
      WHERE b.item_id IS NOT NULL OR l.item_id IS NOT NULL
    ''').then((rows) => [
          for (final r in rows)
            if ((r['balance_qty'] as num) != (r['ledger_qty'] as num) ||
                ((r['balance_net'] as num) - (r['ledger_net'] as num)).abs() > 0.002)
              r
        ]);
  }
}
