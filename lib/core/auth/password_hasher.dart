import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// PBKDF2-HMAC-SHA256. Only the salted hash is stored, never the password.
class PasswordHasher {
  PasswordHasher._();

  /// Rounds used for new passwords. Each user row keeps its own count, so
  /// this can be raised later without locking anybody out. Chrome runs this
  /// code much slower than a phone, so the browser (test only) uses fewer.
  static int get defaultRounds => kIsWeb ? 3000 : 10000;

  /// Same as [hash] but on a background isolate, so the screen keeps moving
  /// while the password is processed.
  static Future<String> hashAsync(String password, String salt, {int? rounds}) {
    return compute(_hashTask, <Object>[password, salt, rounds ?? defaultRounds]);
  }

  static Future<bool> verifyAsync(
    String password, {
    required String salt,
    required String expectedHash,
    required int rounds,
  }) {
    return compute(_verifyTask, <Object>[password, salt, expectedHash, rounds]);
  }

  static String newSalt() {
    final random = Random.secure();
    return base64Url.encode(List<int>.generate(16, (_) => random.nextInt(256)));
  }

  static String hash(String password, String salt, {int? rounds}) {
    final count = rounds ?? defaultRounds;
    final prf = Hmac(sha256, utf8.encode(password));
    // One 32-byte block is all that is needed (the SHA-256 output size).
    var u = prf.convert([...base64Url.decode(salt), 0, 0, 0, 1]).bytes;
    final result = List<int>.from(u);
    for (var i = 1; i < count; i++) {
      u = prf.convert(u).bytes;
      for (var j = 0; j < result.length; j++) {
        result[j] ^= u[j];
      }
    }
    return base64Url.encode(result);
  }

  static bool verify(
    String password, {
    required String salt,
    required String expectedHash,
    required int rounds,
  }) {
    final actual = hash(password, salt, rounds: rounds);
    if (actual.length != expectedHash.length) return false;
    // Compare every character so the time taken does not reveal a match.
    var difference = 0;
    for (var i = 0; i < actual.length; i++) {
      difference |= actual.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return difference == 0;
  }
}

// Top-level so they can run on another isolate.
String _hashTask(List<Object> args) =>
    PasswordHasher.hash(args[0] as String, args[1] as String, rounds: args[2] as int);

bool _verifyTask(List<Object> args) => PasswordHasher.verify(
      args[0] as String,
      salt: args[1] as String,
      expectedHash: args[2] as String,
      rounds: args[3] as int,
    );
