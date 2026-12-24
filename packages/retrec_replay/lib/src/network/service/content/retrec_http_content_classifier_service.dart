import '../redaction/retrec_default_redaction_rules.dart';

/// Internal service for HTTP media-type parsing, body previewability, charset extraction, gzip detection, and endpoint
/// formatting.
abstract final class RetrecHttpContentClassifierService {
  static const String _token = r"[a-zA-Z0-9\-!#$%&'*+.^_`{|}~]+";
  static final RegExp _typeAndSubtype = RegExp('($_token)/($_token)');
  static final RegExp _parameter = RegExp(';[ \\t\\n\\x0B\\f\\r]*(?:($_token)=(?:($_token)|"([^"]*)"))?');

  static bool isPreviewableBody(String? contentType, List<String> contentEncodings) {
    final isContentCoded = contentEncodings.any((String value) => value.trim().toLowerCase() != 'identity');
    if (isContentCoded) return false;
    if (contentType == null) return false;
    return contentType.split(',').every(_isTextual);
  }

  static String? charset(String contentType) {
    final mediaTypes = <({Match media, List<Match> parameters})>[];
    for (final part in contentType.split(',')) {
      final mediaType = _parse(part);
      if (mediaType == null) return null;
      mediaTypes.add(mediaType);
    }
    for (final mediaType in mediaTypes) {
      for (final parameter in mediaType.parameters) {
        if (parameter.group(1)?.toLowerCase() != 'charset') continue;
        final token = parameter.group(2);
        if (token == null) return parameter.group(3);
        final isSingleQuoted = token.length > 2 && token.startsWith("'") && token.endsWith("'");
        return isSingleQuoted ? token.substring(1, token.length - 1) : token;
      }
    }
    return null;
  }

  static bool isWholeGzip(int statusCode, List<String> contentEncodings, {required bool hasContentRange}) =>
      statusCode != 206 &&
      !hasContentRange &&
      contentEncodings.length == 1 &&
      contentEncodings.single.trim().toLowerCase() == 'gzip';

  static ({String text, bool isTruncated}) preview(String text) {
    if (text.length <= RetrecDefaultRedactionRules.maxFieldSize) return (text: text, isTruncated: false);
    return (
      text: RetrecDefaultRedactionRules.safePrefix(text, RetrecDefaultRedactionRules.maxFieldSize),
      isTruncated: true,
    );
  }

  /// Whether a `Content-Type` value has a comma-separated media type whose parsed subtype ([_parse]) is exactly
  /// `x-www-form-urlencoded`, or one that does not parse and mentions it anywhere, so a malformed form type
  /// (`application/x-www-form-urlencoded ; charset=utf-8`) still counts.
  static bool isFormContentType(List<MapEntry<String, String>> headers) {
    for (final MapEntry<String, String>(:key, :value) in headers) {
      if (key.toLowerCase() != 'content-type') continue;
      for (final part in value.split(',')) {
        final media = _parse(part)?.media;
        final isForm = media == null
            ? part.toLowerCase().contains('x-www-form-urlencoded')
            : media.group(2)!.toLowerCase() == 'x-www-form-urlencoded';
        if (isForm) return true;
      }
    }
    return false;
  }

  /// `Uri` parses some parts only when read (a port too large for an `int` throws then).
  /// [sanitizePath] sees the whole path, before it is cut to the field size.
  static ({String value, bool isTruncated}) endpoint(Uri url, {required String Function(String path) sanitizePath}) {
    try {
      return _endpointOf(url, sanitizePath);
    } on FormatException {
      return (value: RetrecDefaultRedactionRules.invalidUrlEndpoint, isTruncated: false);
    }
  }

  static ({String value, bool isTruncated}) _endpointOf(Uri url, String Function(String path) sanitizePath) {
    final result = StringBuffer();
    final isIpv6 = url.host.contains(':');
    final port = url.hasPort && url.port != _defaultPort(url.scheme) ? ':${url.port}' : '';
    final parts = <String>[url.scheme, '://', if (isIpv6) '[', url.host, if (isIpv6) ']', port];
    for (final part in parts) {
      final remaining = RetrecDefaultRedactionRules.maxFieldSize - result.length;
      final isTruncated = part.length > remaining;
      if (isTruncated) {
        result.write(part.substring(0, remaining));
        return (value: result.toString(), isTruncated: true);
      }
      result.write(part);
    }
    // OkHttp records the path of an http(s) URL as at least `/`, the path sent on the wire.
    final isHttp = url.scheme == 'http' || url.scheme == 'https';
    final path = !url.hasEmptyPath
        ? sanitizePath(url.path)
        : isHttp
        ? '/'
        : '';
    final remaining = RetrecDefaultRedactionRules.maxFieldSize - result.length;
    final isPathTruncated = path.length > remaining;
    result.write(isPathTruncated ? path.substring(0, remaining) : path);
    return (value: result.toString(), isTruncated: isPathTruncated);
  }

  static int _defaultPort(String scheme) => switch (scheme) {
    'http' => 80,
    'https' => 443,
    _ => -1,
  };

  /// [value] without the spaces and tabs at either end. Not [String.trim], which also removes line breaks and other
  /// whitespace. An index loop, so a long run of spaces inside the value costs linear time.
  static String _withoutEdgeSpaces(String value) {
    var start = 0;
    var end = value.length;
    while (start < end && _isSpaceOrTab(value.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isSpaceOrTab(value.codeUnitAt(end - 1))) {
      end--;
    }
    return value.substring(start, end);
  }

  static bool _isSpaceOrTab(int unit) => unit == 0x20 || unit == 0x09;

  /// Parsed as OkHttp parses a media type, so a malformed one (`text/ ndjson`, `text/plain ; charset=utf-8`) is
  /// `null`.
  static ({Match media, List<Match> parameters})? _parse(String contentType) {
    final value = _withoutEdgeSpaces(contentType);
    final media = _typeAndSubtype.matchAsPrefix(value);
    if (media == null) return null;
    final parameters = <Match>[];
    var end = media.end;
    while (end < value.length) {
      final parameter = _parameter.matchAsPrefix(value, end);
      if (parameter == null) return null;
      parameters.add(parameter);
      end = parameter.end;
    }
    return (media: media, parameters: parameters);
  }

  /// A malformed media type is not textual on either platform.
  static bool _isTextual(String contentType) {
    final media = _parse(contentType)?.media;
    if (media == null) return false;
    final type = media.group(1)!.toLowerCase();
    final subtype = media.group(2)!.toLowerCase();
    const streamingSubtypes = <String>{'event-stream', 'ndjson', 'x-ndjson', 'json-seq', 'stream+json'};
    if (streamingSubtypes.contains(subtype)) return false;
    return type == 'text' ||
        subtype == 'json' ||
        subtype.endsWith('+json') ||
        subtype == 'xml' ||
        subtype.endsWith('+xml') ||
        subtype == 'x-www-form-urlencoded';
  }
}
