import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/network/sync_client.dart';
import '../../core/network/sync_config.dart';
import 'sync_settings_screen.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// "Other phone" only: when the app opens, comes back, and every 20 seconds,
/// checks the main phone. If it cannot be reached (even after searching the
/// Wi-Fi) a popup stays until the user retries or opens the sync settings,
/// so nobody enters a bill that cannot be saved.
class SyncConnectionWatch extends StatefulWidget {
  const SyncConnectionWatch({super.key, required this.child});

  final Widget child;

  @override
  State<SyncConnectionWatch> createState() => _SyncConnectionWatchState();
}

class _SyncConnectionWatchState extends State<SyncConnectionWatch>
    with WidgetsBindingObserver {
  bool _checking = false;
  bool _popupOpen = false;
  bool _inSettings = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      final life = WidgetsBinding.instance.lifecycleState;
      if (life == null || life == AppLifecycleState.resumed) _check();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  /// True when this phone needs no main phone, or the main phone answers.
  Future<bool> _connected() async {
    if (SyncConfig.mode != 'client') return true;
    if ((await SyncClient.test(
            host: SyncConfig.host, port: SyncConfig.port, pin: SyncConfig.pin))
        .ok) {
      return true;
    }
    // The main phone may have a new IP: look for it on the Wi-Fi.
    final found = await SyncClient.discover();
    if (found == null || found.pin != SyncConfig.pin) return false;
    final r = await SyncClient.test(
        host: found.host, port: found.port, pin: found.pin);
    if (!r.ok) return false;
    SyncConfig.host = found.host;
    SyncConfig.port = found.port;
    await SyncConfig.save();
    return true;
  }

  Future<void> _check() async {
    if (_checking || _popupOpen || _inSettings) return;
    if (SyncConfig.mode != 'client') return;
    _checking = true;
    var ok = true;
    try {
      ok = await _connected();
      if (!ok) {
        await Future<void>.delayed(const Duration(seconds: 3));
        ok = await _connected();
      }
    } catch (_) {
      ok = true; // Never block the app because the check itself failed.
    } finally {
      _checking = false;
    }
    if (ok || !mounted) return;
    final context = appNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    _popupOpen = true;
    final open = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Main phone not connected'),
          content: const Text(
              'Bills and stock cannot be saved now. Connect to the shop '
              'Wi-Fi and press Retry, or open Wi-Fi Sync and use '
              '"Connect to main phone".'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Open Wi-Fi Sync')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Retry')),
          ],
        ),
      ),
    );
    _popupOpen = false;
    if (open == true) {
      final nav = appNavigatorKey.currentState;
      if (nav != null) {
        _inSettings = true;
        await SyncSettingsScreen.openWith(nav);
        _inSettings = false;
      }
    }
    if (mounted) await _check();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
