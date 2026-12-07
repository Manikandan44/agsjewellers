import 'package:sqflite/sqflite.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';
import '../stock/stock_inward_repository.dart';
import '../stock/stock_inward_rules.dart';
import '../stock/stock_movement.dart';
import 'purchase_calc.dart';

/// Readable text for an error shown in a SnackBar.
String purchaseErrorText(Object e) =>
    e is ArgumentError ? '${e.message}' : '$e';

class PurchaseLineInput {
  const PurchaseLineInput({required this.itemId, required this.rate});

  /// Weights are never entered here: they always come from Item Master.
  final int itemId;
  final double rate;
}

/// Purchase Management (Super Admin only, checked here as well as on screens).
/// Draft / pending purchases never touch stock. [confirm] adds every item to
/// Stock Balance + Stock Ledger through StockMovement.apply in ONE transaction.
class PurchaseRepository {
  PurchaseRepository._();

  static const draft = 'DRAFT';
  static const pending = 'PENDING_VERIFICATION';
  static const confirmed = 'CONFIRMED';
  static const cancelled = 'CANCELLED';

  static String normalizeInvoice(String s) => StockInwardRules.normalizeInvoice(s);

  /// Existing Item Master item by code / barcode. Never creates an item.
  static Future<Map<String, dynamic>?> findItem(String code) =>
      StockInwardRepository.findItem(code);

  /// Same lookup for the purchase screen, but also checks NOW that the item
  /// can still be stocked (not inactive / stocked / sold / in another draft).
  /// Throws [StockRuleException] with the reason.
  static Future<Map<String, dynamic>?> findItemForPurchase(String code,
      {int? exceptBillId}) async {
    final item = await StockInwardRepository.findItem(code);
    if (item == null) return null;
    final db = await AgsLocalStorage.database;
    await StockInwardRules.requireEligibleItem(db, item['id'] as int,
        exceptPurchaseId: exceptBillId);
    return item;
  }

  /// Item Master items that can still be purchased (same rule as
  /// [findItemForPurchase]) for the item-name search in the purchase screen.
  static Future<List<Map<String, dynamic>>> listItemsForPurchase(
      {int? exceptBillId}) async {
    AuthSession.require(AppPermission.purchaseManagement);
    final db = await AgsLocalStorage.database;
    final rows = await db.query('item_master', orderBy: 'item_code');
    final eligible = <Map<String, dynamic>>[];
    for (final row in rows) {
      try {
        await StockInwardRules.requireEligibleItem(db, row['id'] as int,
            exceptPurchaseId: exceptBillId);
        eligible.add(row);
      } catch (_) {
        // Not eligible (stocked, sold, inactive, in another draft): skip.
      }
    }
    return eligible;
  }

  /// Saves a DRAFT (or PENDING_VERIFICATION when [sendForVerification]).
  /// Stock is never touched here.
  static Future<int> save({
    int? billId,
    required int supplierId,
    required String invoiceNo,
    required DateTime invoiceDate,
    required String? rateBasis,
    required String? gstMode,
    double gstPercent = 0,
    required List<PurchaseLineInput> lines,
    String remarks = '',
    bool sendForVerification = false,
  }) async {
    AuthSession.require(AppPermission.purchaseManagement);
    final db = await AgsLocalStorage.database;
    return db.transaction((txn) => _saveTxn(txn,
        billId: billId,
        supplierId: supplierId,
        invoiceNo: invoiceNo,
        invoiceDate: invoiceDate,
        rateBasis: rateBasis,
        gstMode: gstMode,
        gstPercent: gstPercent,
        lines: lines,
        remarks: remarks,
        status: sendForVerification ? pending : draft));
  }

  /// Confirm Purchase from the entry screen: save + confirm in ONE
  /// transaction. If confirming fails, nothing (not even the draft) is saved.
  static Future<int> saveAndConfirm({
    int? billId,
    required int supplierId,
    required String invoiceNo,
    required DateTime invoiceDate,
    required String? rateBasis,
    required String? gstMode,
    double gstPercent = 0,
    required List<PurchaseLineInput> lines,
    String remarks = '',
  }) async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.transaction((txn) async {
      final id = await _saveTxn(txn,
          billId: billId,
          supplierId: supplierId,
          invoiceNo: invoiceNo,
          invoiceDate: invoiceDate,
          rateBasis: rateBasis,
          gstMode: gstMode,
          gstPercent: gstPercent,
          lines: lines,
          remarks: remarks,
          status: pending);
      await _confirmTxn(txn, id);
      return id;
    });
  }

  static Future<int> _saveTxn(
    DatabaseExecutor txn, {
    int? billId,
    required int supplierId,
    required String invoiceNo,
    required DateTime invoiceDate,
    required String? rateBasis,
    required String? gstMode,
    required double gstPercent,
    required List<PurchaseLineInput> lines,
    required String remarks,
    required String status,
  }) async {
    final invoice = invoiceNo.trim();
    final normalized = normalizeInvoice(invoice);
    if (invoice.isEmpty || normalized.isEmpty) {
      throw ArgumentError('Supplier invoice number is required.');
    }
    final today = DateTime.now();
    if (invoiceDate.isAfter(DateTime(today.year, today.month, today.day, 23, 59, 59))) {
      throw ArgumentError('Invoice date cannot be in the future.');
    }
    if (rateBasis == null || !PurchaseCalc.basisLabels.containsKey(rateBasis)) {
      throw ArgumentError('Select the purchase rate basis.');
    }
    if (gstMode == null || !PurchaseCalc.gstLabels.containsKey(gstMode)) {
      throw ArgumentError('Select the GST option.');
    }
    final pct = gstMode == PurchaseCalc.gstNone ? 0.0 : gstPercent;
    if (gstMode != PurchaseCalc.gstNone && (pct <= 0 || pct > 100)) {
      throw ArgumentError('Enter the GST % (more than 0, up to 100).');
    }
    if (lines.isEmpty) throw ArgumentError('Add at least one item.');
    if (lines.map((l) => l.itemId).toSet().length != lines.length) {
      throw ArgumentError('The same item is added twice.');
    }

    final user = AuthSession.user;
    final now = DateTime.now().toIso8601String();
    final sup =
        await txn.query('suppliers', where: 'id = ?', whereArgs: [supplierId]);
    if (sup.isEmpty) throw ArgumentError('Select a supplier.');
    if ((sup.first['is_active'] as int?) != 1) {
      throw ArgumentError('This supplier is inactive.');
    }
    final gstin = '${sup.first['gstin'] ?? ''}'.trim();
    if (gstMode != PurchaseCalc.gstNone && gstin.isEmpty) {
      throw ArgumentError(
          'This supplier has no GSTIN. Choose "No GST" or add the GSTIN first.');
    }
    await _rejectDuplicateInvoice(
        txn, supplierId, '${sup.first['name']}', normalized, billId);

    final amounts = <double>[];
    final detailRows = <Map<String, Object?>>[];
    for (final l in lines) {
      if (l.rate < 0) throw ArgumentError('Rate cannot be negative.');
      final item = await StockInwardRules.requireEligibleItem(txn, l.itemId,
          exceptPurchaseId: billId);
      final w = StockInwardRules.weightsOf(item);
      final amount = PurchaseCalc.lineAmount(rateBasis, w.gross, w.stone, l.rate);
      amounts.add(amount);
      detailRows.add({
        'item_id': l.itemId,
        'item_code': item['item_code'],
        'item_name': item['item_name'],
        'category': item['category'],
        'purity': item['purity'],
        'gross_weight': w.gross,
        'stone_weight': w.stone,
        'net_weight': w.net,
        'rate': l.rate,
        'amount': amount,
      });
    }
    final t = PurchaseCalc.totals(amounts, gstMode, pct);
    final header = {
      'supplier_id': supplierId,
      'supplier_invoice_no': invoice,
      'normalized_invoice_no': normalized,
      'invoice_date': invoiceDate.toIso8601String().substring(0, 10),
      'rate_basis': rateBasis,
      'gst_mode': gstMode,
      'gst_percent': pct,
      'items_total': t.itemsTotal,
      'taxable_amount': t.taxable,
      'gst_amount': t.gst,
      'grand_total': t.grand,
      'status': status,
      'remarks': remarks.trim(),
    };

    int id;
    String action;
    if (billId != null) {
      final old =
          await txn.query('purchase_bills', where: 'id = ?', whereArgs: [billId]);
      if (old.isEmpty) throw ArgumentError('Purchase not found.');
      final st = '${old.first['status']}';
      if (st != draft && st != pending) {
        throw ArgumentError('A $st purchase cannot be edited.');
      }
      await txn.update('purchase_bills', header,
          where: 'id = ?', whereArgs: [billId]);
      await txn.delete('purchase_details',
          where: 'purchase_id = ?', whereArgs: [billId]);
      id = billId;
      action = 'EDITED';
    } else {
      final next = (await txn.rawQuery(
              'SELECT COALESCE(MAX(id), 0) + 1 AS n FROM purchase_bills'))
          .first['n'] as int;
      id = await txn.insert('purchase_bills', {
        ...header,
        'purchase_no': 'PUR-${next.toString().padLeft(4, '0')}',
        'created_by': user?.id,
        'created_by_name': user?.displayName,
        'created_at': now,
      });
      action = 'CREATED';
    }
    for (final d in detailRows) {
      await txn.insert('purchase_details', {...d, 'purchase_id': id});
    }
    await _audit(txn, id, action, status);
    return id;
  }

  /// Confirms a purchase: header, details, Stock Balance, Stock Ledger IN and
  /// audit are written in ONE transaction. Any failure rolls everything back.
  static Future<void> confirm(int billId) async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    await db.transaction((txn) => _confirmTxn(txn, billId));
  }

  static Future<void> _confirmTxn(DatabaseExecutor txn, int billId) async {
    final user = AuthSession.user;
    final now = DateTime.now().toIso8601String();
    final bills =
        await txn.query('purchase_bills', where: 'id = ?', whereArgs: [billId]);
    if (bills.isEmpty) throw ArgumentError('Purchase not found.');
    final bill = bills.first;
    final st = '${bill['status']}';
    if (st != draft && st != pending) {
      throw ArgumentError('This purchase is already $st.');
    }
    final sup = await txn
        .query('suppliers', where: 'id = ?', whereArgs: [bill['supplier_id']]);
    if (sup.isEmpty || (sup.first['is_active'] as int?) != 1) {
      throw ArgumentError('Supplier is missing or inactive.');
    }
    final normalized = '${bill['normalized_invoice_no']}';
    if (normalized.isEmpty) throw ArgumentError('Invoice number is required.');
    await _rejectDuplicateInvoice(txn, bill['supplier_id'] as int,
        '${sup.first['name']}', normalized, billId);

    final lines = await txn.query('purchase_details',
        where: 'purchase_id = ?', whereArgs: [billId], orderBy: 'id');
    if (lines.isEmpty) throw ArgumentError('The purchase has no items.');

    final basis = '${bill['rate_basis']}';
    final amounts = <double>[];
    final seen = <int>{};
    for (final l in lines) {
      final itemId = l['item_id'] as int;
      if (!seen.add(itemId)) throw ArgumentError('The same item is added twice.');
      // The item must still be stockable (never stocked / sold before).
      final item = await StockInwardRules.requireEligibleItem(txn, itemId,
          checkPendingPurchases: false);
      final w = StockInwardRules.weightsOf(item);
      final gross = (l['gross_weight'] as num).toDouble();
      final stone = (l['stone_weight'] as num).toDouble();
      if ((gross - w.gross).abs() > 0.0005 || (stone - w.stone).abs() > 0.0005) {
        throw ArgumentError(
            'Weights of ${l['item_code']} changed in Item Master. Open the purchase and save it again.');
      }
      final amount = PurchaseCalc.lineAmount(
          basis, gross, stone, (l['rate'] as num).toDouble());
      if ((amount - (l['amount'] as num).toDouble()).abs() > 0.01) {
        throw ArgumentError('Amount of ${l['item_code']} does not match.');
      }
      amounts.add(amount);
    }
    final t = PurchaseCalc.totals(amounts, '${bill['gst_mode']}',
        (bill['gst_percent'] as num).toDouble());
    if ((t.grand - (bill['grand_total'] as num).toDouble()).abs() > 0.01) {
      throw ArgumentError('Grand total does not match the items.');
    }

    for (final l in lines) {
      await StockMovement.apply(
        txn,
        itemId: l['item_id'] as int,
        txnType: 'INWARD',
        refType: StockInwardRules.purchaseBill,
        refId: billId,
        dQty: 1,
        dGross: (l['gross_weight'] as num).toDouble(),
        dStone: (l['stone_weight'] as num).toDouble(),
        remarks:
            'Purchase ${bill['purchase_no']} | Supplier: ${sup.first['name']} | Invoice: ${bill['supplier_invoice_no']}',
      );
    }
    await txn.update(
      'purchase_bills',
      {
        'status': confirmed,
        'confirmed_by': user?.id,
        'confirmed_by_name': user?.displayName,
        'confirmed_at': now,
      },
      where: 'id = ?',
      whereArgs: [billId],
    );
    await _audit(txn, billId, 'CONFIRMED', confirmed);
  }

  /// Same supplier + same invoice number already CONFIRMED in Purchase
  /// Management, or already entered in the old Purchase / Inward screen.
  static Future<void> _rejectDuplicateInvoice(DatabaseExecutor txn,
      int supplierId, String supplierName, String normalized, int? exceptId) async {
    final dup = await txn.query('purchase_bills',
        columns: ['purchase_no'],
        where:
            "supplier_id = ? AND normalized_invoice_no = ? AND status = 'CONFIRMED' AND id <> ?",
        whereArgs: [supplierId, normalized, exceptId ?? -1]);
    if (dup.isNotEmpty) {
      throw ArgumentError(
          'This supplier invoice is already confirmed as ${dup.first['purchase_no']}.');
    }
    final old = await txn.query('purchases',
        columns: ['supplier_invoice_no'],
        where: 'LOWER(supplier_name) = LOWER(?)',
        whereArgs: [supplierName]);
    for (final r in old) {
      if (normalizeInvoice('${r['supplier_invoice_no']}') == normalized) {
        throw ArgumentError(
            'This supplier invoice was already entered in the old Purchase / Inward screen.');
      }
    }
  }

  static Future<void> _audit(
      DatabaseExecutor txn, int id, String action, String status) async {
    final user = AuthSession.user;
    await txn.insert('purchase_audit_history', {
      'purchase_id': id,
      'action': action,
      'status': status,
      'user_id': user?.id,
      'user_name': user?.displayName,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Purchases with supplier name and item totals, newest first.
  static Future<List<Map<String, dynamic>>> list({String? status}) async {
    AuthSession.require(AppPermission.purchaseManagement);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT b.*, s.name AS supplier_name,
        (SELECT COUNT(*) FROM purchase_details d WHERE d.purchase_id = b.id) AS item_count,
        (SELECT COALESCE(SUM(gross_weight), 0) FROM purchase_details d WHERE d.purchase_id = b.id) AS total_gross,
        (SELECT COALESCE(SUM(net_weight), 0) FROM purchase_details d WHERE d.purchase_id = b.id) AS total_net
      FROM purchase_bills b
      JOIN suppliers s ON s.id = b.supplier_id
      ${status == null ? '' : 'WHERE b.status = ?'}
      ORDER BY b.id DESC
    ''', status == null ? [] : [status]);
  }

  static Future<Map<String, dynamic>?> get(int id) async {
    AuthSession.require(AppPermission.purchaseManagement);
    final db = await AgsLocalStorage.database;
    final bills = await db.query('purchase_bills', where: 'id = ?', whereArgs: [id]);
    if (bills.isEmpty) return null;
    final lines = await db.query('purchase_details',
        where: 'purchase_id = ?', whereArgs: [id], orderBy: 'id');
    return {'bill': bills.first, 'lines': lines};
  }

  static Future<Map<String, num>> confirmedSummary() async {
    AuthSession.require(AppPermission.purchaseManagement);
    final db = await AgsLocalStorage.database;
    final r = (await db.rawQuery('''
      SELECT COUNT(DISTINCT b.id) AS bills,
             COALESCE(SUM(d.gross_weight), 0) AS gross,
             COALESCE(SUM(d.net_weight), 0) AS net
      FROM purchase_bills b LEFT JOIN purchase_details d ON d.purchase_id = b.id
      WHERE b.status = 'CONFIRMED'
    ''')).first;
    final total = (await db.rawQuery(
            "SELECT COALESCE(SUM(grand_total), 0) AS t FROM purchase_bills WHERE status = 'CONFIRMED'"))
        .first['t'] as num;
    return {
      'bills': r['bills'] as num,
      'gross': r['gross'] as num,
      'net': r['net'] as num,
      'total': total,
    };
  }
}
