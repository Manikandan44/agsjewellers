import 'package:flutter/services.dart';

/// Android foreground service that keeps the Main phone's sync server alive
/// while the screen is locked. Safe no-op on other platforms / on errors.
class SyncKeepAlive {
  static const MethodChannel _ch = MethodChannel('ags/sync_service');

  static Future<void> start() async {
    try {
      await _ch.invokeMethod('start');
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }
}
