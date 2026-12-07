import 'package:gold_shop_app/core/auth/app_role.dart';
import 'package:gold_shop_app/core/auth/app_user.dart';
import 'package:gold_shop_app/core/auth/auth_session.dart';
import 'package:gold_shop_app/core/storage/ags_local_storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// In-memory copy of the REAL schema (runs the app's own onCreate).
Future<void> openTestDb() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await AgsLocalStorage.resetForTest();
  AgsLocalStorage.databasePathOverride = inMemoryDatabasePath;
  signIn(AppRole.superAdmin);
  await AgsLocalStorage.database;
}

Future<void> closeTestDb() async {
  AuthSession.end();
  await AgsLocalStorage.resetForTest();
}

void signIn(AppRole role) {
  AuthSession.start(AppUser(
    id: 1,
    username: 'tester',
    displayName: 'Tester',
    role: role,
    isActive: true,
  ));
}

int _n = 0;

/// Adds an Item Master item directly (no stock). Weights: gross 10, stone 1.
Future<int> addItem({String? code, String status = 'ACTIVE'}) async {
  final db = await AgsLocalStorage.database;
  _n++;
  final c = code ?? 'AGSGC-${_n.toString().padLeft(4, '0')}';
  return db.insert('item_master', {
    'item_code': c,
    'category': 'Chain',
    'item_name': 'Gold Chain',
    'purity': '22K',
    'gross_weight': 10.0,
    'stone_weight': 1.0,
    'net_weight': 9.0,
    'status': status,
    'barcode_value': c,
    'created_at': DateTime.now().toIso8601String(),
  });
}

Future<int> count(String table, [String? where, List<Object?>? args]) async {
  final db = await AgsLocalStorage.database;
  final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $table${where == null ? '' : ' WHERE $where'}',
      args);
  return r.first['c'] as int;
}

Future<List<Map<String, Object?>>> rows(String sql, [List<Object?>? args]) async {
  final db = await AgsLocalStorage.database;
  return db.rawQuery(sql, args);
}
