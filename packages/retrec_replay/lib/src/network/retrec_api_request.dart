import 'package:flutter/foundation.dart';

/// Whether recorded API request data was shortened. Mirrors the Android `RetrecApiRequestTruncation`.
enum RetrecApiRequestTruncation {
  /// At least one field was shortened because of a size limit, or the request URL's query could not be decoded and
  /// its parameters were dropped.
  truncated('TRUNCATED'),

  /// The reporter cannot tell whether all data is complete.
  unknown('UNKNOWN');

  const RetrecApiRequestTruncation(this.nativeName);

  /// Name of the Android enum constant.
  final String nativeName;
}

/// A completed HTTP request reported with `Retrec.addApiRequest`. Mirrors the Android `Retrec.addApiRequest` parameters.
///
/// UI hiding does not mask these fields: omit or redact sensitive values before reporting. A request built by hand
/// bypasses the builder's redaction (`RetrecApiRequestBuilder`); the native recorder still applies its size limits: it
/// keeps at most 16,384 text characters, 64 entries per map, 16 values per entry and 8,192 characters per string.
final class RetrecApiRequest {
  const RetrecApiRequest({
    required this.endpoint,
    required this.method,
    required this.durationMs,
    this.headers = const <String, List<String>>{},
    this.body,
    this.urlParams = const <String, List<String>>{},
    this.responseCode,
    this.responseHeaders = const <String, List<String>>{},
    this.responseBody,
    this.error,
    this.startedAtUnixMs,
    this.truncation = RetrecApiRequestTruncation.unknown,
    this.ignoreExcessiveApiCalls = false,
    this.ignoreApiErrorEvent = false,
    this.isCanceled = false,
    this.requestBodySizeBytes,
    this.responseBodySizeBytes,
  });

  /// Endpoint without query, for example `https://api.example.com/v1/users`.
  final String endpoint;
  final String method;

  /// Time until the response arrived or the request failed: `RetrecHttpClient` stops at the response headers;
  /// `RetrecDioInterceptor` stops when its `onResponse` or `onError` builds the report, so the time includes what
  /// earlier interceptors spent in `onResponse` or `onError` and its own preview work. A Dio cancellation report has
  /// `0`.
  final int durationMs;
  final Map<String, List<String>> headers;
  final String? body;
  final Map<String, List<String>> urlParams;
  final int? responseCode;
  final Map<String, List<String>> responseHeaders;
  final String? responseBody;

  /// Error type name for transport failures, for example `SocketException` (may be an alias with `--obfuscate`).
  final String? error;
  final int? startedAtUnixMs;

  /// `null` means that no recorded field was cut. A body that is not recorded at all (capture off, not textual, not
  /// read, or a response cancelled before its report) is left out without a mark.
  final RetrecApiRequestTruncation? truncation;

  /// Whether this request should be excluded from `ExcessiveApiCalls` UX issue detection. Defaults to `false`.
  final bool ignoreExcessiveApiCalls;

  /// Whether the `ApiError` UX event should be skipped for this request. Defaults to `false`.
  ///
  /// The request is still recorded, keeping its [responseCode] and [error]; only the UX event is skipped. Without the
  /// flag, a failed response such as a real 404 with a `null` [error] still counts as an `ApiError`. Android detects
  /// `ApiError` from the report, so the flag only takes effect with an Android SDK whose `addApiRequest` bridge reads
  /// `ignoreApiErrorEvent`; with an older one the issue may still be reported.
  ///
  /// This is the per-request Boolean of a single report. It is distinct from the `ignoreApiError` predicate callbacks
  /// of `RetrecDioInterceptor` / `RetrecHttpClient` and from the `RetrecIgnoreApiError` markers, whose resolved result
  /// the integrations write into this field.
  final bool ignoreApiErrorEvent;

  /// Whether the app cancelled the request. A cancelled request is no `ApiError`, whatever its [error].
  final bool isCanceled;

  /// Declared body sizes in bytes, or `null` when unknown, for example for a chunked or decompressed body.
  final int? requestBodySizeBytes;
  final int? responseBodySizeBytes;

  /// A copy of this report with every field kept and [ignoreApiErrorEvent] set to [ignore], for example from a
  /// `transform`: `(request) => request.withIgnoreApiErrorEvent()`. The copy shares this report's maps.
  RetrecApiRequest withIgnoreApiErrorEvent([bool ignore = true]) => RetrecApiRequest(
    endpoint: endpoint,
    method: method,
    durationMs: durationMs,
    headers: headers,
    body: body,
    urlParams: urlParams,
    responseCode: responseCode,
    responseHeaders: responseHeaders,
    responseBody: responseBody,
    error: error,
    startedAtUnixMs: startedAtUnixMs,
    truncation: truncation,
    ignoreExcessiveApiCalls: ignoreExcessiveApiCalls,
    ignoreApiErrorEvent: ignore,
    isCanceled: isCanceled,
    requestBodySizeBytes: requestBodySizeBytes,
    responseBodySizeBytes: responseBodySizeBytes,
  );

  /// For the SDK: a copy with the fields that can hold private data replaced.
  @internal
  RetrecApiRequest withRedactedFields({
    required Map<String, List<String>> headers,
    required String? body,
    required Map<String, List<String>> urlParams,
    required Map<String, List<String>> responseHeaders,
    required String? responseBody,
  }) => RetrecApiRequest(
    endpoint: endpoint,
    method: method,
    durationMs: durationMs,
    headers: headers,
    body: body,
    urlParams: urlParams,
    responseCode: responseCode,
    responseHeaders: responseHeaders,
    responseBody: responseBody,
    error: error,
    startedAtUnixMs: startedAtUnixMs,
    truncation: truncation,
    ignoreExcessiveApiCalls: ignoreExcessiveApiCalls,
    ignoreApiErrorEvent: ignoreApiErrorEvent,
    isCanceled: isCanceled,
    requestBodySizeBytes: requestBodySizeBytes,
    responseBodySizeBytes: responseBodySizeBytes,
  );

  /// The maps and their value lists are copied, so later changes to the caller's collections do not reach the result.
  /// `ignoreApiErrorEvent` is sent only when `true`.
  Map<String, Object?> toMap() => <String, Object?>{
    'endpoint': endpoint,
    'method': method,
    'durationMs': durationMs,
    'headers': _copy(headers),
    'body': body,
    'urlParams': _copy(urlParams),
    'responseCode': responseCode,
    'responseHeaders': _copy(responseHeaders),
    'responseBody': responseBody,
    'error': error,
    'startedAtUnixMs': startedAtUnixMs,
    'truncation': truncation?.nativeName,
    if (ignoreApiErrorEvent) 'ignoreApiErrorEvent': true,
    if (isCanceled) 'isCanceled': true,
    'requestBodySizeBytes': ?requestBodySizeBytes,
    'responseBodySizeBytes': ?responseBodySizeBytes,
  };

  static Map<String, List<String>> _copy(Map<String, List<String>> map) => <String, List<String>>{
    for (final MapEntry(:key, :value) in map.entries) key: List<String>.of(value),
  };
}
