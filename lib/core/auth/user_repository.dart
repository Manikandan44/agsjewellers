import 'package:sqflite/sqflite.dart';

import '../storage/ags_local_storage.dart';
import 'app_user.dart';

/// Raw database access for the `users` table. It does no permission checks;
/// [AuthService] does those before calling it.
class UserRepository {
  UserRepository._();

  static Future<Database> get _db => AgsLocalStorage.database;

  static Future<int> countUsers() async {
    final db = await _db;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM users'),
        ) ??
        0;
  }

  /// Active accounts that can manage users (Super Admin and Special Admin).
  static Future<int> countActiveUserManagers({int? excludingId}) async {
    final db = await _db;
    return Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM users '
            "WHERE role IN ('super_admin', 'special_admin') "
            'AND is_active = 1 AND id != ?',
            [excludingId ?? -1],
          ),
        ) ??
        0;
  }

  static Future<int> countActiveSuperAdmins({int? excludingId}) async {
    final db = await _db;
    return Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM users '
            "WHERE role = 'super_admin' AND is_active = 1 AND id != ?",
            [excludingId ?? -1],
          ),
        ) ??
        0;
  }

  /// Full row including salt and hash, used only to check a password.
  static Future<Map<String, Object?>?> findCredentials(String username) async {
    final db = await _db;
    final rows = await db.query(
      'users',
      where: 'username = ? COLLATE NOCASE',
      whereArgs: [username],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  static Future<AppUser?> findById(int id) async {
    final db = await _db;
    final rows = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : AppUser.fromRow(rows.first);
  }

  static Future<List<AppUser>> listUsers() async {
    final db = await _db;
    final rows = await db.query('users', orderBy: 'display_name COLLATE NOCASE');
    return [
      for (final row in rows)
        ?AppUser.fromRow(row),
    ];
  }

  static Future<void> touchLastLogin(int id) async {
    final db = await _db;
    await db.update(
      'users',
      {'last_login_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Inserts the very first user. Returns null when users already exist, so
  /// the setup screen can never be used to add a second Super Admin.
  static Future<int?> insertFirstSuperAdmin(Map<String, Object?> values) async {
    final db = await _db;
    return db.transaction((txn) async {
      final count = Sqflite.firstIntValue(
            await txn.rawQuery('SELECT COUNT(*) FROM users'),
          ) ??
          0;
      if (count > 0) return null;
      return txn.insert('users', values);
    });
  }

  static Future<int> insertUser(Map<String, Object?> values) async {
    final db = await _db;
    return db.insert('users', values);
  }

  static Future<void> updateUser(int id, Map<String, Object?> values) async {
    final db = await _db;
    await db.update('users', values, where: 'id = ?', whereArgs: [id]);
  }
}
