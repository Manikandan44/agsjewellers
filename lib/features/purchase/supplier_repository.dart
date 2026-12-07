import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';

/// Suppliers (Super Admin only). Suppliers are never deleted, only made
/// inactive, so a purchase can always show who it came from.
class SupplierRepository {
  SupplierRepository._();

  static final _gstin =
      RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');

  static Future<List<Map<String, dynamic>>> list({bool activeOnly = false}) async {
    AuthSession.require(AppPermission.purchaseManagement);
    final db = await AgsLocalStorage.database;
    return db.query('suppliers',
        where: activeOnly ? 'is_active = 1' : null, orderBy: 'name COLLATE NOCASE');
  }

  static Future<int> save({
    int? id,
    required String name,
    String mobile = '',
    String gstin = '',
    String address = '',
    bool isActive = true,
  }) async {
    AuthSession.require(AppPermission.purchaseManagement);
    final n = name.trim();
    final m = mobile.trim();
    final g = gstin.trim().toUpperCase();
    if (n.isEmpty) throw ArgumentError('Supplier name is required.');
    if (m.isNotEmpty && !RegExp(r'^\d{10}$').hasMatch(m)) {
      throw ArgumentError('Mobile number must be 10 digits.');
    }
    if (g.isNotEmpty && !_gstin.hasMatch(g)) {
      throw ArgumentError('GSTIN format is not valid (15 characters).');
    }
    final db = await AgsLocalStorage.database;
    return db.transaction((txn) async {
      final sameName = await txn.query('suppliers',
          where: 'LOWER(name) = LOWER(?) AND id <> ?',
          whereArgs: [n, id ?? -1]);
      if (sameName.isNotEmpty) {
        throw ArgumentError('A supplier with this name already exists.');
      }
      if (g.isNotEmpty) {
        final sameGstin = await txn.query('suppliers',
            where: 'gstin = ? AND id <> ?', whereArgs: [g, id ?? -1]);
        if (sameGstin.isNotEmpty) {
          throw ArgumentError('A supplier with this GSTIN already exists.');
        }
      }
      final values = {
        'name': n,
        'mobile': m,
        'gstin': g,
        'address': address.trim(),
        'is_active': isActive ? 1 : 0,
      };
      if (id != null) {
        await txn.update('suppliers', values, where: 'id = ?', whereArgs: [id]);
        return id;
      }
      final next = (await txn.rawQuery(
              'SELECT COALESCE(MAX(id), 0) + 1 AS n FROM suppliers'))
          .first['n'] as int;
      return txn.insert('suppliers', {
        ...values,
        'supplier_code': 'SUP-${next.toString().padLeft(4, '0')}',
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }
}
