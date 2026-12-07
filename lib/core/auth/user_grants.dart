import '../storage/ags_local_storage.dart';
import 'app_role.dart';
import 'auth_session.dart';

/// Extra screens the Super Admin switches on for one user (User Management >
/// Edit User). Off for everyone until switched on, the Super Admin included.
class UserGrants {
  UserGrants._();

  static const grantable = [
    AppPermission.purchaseManagement,
    AppPermission.purchaseInward,
    AppPermission.manualInward,
    AppPermission.stockReports,
  ];

  static String _key(int userId) => 'user_grants_$userId';

  static Future<Set<AppPermission>> load(int userId) async {
    try {
      final db = await AgsLocalStorage.database;
      final rows = await db.query('stock_settings',
          where: 'key = ?', whereArgs: [_key(userId)], limit: 1);
      if (rows.isEmpty) return {};
      final names = '${rows.first['value'] ?? ''}'.split(',');
      return {
        for (final p in grantable)
          if (names.contains(p.name)) p,
      };
    } catch (_) {
      return {};
    }
  }

  /// Super Admin only.
  static Future<void> save(int userId, Set<AppPermission> grants) async {
    AuthSession.require(AppPermission.userManagement);
    final db = await AgsLocalStorage.database;
    final values = {
      'key': _key(userId),
      'value': [for (final p in grantable) if (grants.contains(p)) p.name].join(','),
      'updated_by': AuthSession.user?.displayName ?? '',
      'updated_at': DateTime.now().toIso8601String(),
    };
    final has = await db.query('stock_settings',
        where: 'key = ?', whereArgs: [_key(userId)], limit: 1);
    if (has.isEmpty) {
      await db.insert('stock_settings', values);
    } else {
      await db.update('stock_settings', values,
          where: 'key = ?', whereArgs: [_key(userId)]);
    }
    if (AuthSession.user?.id == userId) await AuthSession.loadGrants();
  }
}
