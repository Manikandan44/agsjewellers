import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'sync_keepalive.dart';
import 'sync_status.dart';

/// Thrown by the main phone's API to send a readable error to the caller.
class SyncApiException implements Exception {
  const SyncApiException(this.message, {this.status = HttpStatus.conflict});
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// Handles one API call on the main phone. [path] is like `/token/create`.
typedef SyncHandler = Future<Map<String, Object?>> Function(
  String path,
  Map<String, Object?> body,
);

/// Wi-Fi sync: the MAIN phone runs a tiny HTTP server on the local network
/// (no internet needed, no cloud). Other phones send token requests to it.
///
/// Every request must carry the shared PIN in the `x-ags-key` header, so
/// nobody else on the same Wi-Fi can read the shop data.
class SyncServer {
  SyncServer._();

  static const int defaultPort = 8775;
  static const String appId = 'ags_jewellers';

  /// UDP port the other phones shout on to find the main phone.
  static const int discoveryPort = 8776;

  /// When on, the main phone answers "who is the main phone?" with its PIN
  /// so a new phone can join with one button. Turn off in Settings to stop
  /// auto-connect (phones must then type the IP and PIN).
  static bool allowPairing = true;

  static HttpServer? _server;
  static RawDatagramSocket? _udp;
  static String _pin = '';
  static SyncHandler? _handler;

  static bool get running => _server != null;
  static int? get port => _server?.port;

  /// Starts listening on all local addresses. Throws a [SocketException]
  /// when the port is busy.
  static Future<void> start({
    required String pin,
    int port = defaultPort,
    SyncHandler? handler,
  }) async {
    _pin = pin;
    _handler = handler;
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    SyncKeepAlive.start();
    await _startDiscovery();
    server.listen(
      _handle,
      onError: (Object e) => debugPrint('Sync server error: $e'),
    );
  }

  static Future<void> stop() async {
    final s = _server;
    _server = null;
    SyncKeepAlive.stop();
    _udp?.close();
    _udp = null;
    await s?.close(force: true);
  }

  /// Answers the other phones' broadcast. A failure here never stops the
  /// normal sync server (manual IP + PIN still works).
  static Future<void> _startDiscovery() async {
    try {
      final udp = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4, discoveryPort,
          reuseAddress: true);
      _udp = udp;
      udp.listen((event) {
        if (event != RawSocketEvent.read) return;
        final d = udp.receive();
        if (d == null) return;
        final msg = utf8.decode(d.data, allowMalformed: true).trim();
        final s = _server;
        if (msg != 'AGS_DISCOVER?' || !allowPairing || s == null) return;
        udp.send(
          utf8.encode(jsonEncode({'app': appId, 'port': s.port, 'pin': _pin})),
          d.address,
          d.port,
        );
      });
    } catch (e) {
      debugPrint('Sync discovery not started: $e');
    }
  }

  static void _json(HttpResponse res, int status, Map<String, Object?> body) {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
  }

  static Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.headers.value('x-ags-key') != _pin) {
        _json(res, HttpStatus.unauthorized,
            {'ok': false, 'error': 'wrong_pin'});
      } else if (req.method == 'GET' && req.uri.path == '/ping') {
        SyncStatus.served();
        _json(res, HttpStatus.ok, {
          'ok': true,
          'app': appId,
          'role': 'main',
          'time': DateTime.now().toIso8601String(),
        });
      } else if (req.method == 'POST' && _handler != null) {
        SyncStatus.served();
        final text = await utf8.decoder.bind(req).join();
        final decoded = text.isEmpty ? <String, Object?>{} : jsonDecode(text);
        final body = decoded is Map
            ? Map<String, Object?>.from(decoded)
            : <String, Object?>{};
        try {
          final out = await _handler!(req.uri.path, body);
          _json(res, HttpStatus.ok, {'ok': true, ...out});
        } on SyncApiException catch (e) {
          _json(res, e.status, {'ok': false, 'error': e.message});
        } on StateError catch (e) {
          _json(res, HttpStatus.conflict, {'ok': false, 'error': e.message});
        } catch (e) {
          debugPrint('Sync API error on ${req.uri.path}: $e');
          _json(res, HttpStatus.internalServerError,
              {'ok': false, 'error': 'Main phone could not do this: $e'});
        }
      } else {
        _json(res, HttpStatus.notFound, {'ok': false, 'error': 'not_found'});
      }
    } catch (e) {
      debugPrint('Sync request failed: $e');
    } finally {
      await res.close();
    }
  }

  /// IPv4 addresses of this phone on Wi-Fi / hotspot, for the other phones.
  static Future<List<String>> localAddresses() async {
    try {
      final list = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return [
        for (final i in list)
          for (final a in i.addresses) a.address,
      ];
    } catch (_) {
      return const [];
    }
  }
}
