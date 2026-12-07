import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';
import 'stock_inward_repository.dart';
import 'stock_inward_rules.dart';
import 'stock_movement.dart';

/// Opening Stock and Manual Stock Inward (Super Admin only, checked here in
/// the data layer). Both go through [StockMovement.apply]. A confirmed entry
/// is never edited or deleted. Weights always come from Item Master and
/// quantity is always 1.
class StockInwardEntryRepository {
  StockInwardEntryRepository._();

  static const opening = StockInwardRules.opening;
  static const manual = StockInwardRules.manual;
  static const _closedKey = 'opening_stock_closed';

  static Future<bool> isOpeningClosed() async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    final rows = await db
        .query('stock_settings', where: 'key = ?', whereArgs: [_closedKey]);
    return rows.isNotEmpty && '${rows.first['value']}' == '1';
  }

  /// Closes Opening Stock for good. There is no method to open it again.
  static Future<void> closeOpeningStock() async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    await db.transaction((txn) async {
      final has = await txn.query('stock_settings',
          where: 'key = ?', whereArgs: [_closedKey]);
      if (has.isNotEmpty && '${has.first['value']}' == '1') return;
      final values = {
        'key': _closedKey,
        'value': '1',
        'updated_by': AuthSession.user?.displayName,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (has.isEmpty) {
        await txn.insert('stock_settings', values);
      } else {
        await txn.update('stock_settings', values,
            where: 'key = ?', whereArgs: [_closedKey]);
      }
    });
  }

  /// Item by code / barcode that may still be stocked (else throws a
  /// [StockRuleException] with the reason). Returns null if no such item.
  static Future<Map<String, dynamic>?> findItemForInward(String code) async {
    final item = await StockInwardRepository.findItem(code);
    if (item == null) return null;
    final db = await AgsLocalStorage.database;
    await StockInwardRules.requireEligibleItem(db, item['id'] as int);
    return item;
  }

  /// Item Master items that may still be stocked, for the "Choose from list"
  /// picker. Uses the same rule as [findItemForInward], so an item that was
  /// already stocked (or is not allowed) is never listed.
  static Future<List<Map<String, dynamic>>> listItemsForInward() async {
    AuthSession.requireAny(const [AppPermission.stockManagement, AppPermission.manualInward]);
    final db = await AgsLocalStorage.database;
    final rows = await db.query('item_master', orderBy: 'item_code');
    final eligible = <Map<String, dynamic>>[];
    for (final row in rows) {
      try {
        await StockInwardRules.requireEligibleItem(db, row['id'] as int);
        eligible.add(row);
      } catch (_) {
        // Not eligible: leave it out of the list.
      }
    }
    return eligible;
  }

  /// Confirms one entry with one or more items, all in ONE transaction: the
  /// entry, its items, Stock Balance and Stock Ledger IN rows are saved
  /// together or not at all.
  static Future<int> confirm({
    required String type,
    DateTime? date,
    String remarks = '',
    required List<int> itemIds,
  }) async {
    AuthSession.requireAny(const [AppPermission.stockManagement, AppPermission.manualInward]);
    if (type != opening && type != manual) {
      throw ArgumentError('Unknown inward type.');
    }
    final note = remarks.trim();
    if (type == manual && note.isEmpty) {
      throw ArgumentError('Remarks are required for Manual Stock Inward.');
    }
    if (itemIds.isEmpty) throw ArgumentError('Add at least one item.');
    if (itemIds.toSet().length != itemIds.length) {
      throw ArgumentError('The same item is added twice.');
    }
    final today = DateTime.now();
    final todayDay = DateTime(today.year, today.month, today.day);
    // Manual inward is always dated today; opening stock may be dated earlier.
    final entryDate = type == manual ? todayDay : (date ?? todayDay);
    if (entryDate.isAfter(DateTime(today.year, today.month, today.day, 23, 59, 59))) {
      throw ArgumentError('Date cannot be in the future.');
    }
    final user = AuthSession.user;
    final now = DateTime.now().toIso8601String();
    final db = await AgsLocalStorage.database;

    return db.transaction((txn) async {
      if (type == opening) {
        final closed = await txn.query('stock_settings',
            where: 'key = ?', whereArgs: [_closedKey]);
        if (closed.isNotEmpty && '${closed.first['value']}' == '1') {
          throw ArgumentError(
              'Opening Stock is closed. Use Manual Stock Inward for new stock.');
        }
      }
      final prefix = type == opening ? 'OPS' : 'MIN';
      final next = (await txn.rawQuery(
              'SELECT COALESCE(MAX(id), 0) + 1 AS n FROM stock_inward_entries WHERE entry_type = ?',
              [type]))
          .first['n'] as int;
      final entryNo = '$prefix-${next.toString().padLeft(4, '0')}';
      final entryId = await txn.insert('stock_inward_entries', {
        'entry_no': entryNo,
        'entry_type': type,
        'entry_date': entryDate.toIso8601String().substring(0, 10),
        'remarks': note,
        'status': 'CONFIRMED',
        'created_by': user?.id,
        'created_by_name': user?.displayName,
        'created_at': now,
      });
      for (final itemId in itemIds) {
        final item = await StockInwardRules.requireEligibleItem(txn, itemId);
        final w = StockInwardRules.weightsOf(item);
        await txn.insert('stock_inward_entry_items', {
          'entry_id': entryId,
          'item_id': itemId,
          'item_code': item['item_code'],
          'gross_weight': w.gross,
          'stone_weight': w.stone,
          'net_weight': w.net,
        });
        await StockMovement.apply(
          txn,
          itemId: itemId,
          txnType: 'INWARD',
          refType: type,
          refId: entryId,
          dQty: 1,
          dGross: w.gross,
          dStone: w.stone,
          remarks: '${type == opening ? 'Opening stock' : 'Manual inward'} $entryNo'
              '${note.isEmpty ? '' : ' | $note'}',
        );
      }
      return entryId;
    });
  }

  static Future<List<Map<String, dynamic>>> listEntries({String? type}) async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT e.*, (SELECT COUNT(*) FROM stock_inward_entry_items i WHERE i.entry_id = e.id) AS item_count
      FROM stock_inward_entries e
      ${type == null ? '' : 'WHERE e.entry_type = ?'}
      ORDER BY e.id DESC
    ''', type == null ? [] : [type]);
  }

  static Future<List<Map<String, dynamic>>> entryItems(int entryId) async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.query('stock_inward_entry_items',
        where: 'entry_id = ?', whereArgs: [entryId], orderBy: 'id');
  }
}
