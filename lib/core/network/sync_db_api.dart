import 'dart:async';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../storage/ags_local_storage.dart';
import 'sync_codec.dart';
import 'sync_server.dart';

class _Rollback implements Exception {}

class _Txn {
  _Txn(this.id);
  final String id;
  late DatabaseExecutor executor;
  final Completer<bool> finish = Completer<bool>();
  late Future<void> done;
  Timer? timer;
}

/// Main phone: runs the database calls sent by the other phones on the
/// phone's own database. Every screen of the other phone keeps working
/// exactly as before, only the database lives here.
class SyncDbApi {
  SyncDbApi._();
  static final SyncDbApi instance = SyncDbApi._();

  final Map<String, _Txn> _txns = {};
  int _seq = 0;

  static const _txnTimeout = Duration(seconds: 60);

  Future<Map<String, Object?>> handle(
      String path, Map<String, Object?> body) async {
    if (path != '/db') {
      throw const SyncApiException('Unknown request', status: HttpStatus.notFound);
    }
    try {
      return await _run(body);
    } on DatabaseException catch (e) {
      throw SyncApiException(e.toString());
    }
  }

  Future<Map<String, Object?>> _run(Map<String, Object?> b) async {
    final db = await AgsLocalStorage.localDatabase;
    final op = b['op'] as String?;

    if (op == 'begin') return _begin(db);
    if (op == 'commit' || op == 'rollback') {
      await _finish(b['txn'] as String?, op == 'commit');
      return {};
    }

    DatabaseExecutor ex = db;
    final txnId = b['txn'] as String?;
    if (txnId != null) {
      final t = _txns[txnId];
      if (t == null) {
        throw const SyncApiException(
            'The main phone cancelled this save (it took too long). Please try again.');
      }
      _touch(t);
      ex = t.executor;
    }

    switch (op) {
      case 'batch':
        final batch = ex.batch();
        for (final o in (b['ops'] as List)) {
          _batchOp(batch, Map<String, Object?>.from(o as Map));
        }
        final res = await batch.commit(
          noResult: b['noResult'] as bool?,
          continueOnError: b['continueOnError'] as bool?,
        );
        return {'results': SyncCodec.encode(res)};
      case 'execute':
        await ex.execute(b['sql'] as String, SyncCodec.args(b['args']));
        return {};
      case 'rawQuery':
        return {
          'rows': SyncCodec.encode(
              await ex.rawQuery(b['sql'] as String, SyncCodec.args(b['args'])))
        };
      case 'query':
        return {'rows': SyncCodec.encode(await _query(ex, b))};
      case 'rawInsert':
        return {
          'n': await ex.rawInsert(b['sql'] as String, SyncCodec.args(b['args']))
        };
      case 'rawUpdate':
        return {
          'n': await ex.rawUpdate(b['sql'] as String, SyncCodec.args(b['args']))
        };
      case 'rawDelete':
        return {
          'n': await ex.rawDelete(b['sql'] as String, SyncCodec.args(b['args']))
        };
      case 'insert':
        return {
          'n': await ex.insert(b['table'] as String, _values(b['values']),
              nullColumnHack: b['nullColumnHack'] as String?,
              conflictAlgorithm: _conflict(b['conflict']))
        };
      case 'update':
        return {
          'n': await ex.update(b['table'] as String, _values(b['values']),
              where: b['where'] as String?,
              whereArgs: SyncCodec.args(b['whereArgs']),
              conflictAlgorithm: _conflict(b['conflict']))
        };
      case 'delete':
        return {
          'n': await ex.delete(b['table'] as String,
              where: b['where'] as String?,
              whereArgs: SyncCodec.args(b['whereArgs']))
        };
    }
    throw SyncApiException('Unknown database request: $op');
  }

  static Map<String, Object?> _values(Object? v) =>
      Map<String, Object?>.from(SyncCodec.decode(v) as Map);

  static ConflictAlgorithm? _conflict(Object? i) =>
      i is int ? ConflictAlgorithm.values[i] : null;

  static Future<List<Map<String, Object?>>> _query(
          DatabaseExecutor ex, Map<String, Object?> b) =>
      ex.query(
        b['table'] as String,
        distinct: b['distinct'] as bool?,
        columns: (b['columns'] as List?)?.cast<String>(),
        where: b['where'] as String?,
        whereArgs: SyncCodec.args(b['whereArgs']),
        groupBy: b['groupBy'] as String?,
        having: b['having'] as String?,
        orderBy: b['orderBy'] as String?,
        limit: b['limit'] as int?,
        offset: b['offset'] as int?,
      );

  static void _batchOp(Batch batch, Map<String, Object?> o) {
    final args = SyncCodec.args(o['args']);
    switch (o['op']) {
      case 'execute':
        batch.execute(o['sql'] as String, args);
      case 'rawQuery':
        batch.rawQuery(o['sql'] as String, args);
      case 'rawInsert':
        batch.rawInsert(o['sql'] as String, args);
      case 'rawUpdate':
        batch.rawUpdate(o['sql'] as String, args);
      case 'rawDelete':
        batch.rawDelete(o['sql'] as String, args);
      case 'insert':
        batch.insert(o['table'] as String, _values(o['values']),
            nullColumnHack: o['nullColumnHack'] as String?,
            conflictAlgorithm: _conflict(o['conflict']));
      case 'update':
        batch.update(o['table'] as String, _values(o['values']),
            where: o['where'] as String?,
            whereArgs: SyncCodec.args(o['whereArgs']),
            conflictAlgorithm: _conflict(o['conflict']));
      case 'delete':
        batch.delete(o['table'] as String,
            where: o['where'] as String?,
            whereArgs: SyncCodec.args(o['whereArgs']));
      case 'query':
        batch.query(o['table'] as String,
            distinct: o['distinct'] as bool?,
            columns: (o['columns'] as List?)?.cast<String>(),
            where: o['where'] as String?,
            whereArgs: SyncCodec.args(o['whereArgs']),
            groupBy: o['groupBy'] as String?,
            having: o['having'] as String?,
            orderBy: o['orderBy'] as String?,
            limit: o['limit'] as int?,
            offset: o['offset'] as int?);
      default:
        throw SyncApiException('Unknown batch request: ${o['op']}');
    }
  }

  // A transaction stays open on this phone until the other phone commits,
  // rolls back, or stops answering (then it is rolled back automatically).
  Future<Map<String, Object?>> _begin(Database db) async {
    final t = _Txn('t${++_seq}');
    final ready = Completer<void>();
    t.done = db.transaction((txn) async {
      t.executor = txn;
      ready.complete();
      final commit = await t.finish.future;
      if (!commit) throw _Rollback();
    });
    t.done.then<void>((_) {}, onError: (Object e) {
      if (!ready.isCompleted) ready.completeError(e);
    });
    await ready.future;
    _txns[t.id] = t;
    _touch(t);
    return {'txn': t.id};
  }

  void _touch(_Txn t) {
    t.timer?.cancel();
    t.timer = Timer(_txnTimeout, () => _finish(t.id, false));
  }

  Future<void> _finish(String? id, bool commit) async {
    final t = id == null ? null : _txns.remove(id);
    if (t == null) return;
    t.timer?.cancel();
    if (!t.finish.isCompleted) t.finish.complete(commit);
    try {
      await t.done;
    } on _Rollback {
      // Expected for a rollback.
    }
  }
}
