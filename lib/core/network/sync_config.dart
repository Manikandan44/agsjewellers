import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Wi-Fi sync settings of THIS phone. Kept in a small file next to the
/// database folder (never in the database, because an "Other phone" has no
/// local data of its own).
class SyncConfig {
  SyncConfig._();

  /// off | main | client
  static String mode = 'off';
  static String pin = '';
  static String host = '';
  static int port = 8775;

  /// Main phone: start sharing again every time the app opens.
  static bool share = false;

  /// Main phone: answer the "who is the main phone?" shout of other phones.
  static bool pairing = true;

  static Future<File> _file() async =>
      File(p.join(await getDatabasesPath(), 'ags_sync.json'));

  static Future<void> load() async {
    if (kIsWeb) return;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      mode = (j['mode'] as String?) ?? 'off';
      pin = (j['pin'] as String?) ?? '';
      host = (j['host'] as String?) ?? '';
      port = (j['port'] as int?) ?? 8775;
      share = j['share'] == true;
      pairing = j['pairing'] != false;
    } catch (e) {
      debugPrint('Sync config not read: $e');
    }
  }

  static Future<void> save() async {
    if (kIsWeb) return;
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'mode': mode,
        'pin': pin,
        'host': host,
        'port': port,
        'share': share,
        'pairing': pairing,
      }));
    } catch (e) {
      debugPrint('Sync config not saved: $e');
    }
  }
}
