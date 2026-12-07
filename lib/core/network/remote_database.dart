import 'package:sqflite/sqflite.dart';

import 'sync_client.dart';
import 'sync_codec.dart';
import 'sync_config.dart';

Future<Map<String, Object?>> _call(Map<String, Object?> body) =>
    SyncClient.post(
      host: SyncConfig.host,
      port: SyncConfig.port,
      pin: SyncConfig.pin,
      path: '/db',
      body: SyncCodec.encode(body) as Map<String, Object?>,
    );

List<Map<String, Object?>> _rows(Map<String, Object?> r) => [
      for (final row in (r['rows'] as List))
        Map<String, Object?>.from(SyncCodec.decode(row) as Map),
    ];

Map<String, Object?> _queryMap(
  String op,
  String table, {
  bool? distinct,
  List<String>? columns,
  String? where,
  List<Object?>? whereArgs,
  String? groupBy,
  String? having,
  String? orderBy,
  int? limit,
  int? offset,
}) =>
    {
      'op': op,
      'table': table,
      'distinct': distinct,
      'columns': columns,
      'where': where,
      'whereArgs': whereArgs,
      'groupBy': groupBy,
      'having': having,
      'orderBy': orderBy,
      'limit': limit,
      'offset': offset,
    };

/// Sends every database call of an "Other phone" to the main phone.
/// Screens and repositories use it exactly like the normal [Database].
abstract class _RemoteExecutor implements DatabaseExecutor {
  String? get _txn;

  Map<String, Object?> _with(Map<String, Object?> m) =>
      {...m, if (_txn != null) 'txn': _txn};

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    await _call(_with({'op': 'execute', 'sql': sql, 'args': arguments}));
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql,
          [List<Object?>? arguments]) async =>
      _rows(await _call(_with({'op': 'rawQuery', 'sql': sql, 'args': arguments})));

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async =>
      _rows(await _call(_with(_queryMap('query', table,
          distinct: distinct,
          columns: columns,
          where: where,
          whereArgs: whereArgs,
          groupBy: groupBy,
          having: having,
          orderBy: orderBy,
          limit: limit,
          offset: offset))));

  Future<int> _n(Map<String, Object?> m) async =>
      (await _call(_with(m)))['n'] as int;

  @override
  Future<int> rawInsert(String sql, [List<Object?>? arguments]) =>
      _n({'op': 'rawInsert', 'sql': sql, 'args': arguments});

  @override
  Future<int> rawUpdate(String sql, [List<Object?>? arguments]) =>
      _n({'op': 'rawUpdate', 'sql': sql, 'args': arguments});

  @override
  Future<int> rawDelete(String sql, [List<Object?>? arguments]) =>
      _n({'op': 'rawDelete', 'sql': sql, 'args': arguments});

  @override
  Future<int> insert(String table, Map<String, Object?> values,
          {String? nullColumnHack, ConflictAlgorithm? conflictAlgorithm}) =>
      _n({
        'op': 'insert',
        'table': table,
        'values': values,
        'nullColumnHack': nullColumnHack,
        'conflict': conflictAlgorithm?.index,
      });

  @override
  Future<int> update(String table, Map<String, Object?> values,
          {String? where,
          List<Object?>? whereArgs,
          ConflictAlgorithm? conflictAlgorithm}) =>
      _n({
        'op': 'update',
        'table': table,
        'values': values,
        'where': where,
        'whereArgs': whereArgs,
        'conflict': conflictAlgorithm?.index,
      });

  @override
  Future<int> delete(String table,
          {String? where, List<Object?>? whereArgs}) =>
      _n({
        'op': 'delete',
        'table': table,
        'where': where,
        'whereArgs': whereArgs,
      });

  @override
  Batch batch() => _RemoteBatch(_txn);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
      '${invocation.memberName} is not available over Wi-Fi sync');
}

class _RemoteTxn extends _RemoteExecutor implements Transaction {
  _RemoteTxn(this._txn);
  @override
  final String _txn;
}

class RemoteDatabase extends _RemoteExecutor implements Database {
  RemoteDatabase._();
  static final RemoteDatabase instance = RemoteDatabase._();

  @override
  String? get _txn => null;

  @override
  String get path => 'remote';

  @override
  bool get isOpen => true;

  @override
  Future<void> close() async {}

  @override
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action,
      {bool? exclusive}) async {
    final id = (await _call({'op': 'begin'}))['txn'] as String;
    try {
      final result = await action(_RemoteTxn(id));
      await _call({'op': 'commit', 'txn': id});
      return result;
    } catch (_) {
      try {
        await _call({'op': 'rollback', 'txn': id});
      } catch (_) {}
      rethrow;
    }
  }
}

class _RemoteBatch implements Batch {
  _RemoteBatch(this._txn);
  final String? _txn;
  final List<Map<String, Object?>> _ops = [];

  @override
  int get length => _ops.length;

  @override
  Future<List<Object?>> commit(
      {bool? exclusive, bool? noResult, bool? continueOnError}) async {
    if (_ops.isEmpty) return [];
    final r = await _call({
      'op': 'batch',
      'ops': _ops,
      'noResult': noResult,
      'continueOnError': continueOnError,
      if (_txn != null) 'txn': _txn,
    });
    final res = r['results'];
    return res is List ? [for (final e in res) SyncCodec.decode(e)] : [];
  }

  @override
  Future<List<Object?>> apply({bool? noResult, bool? continueOnError}) =>
      commit(noResult: noResult, continueOnError: continueOnError);

  @override
  void execute(String sql, [List<Object?>? arguments]) =>
      _ops.add({'op': 'execute', 'sql': sql, 'args': arguments});

  @override
  void rawQuery(String sql, [List<Object?>? arguments]) =>
      _ops.add({'op': 'rawQuery', 'sql': sql, 'args': arguments});

  @override
  void rawInsert(String sql, [List<Object?>? arguments]) =>
      _ops.add({'op': 'rawInsert', 'sql': sql, 'args': arguments});

  @override
  void rawUpdate(String sql, [List<Object?>? arguments]) =>
      _ops.add({'op': 'rawUpdate', 'sql': sql, 'args': arguments});

  @override
  void rawDelete(String sql, [List<Object?>? arguments]) =>
      _ops.add({'op': 'rawDelete', 'sql': sql, 'args': arguments});

  @override
  void insert(String table, Map<String, Object?> values,
          {String? nullColumnHack, ConflictAlgorithm? conflictAlgorithm}) =>
      _ops.add({
        'op': 'insert',
        'table': table,
        'values': values,
        'nullColumnHack': nullColumnHack,
        'conflict': conflictAlgorithm?.index,
      });

  @override
  void update(String table, Map<String, Object?> values,
          {String? where,
          List<Object?>? whereArgs,
          ConflictAlgorithm? conflictAlgorithm}) =>
      _ops.add({
        'op': 'update',
        'table': table,
        'values': values,
        'where': where,
        'whereArgs': whereArgs,
        'conflict': conflictAlgorithm?.index,
      });

  @override
  void delete(String table, {String? where, List<Object?>? whereArgs}) =>
      _ops.add({
        'op': 'delete',
        'table': table,
        'where': where,
        'whereArgs': whereArgs,
      });

  @override
  void query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) =>
      _ops.add(_queryMap('query', table,
          distinct: distinct,
          columns: columns,
          where: where,
          whereArgs: whereArgs,
          groupBy: groupBy,
          having: having,
          orderBy: orderBy,
          limit: limit,
          offset: offset));

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
      '${invocation.memberName} is not available over Wi-Fi sync');
}
