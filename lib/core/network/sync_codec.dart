import 'dart:convert';
import 'dart:typed_data';

/// JSON cannot carry blobs, so a blob travels as a map with the key `$b` holding base64.
class SyncCodec {
  SyncCodec._();

  static Object? encode(Object? v) {
    if (v is Uint8List) return {r'$b': base64Encode(v)};
    if (v is List) return [for (final e in v) encode(e)];
    if (v is Map) return {for (final e in v.entries) '${e.key}': encode(e.value)};
    return v;
  }

  static Object? decode(Object? v) {
    if (v is Map) {
      if (v.length == 1 && v.containsKey(r'$b')) {
        return base64Decode(v[r'$b'] as String);
      }
      return {for (final e in v.entries) '${e.key}': decode(e.value)};
    }
    if (v is List) return [for (final e in v) decode(e)];
    return v;
  }

  static List<Object?>? args(Object? v) =>
      v == null ? null : [for (final e in (v as List)) decode(e)];
}
