import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'sync_server.dart';
import 'sync_status.dart';

class SyncTestResult {
  const SyncTestResult(this.ok, this.message);
  final bool ok;
  final String message;
}

/// The main phone found on the Wi-Fi (IP, port and PIN).
class SyncFound {
  const SyncFound(this.host, this.port, this.pin);
  final String host;
  final int port;
  final String pin;
}

/// Wi-Fi sync, phase 1: the other phones check that the main phone can be
/// reached.
class SyncClient {
  SyncClient._();

  /// Shouts on the Wi-Fi / hotspot and returns the first main phone that
  /// answers, or null. The main phone's IP is the sender of the reply.
  static Future<SyncFound?> discover(
      {Duration wait = const Duration(seconds: 3)}) async {
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      final done = Completer<SyncFound?>();
      sock.listen((event) {
        if (event != RawSocketEvent.read || done.isCompleted) return;
        final d = sock!.receive();
        if (d == null) return;
        try {
          final j = jsonDecode(utf8.decode(d.data, allowMalformed: true));
          if (j is Map &&
              j['app'] == SyncServer.appId &&
              j['pin'] is String &&
              j['port'] is int) {
            done.complete(
                SyncFound(d.address.address, j['port'] as int, j['pin'] as String));
          }
        } catch (_) {}
      });
      final targets = <String>{'255.255.255.255'};
      for (final a in await SyncServer.localAddresses()) {
        final p = a.split('.');
        if (p.length == 4) targets.add('${p[0]}.${p[1]}.${p[2]}.255');
      }
      final msg = utf8.encode('AGS_DISCOVER?');
      for (var i = 0; i < 2; i++) {
        for (final t in targets) {
          sock.send(msg, InternetAddress(t), SyncServer.discoveryPort);
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      return await done.future.timeout(wait, onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      sock?.close();
    }
  }

  static Future<SyncTestResult> test({
    required String host,
    required int port,
    required String pin,
  }) async {
    final ip = InternetAddress.tryParse(host.trim());
    if (ip == null || ip.type != InternetAddressType.IPv4) {
      return const SyncTestResult(
          false, 'Enter the main phone IP like 192.168.1.20');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client
          .getUrl(Uri(scheme: 'http', host: ip.address, port: port, path: '/ping'));
      req.headers.set('x-ags-key', pin);
      final res = await req.close().timeout(const Duration(seconds: 5));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == HttpStatus.unauthorized) {
        return const SyncTestResult(
            false, 'Main phone found, but the PIN is wrong');
      }
      if (res.statusCode != HttpStatus.ok) {
        return SyncTestResult(false, 'Unexpected reply (${res.statusCode})');
      }
      final json = jsonDecode(body);
      if (json is Map && json['app'] == SyncServer.appId) {
        SyncStatus.ok();
        return const SyncTestResult(true, 'Connected to the main phone');
      }
      return const SyncTestResult(
          false, 'Something answered, but it is not the AGS app');
    } on TimeoutException {
      return const SyncTestResult(
          false,
          'No reply. Check the IP, that both phones are on the same Wi-Fi, '
          'and the router allows phone-to-phone (AP isolation off).');
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      if (code == 111 || code == 61) {
        return const SyncTestResult(
            false,
            'Phone reached, but Share data is off on the main phone '
            '(or the port is different).');
      }
      return SyncTestResult(
          false,
          'Cannot connect (${e.osError?.errorCode ?? '-'}: '
          '${e.osError?.message ?? e.message}). Check the Wi-Fi and the IP.');
    } catch (e) {
      return SyncTestResult(false, 'Could not test: $e');
    } finally {
      client.close(force: true);
    }
  }

  /// Sends one request to the main phone and returns its JSON reply.
  /// Throws [SyncException] with a readable message on any failure.
  static Future<Map<String, Object?>> post({
    required String host,
    required int port,
    required String pin,
    required String path,
    Map<String, Object?> body = const {},
  }) async {
    try {
      final out = await _post(
          host: host, port: port, pin: pin, path: path, body: body);
      SyncStatus.ok();
      return out;
    } on SyncException catch (e) {
      // A reply from the main phone (for example "Only PENDING tokens can
      // be edited") still means the connection works.
      if (e.network) {
        SyncStatus.failed(e.message);
      } else {
        SyncStatus.ok();
      }
      rethrow;
    }
  }

  static Future<Map<String, Object?>> _post({
    required String host,
    required int port,
    required String pin,
    required String path,
    Map<String, Object?> body = const {},
  }) async {
    final ip = InternetAddress.tryParse(host.trim());
    if (ip == null || ip.type != InternetAddressType.IPv4) {
      throw const SyncException('Main phone IP is not set. Open Settings.',
          network: true);
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.postUrl(
          Uri(scheme: 'http', host: ip.address, port: port, path: path));
      req.headers.set('x-ags-key', pin);
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      Map<String, Object?> json = const {};
      try {
        final d = jsonDecode(text);
        if (d is Map) json = Map<String, Object?>.from(d);
      } catch (_) {}
      if (res.statusCode == HttpStatus.unauthorized) {
        throw const SyncException('Wrong PIN for the main phone.',
            network: true);
      }
      if (res.statusCode != HttpStatus.ok || json['ok'] != true) {
        throw SyncException(
            (json['error'] as String?) ?? 'Main phone error (${res.statusCode})');
      }
      return json;
    } on SyncException {
      rethrow;
    } on TimeoutException {
      throw const SyncException(
          'Main phone did not reply. Check Wi-Fi and that the main phone app is open.',
          network: true);
    } on SocketException {
      throw const SyncException(
          'Cannot reach the main phone. Check Wi-Fi, IP and that Share data is On on the main phone.',
          network: true);
    } finally {
      client.close(force: true);
    }
  }
}

/// A readable sync failure (shown to the user as is).
class SyncException implements Exception {
  const SyncException(this.message, {this.network = false});
  final String message;

  /// True when the main phone could not be reached (not a normal error
  /// message sent back by the main phone).
  final bool network;

  @override
  String toString() => message;
}
