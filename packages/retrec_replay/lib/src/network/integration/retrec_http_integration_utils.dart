import 'dart:typed_data';

import '../service/content/retrec_http_content_classifier_service.dart';

/// Shared HTTP integration helpers used by `retrec_replay_http` and `retrec_replay_dio` (exported only via
/// `retrec_replay_internal.dart`).
abstract final class RetrecHttpIntegrationUtils {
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

  /// The `Content-Length` declared by [headers], or `null` when absent, not one number, or not the size of the body as
  /// the app reads it (a content-coded body, which the HTTP stack may have decompressed).
  static int? contentLength(Iterable<MapEntry<String, String>> headers) {
    final values = headerValues(headers, 'content-length');
    final isCoded = contentEncodings(headers).any((encoding) => encoding.trim().toLowerCase() != 'identity');
    final length = values.length == 1 && !isCoded ? int.tryParse(values.single.trim()) : null;
    return length == null || length < 0 ? null : length;
  }

  /// Whether [headers] declare a URL-encoded form body.
  static bool isFormContentType(List<MapEntry<String, String>> headers) =>
      RetrecHttpContentClassifierService.isFormContentType(headers);

  /// [end] without the last character if one of the three bytes before [end] starts a multi-byte UTF-8 sequence.
  static int utf8CharacterEnd(Uint8List bytes, int end) {
    for (var index = end - 1; index >= end - 3; index--) {
      if (bytes[index] & 0xC0 != 0x80) return index;
    }
    return end;
  }
}
