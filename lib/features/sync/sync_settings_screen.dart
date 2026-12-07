import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/auth/app_role.dart';
import '../../core/auth/auth_session.dart';
import '../../core/network/sync_client.dart';
import '../../core/network/sync_config.dart';
import '../../core/network/sync_controller.dart';
import '../../core/network/sync_server.dart';
import '../../core/network/sync_status.dart';
import '../auth/presentation/screens/login_screen.dart';

/// Wi-Fi sync between two phones.
/// Main phone = keeps the shop data and shares it.
/// Other phone = shows the same data by connecting to the main phone.
class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key});

  /// Opens the screen. When the phone's mode changed, the user is signed
  /// out and the login screen opens again (it re-reads the right database).
  static Future<void> open(BuildContext context) =>
      openWith(Navigator.of(context));

  static Future<void> openWith(NavigatorState nav) async {
    final before = SyncController.modeVersion.value;
    await nav.push(MaterialPageRoute(builder: (_) => const SyncSettingsScreen()));
    if (SyncController.modeVersion.value != before && nav.mounted) {
      AuthSession.end();
      nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    }
  }

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  final _pin = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController();
  List<String> _addresses = const [];
  bool _busy = false;
  SyncTestResult? _result;

  bool get _isSuper => AuthSession.user?.role == AppRole.superAdmin;
  String get _mode => SyncConfig.mode;

  @override
  void initState() {
    super.initState();
    _pin.text = SyncConfig.pin;
    _host.text = SyncConfig.host;
    _port.text = '${SyncConfig.port}';
    SyncServer.localAddresses().then((a) {
      if (mounted) setState(() => _addresses = a);
    });
  }

  @override
  void dispose() {
    _pin.dispose();
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  int get _portValue => int.tryParse(_port.text.trim()) ?? SyncServer.defaultPort;

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _setMode(String mode) async {
    if (mode == _mode) return;
    if (mode == 'client' || _mode == 'client') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(mode == 'client'
              ? 'Use this as Other phone?'
              : 'Stop using the main phone?'),
          content: Text(mode == 'client'
              ? 'This phone will show the main phone\'s data (users, stock, '
                  'estimates, bills). You will have to log in again.'
              : 'This phone goes back to its own data. You will have to log in again.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Continue')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await SyncController.setMode(mode);
    if (!mounted) return;
    setState(() => _result = null);
  }

  void _ensurePin() {
    var pin = _pin.text.trim();
    if (pin.length < 4) {
      pin = (1000 + Random().nextInt(9000)).toString();
      _pin.text = pin;
    }
    SyncConfig.pin = pin;
  }

  Future<void> _toggleShare(bool on) async {
    setState(() => _busy = true);
    try {
      if (on) {
        _ensurePin();
        SyncConfig.port = _portValue;
        await SyncController.startMain();
        SyncConfig.share = true;
        final a = await SyncServer.localAddresses();
        if (mounted) setState(() => _addresses = a);
      } else {
        await SyncServer.stop();
        SyncConfig.share = false;
      }
      await SyncConfig.save();
    } catch (e) {
      if (mounted) _toast('Could not change sharing: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectAuto() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    final found = await SyncClient.discover();
    if (found == null) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _result = const SyncTestResult(
            false,
            'Main phone not found. Check it is on the same Wi-Fi with Share '
            'data On and auto-connect allowed, or type the IP and PIN below.');
      });
      return;
    }
    _host.text = found.host;
    _port.text = '${found.port}';
    _pin.text = found.pin;
    SyncConfig.host = found.host;
    SyncConfig.port = found.port;
    SyncConfig.pin = found.pin;
    await SyncConfig.save();
    final r = await SyncClient.test(
        host: found.host, port: found.port, pin: found.pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = r;
    });
  }

  Future<void> _test() async {
    final pin = _pin.text.trim();
    if (pin.length < 4) {
      _toast('Enter the PIN shown on the main phone');
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    SyncConfig.host = _host.text.trim();
    SyncConfig.pin = pin;
    SyncConfig.port = _portValue;
    await SyncConfig.save();
    final r = await SyncClient.test(
        host: SyncConfig.host, port: SyncConfig.port, pin: pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = r;
    });
  }

  static String _ago(DateTime t) {
    final s = DateTime.now().difference(t).inSeconds;
    if (s < 60) return 'just now';
    if (s < 3600) return '${s ~/ 60} min ago';
    return '${s ~/ 3600} h ago';
  }

  Widget _statusRow({required bool main}) {
    return ValueListenableBuilder<SyncStatusState>(
      valueListenable: SyncStatus.state,
      builder: (context, st, _) {
        final String text;
        final bool good;
        if (main) {
          final t = st.lastServed;
          good = t != null;
          text = t == null
              ? 'No other phone has connected yet.'
              : 'Other phone connected ${_ago(t)} (${st.servedCount} requests).';
        } else if (st.lastError != null) {
          good = false;
          text = st.lastError!;
        } else if (st.lastOk != null) {
          good = true;
          text = 'Main phone reached ${_ago(st.lastOk!)}.';
        } else {
          good = false;
          text = 'Not connected yet.';
        }
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(good ? Icons.circle : Icons.circle_outlined,
                  size: 14, color: good ? Colors.green : Colors.red),
              const SizedBox(width: 8),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _mainBody() {
    final running = SyncServer.running;
    if (!_isSuper) {
      return [
        const Text(
          'This is the Main phone. Only the Super Admin can change sharing, '
          'the PIN or the connection.',
        ),
        if (running) _statusRow(main: true),
      ];
    }
    return [
      const Text(
        'Main phone keeps all the shop data. Other phones connect to it.',
        style: TextStyle(fontSize: 12, color: Colors.black54),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _pin,
        enabled: !running,
        keyboardType: TextInputType.number,
        maxLength: 8,
        decoration: const InputDecoration(
          labelText: 'Sync PIN (4 to 8 digits)',
          helperText: 'Other phones get this PIN automatically',
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Share data',
            style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(running
            ? 'On. Keep this app open on this phone.'
            : 'Off. Turn on so other phones can connect.'),
        value: running,
        onChanged: _busy ? null : _toggleShare,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Allow auto-connect'),
        subtitle: const Text(
            'Other phones join with one button. Turn off after setup so '
            'nobody else on the Wi-Fi can get the PIN.'),
        value: SyncConfig.pairing,
        onChanged: (v) async {
          SyncServer.allowPairing = v;
          SyncConfig.pairing = v;
          await SyncConfig.save();
          if (mounted) setState(() {});
        },
      ),
      if (running) _statusRow(main: true),
      if (running) ...[
        const SizedBox(height: 6),
        const Text('IP of this phone (for typing on the other phone):',
            style: TextStyle(fontSize: 12)),
        const SizedBox(height: 4),
        if (_addresses.isEmpty)
          const Text(
              'No Wi-Fi address found. Connect to Wi-Fi or turn on the hotspot.')
        else
          for (final a in _addresses)
            Text('$a   (port ${SyncServer.port})',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ],
    ];
  }

  List<Widget> _clientBody() => [
        FilledButton.icon(
          onPressed: _busy ? null : _connectAuto,
          icon: const Icon(Icons.wifi_find),
          label: Text(_busy ? 'Searching...' : 'Connect to main phone'),
        ),
        const SizedBox(height: 6),
        const Text(
          'Or type the main phone IP and PIN, then test.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _host,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Main phone IP', hintText: '192.168.1.20'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pin,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: const InputDecoration(labelText: 'Sync PIN'),
        ),
        const SizedBox(height: 4),
        FilledButton.icon(
          onPressed: _busy ? null : _test,
          icon: const Icon(Icons.network_check),
          label: Text(_busy ? 'Testing...' : 'Test connection'),
        ),
        const SizedBox(height: 6),
        _statusRow(main: false),
        if (_result != null) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_result!.ok ? Icons.check_circle : Icons.error_outline,
                  color: _result!.ok ? Colors.green : Colors.red),
              const SizedBox(width: 8),
              Expanded(child: Text(_result!.message)),
            ],
          ),
        ],
      ];

  @override
  Widget build(BuildContext context) {
    // The main phone's settings are Super Admin only; once set up as Main
    // phone nobody else can switch it off from the login screen.
    final locked = _mode == 'main' && !_isSuper;
    return Scaffold(
      appBar: AppBar(title: const Text('Wi-Fi Sync')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.wifi_tethering, size: 30),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text('Use the app on 2 phones',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  const Text(
                    'Works on the shop Wi-Fi or a phone hotspot. No internet needed.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  if (kIsWeb)
                    const Text('Not available in the browser.')
                  else ...[
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        const ButtonSegment(value: 'off', label: Text('Off')),
                        ButtonSegment(
                            value: 'main',
                            enabled: _isSuper || _mode == 'main',
                            label: const Text('Main phone')),
                        const ButtonSegment(
                            value: 'client', label: Text('Other phone')),
                      ],
                      selected: {_mode},
                      onSelectionChanged:
                          locked ? null : (s) => _setMode(s.first),
                    ),
                    if (!_isSuper && _mode != 'main')
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'To make this phone the Main phone, log in as Super '
                          'Admin and open Settings.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (_mode == 'main') ..._mainBody(),
                    if (_mode == 'client') ..._clientBody(),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
