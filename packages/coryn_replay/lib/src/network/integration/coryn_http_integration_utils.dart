import 'dart:typed_data';

/// Shared HTTP integration helpers used by `coryn_replay_http` and `coryn_replay_dio` (exported only via
/// `coryn_replay_internal.dart`).
abstract final class CorynHttpIntegrationUtils {
  /// Values of header [name] (lowercase) among [headers], matching any key case.
  static List<String> headerValues(Iterable<MapEntry<String, String>> headers, String name) => <String>[
    for (final MapEntry<String, String>(:key, :value) in headers)
      if (key.toLowerCase() == name) value,
  ];

  /// Individual comma-separated `Content-Encoding` tokens from [headers].
  static List<String> contentEncodings(Iterable<MapEntry<String, String>> headers) => <String>[
    for (final value in headerValues(headers, 'content-encoding')) ...value.split(','),
  ];

  /// Comma-joined `Content-Type` values from [headers], or `null` when absent.
  static String? contentType(Iterable<MapEntry<String, String>> headers) {
    final values = headerValues(headers, 'content-type');
    return values.isEmpty ? null : values.join(',');
  }

  /// [end] without the last character if one of the three bytes before [end] starts a multi-byte UTF-8 sequence.
  static int utf8CharacterEnd(Uint8List bytes, int end) {
    for (var index = end - 1; index >= end - 3; index--) {
      if (bytes[index] & 0xC0 != 0x80) return index;
    }
    return end;
  }
}
