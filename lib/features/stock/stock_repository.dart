import 'package:sqflite/sqflite.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';

/// Item categories and the letter used inside the Item Code.
class ItemCategory {
  const ItemCategory(this.name, this.letter);

  final String name;
  final String letter;

  static const chain = ItemCategory('Chain', 'C');
  static const necklace = ItemCategory('Necklace', 'N');
  static const ring = ItemCategory('Ring', 'R');
  static const bangle = ItemCategory('Bangle', 'B');
  static const otherGold = ItemCategory('Other Gold', 'O');

  static const all = [chain, necklace, ring, bangle, otherGold];

  /// AGSGC-0001 style code.
  String codeFor(int number) =>
      'AGSG$letter-${number.toString().padLeft(4, '0')}';

  static ItemCategory byName(String? name) =>
      all.firstWhere((c) => c.name == name, orElse: () => otherGold);
}

class StockRepository {
  StockRepository._();

  /// Purity as shown on the tag: karat / fineness.
  static const purities = ['24K / 999', '22K / 916', '20K / 833', '18K / 750'];

  /// Old items saved as just "22K" still print with the fineness.
  static String purityLabel(String? stored) {
    final value = (stored ?? '').trim();
    for (final p in purities) {
      if (p == value || p.startsWith('$value /')) return p;
    }
    return value;
  }

  /// Item names used before, so the client can pick one or type a new one.
  static Future<List<String>> getItemNames() async {
    AuthSession.require(AppPermission.stock);
    final db = await AgsLocalStorage.database;
    final rows = await db.rawQuery(
        'SELECT DISTINCT item_name FROM item_master ORDER BY item_name');
    return [for (final r in rows) '${r['item_name']}'];
  }

  /// Item names from the Item Master for the Estimation item dropdown.
  /// Needs only the estimation permission (Admin / GST Admin use it too);
  /// it returns names only, no weights or stock details.
  static Future<List<String>> getItemNamesForEstimation() async {
    AuthSession.require(AppPermission.estimation);
    final db = await AgsLocalStorage.database;
    final rows = await db.rawQuery(
        'SELECT DISTINCT item_name FROM item_master ORDER BY item_name');
    return [for (final r in rows) '${r['item_name']}'];
  }

  /// Item Master items (with available quantity) for the optional
  /// "Stock item" dropdown in Estimation. Needs the stock scan permission.
  static Future<List<Map<String, dynamic>>> getItemsForEstimation() async {
    AuthSession.require(AppPermission.stockScan);
    final db = await AgsLocalStorage.database;
    return db.rawQuery('''
      SELECT i.*, COALESCE(b.quantity, 0) AS available_qty,
        (SELECT o.reason FROM stock_outward o WHERE o.item_id = i.id
           ORDER BY o.id DESC LIMIT 1) AS last_out_reason,
        (SELECT o.source FROM stock_outward o WHERE o.item_id = i.id
           ORDER BY o.id DESC LIMIT 1) AS last_out_source
      FROM item_master i
      LEFT JOIN stock_balance b ON b.item_id = i.id
      ORDER BY i.item_code
    ''');
  }

  // ---- Categories (managed by Super Admin) ----

  static Future<List<ItemCategory>> getCategories() async {
    AuthSession.require(AppPermission.stock);
    final db = await AgsLocalStorage.database;
    final rows = await db.query('item_categories', orderBy: 'id');
    return [
      for (final r in rows)
        ItemCategory('${r['name']}', '${r['code_letter']}'),
    ];
  }

  /// Adds a category. The code letter(s) go after "AGSG" in the Item Code,
  /// e.g. letter "P" gives AGSGP-0001. Existing categories and codes never
  /// change, so there is no edit or delete.
  static Future<void> addCategory(String name, String letter) async {
    AuthSession.require(AppPermission.stockManagement);
    final cleanName = name.trim();
    final code = letter.trim().toUpperCase();
    if (cleanName.isEmpty) throw ArgumentError('Category name is required.');
    if (!RegExp(r'^[A-Z]{1,2}$').hasMatch(code)) {
      throw ArgumentError('Code letter must be 1 or 2 letters (A-Z).');
    }
    final db = await AgsLocalStorage.database;
    final clash = await db.rawQuery(
      'SELECT name, code_letter FROM item_categories '
      'WHERE LOWER(name) = LOWER(?) OR code_letter = ?',
      [cleanName, code],
    );
    if (clash.isNotEmpty) {
      throw ArgumentError(
          'This name or code letter is already used by "${clash.first['name']}" (${clash.first['code_letter']}).');
    }
    await db.insert('item_categories', {
      'name': cleanName,
      'code_letter': code,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Existing items for tag printing (read only; no add/edit rights needed).
  static Future<List<Map<String, dynamic>>> getItemsForTags() async {
    AuthSession.require(AppPermission.tagPrint);
    final db = await AgsLocalStorage.database;
    return db.query('item_master', orderBy: 'id DESC');
  }

  static Future<List<Map<String, dynamic>>> getItems() async {
    AuthSession.require(AppPermission.stock);
    final db = await AgsLocalStorage.database;
    return db.query('item_master', orderBy: 'id DESC');
  }

  /// Creates an item and its unique code. The counter update and the insert
  /// run in one transaction, so two items can never get the same code.
  /// This only adds an Item Master record: it never changes stock.
  static Future<Map<String, dynamic>> createItem({
    required ItemCategory category,
    required String name,
    required String purity,
    required double grossWeight,
    required double stoneWeight,
    String supplierName = '',
  }) async {
    AuthSession.require(AppPermission.stock);
    if (name.trim().isEmpty) {
      throw ArgumentError('Item name is required.');
    }
    if (grossWeight <= 0) {
      throw ArgumentError('Gross weight must be more than 0.');
    }
    if (stoneWeight < 0 || stoneWeight > grossWeight) {
      throw ArgumentError('Stone weight cannot be more than gross weight.');
    }
    final net = double.parse((grossWeight - stoneWeight).toStringAsFixed(3));
    final user = AuthSession.user;
    final db = await AgsLocalStorage.database;

    return db.transaction((txn) async {
      final rows = await txn.query(
        'item_code_counters',
        where: 'category = ?',
        whereArgs: [category.name],
      );
      var next = rows.isEmpty ? 1 : (rows.first['last_no'] as int) + 1;
      // Safety: skip any code that already exists.
      while ((await txn.query('item_master',
              columns: ['id'],
              where: 'item_code = ?',
              whereArgs: [category.codeFor(next)]))
          .isNotEmpty) {
        next++;
      }
      await txn.insert(
        'item_code_counters',
        {'category': category.name, 'last_no': next},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      final row = <String, dynamic>{
        'item_code': category.codeFor(next),
        'category': category.name,
        'item_name': name.trim(),
        'purity': purity,
        'gross_weight': grossWeight,
        'stone_weight': stoneWeight,
        'net_weight': net,
        'status': 'ACTIVE',
        'supplier_name': supplierName.trim().isEmpty ? null : supplierName.trim(),
        'barcode_value': category.codeFor(next),
        'created_by': user?.id,
        'created_by_name': user?.displayName,
        'created_at': DateTime.now().toIso8601String(),
      };
      final id = await txn.insert('item_master', row);
      return {...row, 'id': id};
    });
  }

  /// Saves one tag history row (item, user, date, running print count).
  /// Printing never touches stock tables.
  static Future<void> logTagAction(
      Map<String, dynamic> item, String action) async {
    AuthSession.require(AppPermission.tagPrint);
    final db = await AgsLocalStorage.database;
    await db.transaction((txn) async {
      final count = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM tag_print_log WHERE item_id = ?',
              [item['id']])) ??
          0;
      await txn.insert('tag_print_log', {
        'item_id': item['id'],
        'item_code': item['item_code'],
        'action': action,
        'printed_by': AuthSession.user?.displayName,
        'printed_by_id': AuthSession.user?.id,
        'printed_at': DateTime.now().toIso8601String(),
        'print_count': count + 1,
      });
    });
  }

  /// Super Admin only: edit an existing item. Item code, category and barcode
  /// never change. Once an item has stock movements, purity and weights are
  /// locked so the ledger stays correct; name and status can still change.
  static Future<void> updateItem({
    required int id,
    required String name,
    required String purity,
    required double grossWeight,
    required double stoneWeight,
    required String status,
    String supplierName = '',
  }) async {
    AuthSession.require(AppPermission.stockManagement);
    if (name.trim().isEmpty) throw ArgumentError('Item name is required.');
    if (grossWeight <= 0) {
      throw ArgumentError('Gross weight must be more than 0.');
    }
    if (stoneWeight < 0 || stoneWeight > grossWeight) {
      throw ArgumentError('Stone weight cannot be more than gross weight.');
    }
    if (status != 'ACTIVE' && status != 'INACTIVE') {
      throw ArgumentError('Invalid item status.');
    }
    final net = double.parse((grossWeight - stoneWeight).toStringAsFixed(3));
    final db = await AgsLocalStorage.database;
    await db.transaction((txn) async {
      final rows =
          await txn.query('item_master', where: 'id = ?', whereArgs: [id]);
      if (rows.isEmpty) throw ArgumentError('Item not found.');
      final old = rows.first;
      final moved = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM stock_ledger WHERE item_id = ?', [id])) ??
          0;
      final weightsChanged = '${old['purity']}' != purity ||
          ((old['gross_weight'] as num?)?.toDouble() ?? 0) != grossWeight ||
          ((old['stone_weight'] as num?)?.toDouble() ?? 0) != stoneWeight;
      if (moved > 0 && weightsChanged) {
        throw ArgumentError(
            'This item already has stock entries, so purity and weights cannot be changed.');
      }
      await txn.update(
        'item_master',
        {
          'item_name': name.trim(),
          'purity': purity,
          'gross_weight': grossWeight,
          'stone_weight': stoneWeight,
          'net_weight': net,
          'status': status,
          'supplier_name': supplierName.trim().isEmpty ? null : supplierName.trim(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  /// Super Admin only. An item can be deleted only if it never had any stock
  /// movement (purchase, outward, adjustment, balance, ledger). Otherwise
  /// make it INACTIVE instead, so the stock history stays correct. Item codes
  /// are never reused. Tag print history is kept.
  static Future<void> deleteItem(int id) async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    await db.transaction((txn) async {
      Future<int> count(String table) async =>
          Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM $table WHERE item_id = ?', [id])) ??
          0;
      for (final t in [
        'stock_ledger',
        'stock_balance',
        'purchases',
        'stock_outward',
        'stock_adjustments',
      ]) {
        if (await count(t) > 0) {
          throw ArgumentError(
              'This item has stock or purchase history, so it cannot be deleted. Make it INACTIVE instead.');
        }
      }
      await txn.delete('item_master', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Every tag print / export, newest first (used by Tag Print History).
  static Future<List<Map<String, dynamic>>> getTagLog() async {
    AuthSession.require(AppPermission.stockManagement);
    final db = await AgsLocalStorage.database;
    return db.query('tag_print_log', orderBy: 'id DESC');
  }

  /// Shows a stored ISO date-time as "04-Nov-2026 10:22 AM".
  static String formatTime(dynamic iso) {
    final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (t == null) return '-';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    final ampm = t.hour < 12 ? 'AM' : 'PM';
    return '${t.day.toString().padLeft(2, '0')}-${months[t.month - 1]}-${t.year} '
        '$h:$m $ampm';
  }
}
