import 'package:flutter/foundation.dart';

import '../storage/ags_local_storage.dart';
import 'remote_database.dart';
import 'sync_config.dart';
import 'sync_db_api.dart';
import 'sync_server.dart';

/// Starts / stops Wi-Fi sync and switches this phone between
/// Off / Main phone / Other phone.
class SyncController {
  SyncController._();

  /// Bumps when the phone's mode changes, so screens can sign out.
  static final ValueNotifier<int> modeVersion = ValueNotifier<int>(0);

  /// Called once before the app starts.
  static Future<void> init() async {
    if (kIsWeb) return;
    await SyncConfig.load();
    applyMode();
    if (SyncConfig.mode == 'main' &&
        SyncConfig.share &&
        SyncConfig.pin.length >= 4) {
      try {
        await startMain();
      } catch (e) {
        debugPrint('Sync server not started: $e');
      }
    }
  }

  /// Other phone: every database call goes to the main phone.
  static void applyMode() {
    AgsLocalStorage.remote =
        (!kIsWeb && SyncConfig.mode == 'client') ? RemoteDatabase.instance : null;
  }

  static Future<void> startMain() async {
    SyncServer.allowPairing = SyncConfig.pairing;
    await SyncServer.start(
      pin: SyncConfig.pin,
      port: SyncConfig.port,
      handler: SyncDbApi.instance.handle,
    );
  }

  static Future<void> setMode(String mode) async {
    if (mode == SyncConfig.mode) return;
    if (SyncServer.running) await SyncServer.stop();
    SyncConfig.mode = mode;
    SyncConfig.share = false;
    await SyncConfig.save();
    applyMode();
    modeVersion.value++;
  }
}
