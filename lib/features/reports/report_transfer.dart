import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/storage/ags_local_storage.dart';

/// Result of an import, shown to the owner.
class ImportSummary {
  int estimationsAdded = 0;
  int estimationsSkipped = 0;
  int billsAdded = 0;
  int billsSkipped = 0;

  @override
  String toString() =>
      'Estimations: $estimationsAdded added, $estimationsSkipped already there.\n'
      'Bills: $billsAdded added, $billsSkipped skipped.';
}

/// Export and import of report data. Super Admin only: every public method
/// checks [AppPermission.dataTransfer] itself, so no screen can bypass it.
class ReportTransfer {
  ReportTransfer._();

  static const _format = 'ags_jewellers_report';

  // ------------------------------------------------------------------ export

  static Future<Map<String, List<Map<String, dynamic>>>> _load(
    DateTime from,
    DateTime to,
  ) async {
    AuthSession.require(AppPermission.dataTransfer);
    return {
      'bills': await AgsLocalStorage.getBillsBetween(from, to),
      'estimations': await AgsLocalStorage.getEstimationsBetween(from, to),
    };
  }

  static String _stamp(DateTime from, DateTime to) =>
      '${AgsLocalStorage.dateKey(from)}_to_${AgsLocalStorage.dateKey(to)}';

  /// Backup file (.json). This is the file the Import button reads.
  static Future<void> exportJson(DateTime from, DateTime to) async {
    final data = await _load(from, to);
    final json = const JsonEncoder.withIndent('  ').convert({
      'format': _format,
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'exported_by': AuthSession.user?.displayName,
      'from': AgsLocalStorage.dateKey(from),
      'to': AgsLocalStorage.dateKey(to),
      'estimations': data['estimations'],
      'bills': data['bills'],
    });
    await FileSaver.instance.saveFile(
      name: 'AGS_report_${_stamp(from, to)}',
      bytes: Uint8List.fromList(utf8.encode(json)),
      fileExtension: 'json',
      mimeType: MimeType.json,
    );
  }

  /// Excel-friendly files (.csv): bills and estimations as two files.
  static Future<void> exportCsv(DateTime from, DateTime to) async {
    final data = await _load(from, to);
    for (final kind in ['bills', 'estimations']) {
      await FileSaver.instance.saveFile(
        name: 'AGS_${kind}_${_stamp(from, to)}',
        // BOM so Excel shows Tamil / special characters correctly.
        bytes: Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(_csv(data[kind]!))]),
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
    }
  }

  static String _csv(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return 'No data in this period\r\n';
    final columns = rows.first.keys.toList();
    String cell(Object? v) {
      final s = '${v ?? ''}';
      return s.contains(RegExp(r'[",\r\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
    }

    final out = StringBuffer(columns.join(','))..write('\r\n');
    for (final row in rows) {
      out.write(columns.map((c) => cell(row[c])).join(','));
      out.write('\r\n');
    }
    return out.toString();
  }

  // ------------------------------------------------------------------ import

  /// Reads a file made by [exportJson]. Nothing is overwritten: estimations
  /// that already exist are reused, bills with an existing invoice number are
  /// skipped. Everything runs in one transaction, so a bad file changes nothing.
  static Future<ImportSummary> importJson(Uint8List bytes) async {
    AuthSession.require(AppPermission.dataTransfer);

    final Map<String, dynamic> file;
    try {
      file = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException('This is not a valid report file.');
    }
    if (file['format'] != _format) {
      throw const FormatException(
          'This file was not exported from AGS Reports.');
    }

    List<Map<String, dynamic>> rowsOf(String key) => [
          for (final r in (file[key] as List? ?? const []))
            Map<String, dynamic>.from(r as Map),
        ];
    final estimations = rowsOf('estimations');
    final bills = rowsOf('bills');

    final db = await AgsLocalStorage.database;
    final summary = ImportSummary();

    await db.transaction((txn) async {
      final estCols = await _columns(txn, 'estimations');
      final billCols = await _columns(txn, 'bills');
      final idMap = <int, int>{}; // old estimation id -> id in this phone

      for (final e in estimations) {
        final oldId = (e['id'] as num?)?.toInt();
        final row = _only(e, estCols)
          ..remove('id')
          // Customer ids differ between phones; the bill keeps name/location.
          ..remove('customer_id');

        final same = await txn.query(
          'estimations',
          columns: ['id'],
          where: 'created_at = ? AND IFNULL(customer_name, "") = ? '
              'AND IFNULL(item_name, "") = ? AND IFNULL(final_total, 0) = ?',
          whereArgs: [
            row['created_at'],
            row['customer_name'] ?? '',
            row['item_name'] ?? '',
            row['final_total'] ?? 0,
          ],
          limit: 1,
        );
        final int newId;
        if (same.isNotEmpty) {
          newId = same.first['id'] as int;
          summary.estimationsSkipped++;
        } else {
          newId = await txn.insert('estimations', row);
          summary.estimationsAdded++;
        }
        if (oldId != null) idMap[oldId] = newId;
      }

      for (final b in bills) {
        final invoice = '${b['invoice_no'] ?? ''}';
        final estId = idMap[(b['estimation_id'] as num?)?.toInt()];
        if (estId == null) {
          summary.billsSkipped++;
          continue;
        }
        final clash = await txn.query(
          'bills',
          columns: ['id'],
          where: 'estimation_id = ?${invoice.isEmpty ? '' : ' OR invoice_no = ?'}',
          whereArgs: [estId, if (invoice.isNotEmpty) invoice],
          limit: 1,
        );
        if (clash.isNotEmpty) {
          summary.billsSkipped++;
          continue;
        }
        final row = _only(b, billCols)
          ..remove('id')
          ..['estimation_id'] = estId;
        await txn.insert('bills', row);
        summary.billsAdded++;
      }
    });
    return summary;
  }

  static Future<Set<String>> _columns(DatabaseExecutor db, String table) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    return {for (final c in info) '${c['name']}'};
  }

  static Map<String, dynamic> _only(Map<String, dynamic> row, Set<String> keep) =>
      {for (final e in row.entries) if (keep.contains(e.key)) e.key: e.value};
}
