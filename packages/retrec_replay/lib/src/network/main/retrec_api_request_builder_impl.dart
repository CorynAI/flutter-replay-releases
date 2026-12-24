import 'package:flutter/foundation.dart';

import '../retrec_api_request.dart';
import '../service/content/retrec_http_content_classifier_service.dart';
import '../service/metadata/retrec_api_metadata_collector_service.dart';
import '../service/redaction/retrec_default_redaction_rules.dart';
import '../service/redaction/retrec_parameter_redactor_service.dart';

/// Internal orchestrator backing the thin public [RetrecApiRequestBuilder].
final class RetrecApiRequestBuilderImpl {
  RetrecApiRequestBuilderImpl({
    required this.captureRequestBody,
    required this.captureResponseBody,
    required Set<String> redactedHeaders,
    required Set<String> skippedHeaders,
    required Set<String> redactedUrlParameters,
    required Set<String> skippedUrlParameters,
  }) : _redactedHeaders = RetrecDefaultRedactionRules.foldedWith(const <String>{}, redactedHeaders),
       _skippedHeaders = RetrecDefaultRedactionRules.foldedWith(const <String>{}, skippedHeaders),
       _redactor = RetrecParameterRedactorService(
         RetrecDefaultRedactionRules.foldedWith(const <String>{}, skippedUrlParameters),
         RetrecDefaultRedactionRules.foldedWith(const <String>{}, redactedUrlParameters),
       );

  final bool captureRequestBody;
  final bool captureResponseBody;
  final Set<String> _redactedHeaders;
  final Set<String> _skippedHeaders;
  final RetrecParameterRedactorService _redactor;

  RetrecApiRequest build({
    required Uri url,
    required String method,
    required Duration duration,
    required DateTime startedAt,
    required List<MapEntry<String, String>> requestHeaders,
    String? requestBody,
    int? responseCode,
    List<MapEntry<String, String>> responseHeaders = const <MapEntry<String, String>>[],
    String? responseBody,
    bool isResponseBodyTruncated = false,
    bool isResponseBodyTruncationUnknown = false,
    Object? error,
    bool isCanceled = false,
    int? requestBodySizeBytes,
    int? responseBodySizeBytes,
  }) {
    final collector = _collector();
    final parameters = collector.parameters(url);
    final headers = collector.headers(requestHeaders);
    final hasResponse = responseCode != null;
    final recordedResponseHeaders = hasResponse ? collector.headers(responseHeaders) : null;
    final endpoint = collector.endpoint(url);
    final isMetadataTruncated =
        parameters.isTruncated ||
        headers.isTruncated ||
        (recordedResponseHeaders?.isTruncated ?? false) ||
        endpoint.isTruncated;
    final recordedRequestBody = captureRequestBody
        ? _recordableBody(collector, requestHeaders, requestBody, isTruncated: false)
        : null;
    final recordedResponseBody = captureResponseBody
        ? _recordableBody(
            collector,
            responseHeaders,
            responseBody,
            isTruncated: isResponseBodyTruncated || isResponseBodyTruncationUnknown,
          )
        : null;
    final truncation = _truncation(
      isMetadataTruncated,
      recordedResponseBody,
      isResponseBodyTruncated,
      isResponseBodyTruncationUnknown,
    );
    return RetrecApiRequest(
      endpoint: endpoint.value,
      method: method,
      durationMs: duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds,
      headers: headers.values,
      body: recordedRequestBody,
      urlParams: parameters.values,
      responseCode: responseCode,
      responseHeaders: recordedResponseHeaders?.values ?? const <String, List<String>>{},
      responseBody: recordedResponseBody,
      error: error?.runtimeType.toString(),
      startedAtUnixMs: startedAt.millisecondsSinceEpoch,
      truncation: truncation,
      isCanceled: isCanceled,
      requestBodySizeBytes: requestBodySizeBytes,
      responseBodySizeBytes: responseBodySizeBytes,
    );
  }

  RetrecApiRequest redacted(RetrecApiRequest request) {
    final collector = _collector();
    final headers = collector.redactedHeaders(request.headers);
    final body = _recordableBody(collector, _entries(request.headers), request.body, isTruncated: false);
    final urlParams = collector.redactedParameters(request.urlParams);
    final responseHeaders = collector.redactedHeaders(request.responseHeaders);
    final responseBody = _recordableBody(
      collector,
      _entries(request.responseHeaders),
      request.responseBody,
      isTruncated: false,
    );
    final isUnchanged =
        body == request.body &&
        responseBody == request.responseBody &&
        _isSame(headers, request.headers) &&
        _isSame(urlParams, request.urlParams) &&
        _isSame(responseHeaders, request.responseHeaders);
    if (isUnchanged) return request;
    return request.withRedactedFields(
      headers: headers,
      body: body,
      urlParams: urlParams,
      responseHeaders: responseHeaders,
      responseBody: responseBody,
    );
  }

  static bool _isSame(Map<String, List<String>> first, Map<String, List<String>> second) =>
      first.length == second.length && first.entries.every((entry) => listEquals(entry.value, second[entry.key]));

  static List<MapEntry<String, String>> _entries(Map<String, List<String>> headers) => <MapEntry<String, String>>[
    for (final MapEntry(:key, :value) in headers.entries)
      for (final text in value) MapEntry<String, String>(key, text),
  ];

  String? recordableBody(String body, {required String? contentType, required bool isTruncated}) {
    if (contentType == null) return body;
    final headers = <MapEntry<String, String>>[MapEntry<String, String>('content-type', contentType)];
    return _recordableBody(_collector(), headers, body, isTruncated: isTruncated);
  }

  /// A collector with this builder's rules, for one report or one `retrecRecordableBody` check.
  RetrecApiMetadataCollectorService _collector() => RetrecApiMetadataCollectorService(
    skippedHeaders: _skippedHeaders,
    redactedHeaders: _redactedHeaders,
    redactor: _redactor,
  );

  /// [body], redacted field by field when it is a URL-encoded form ([RetrecApiMetadataCollectorService.redactForm]).
  /// The form is recognised from the `Content-Type` values in [headers], those of the message the body belongs to,
  /// before the report redacts or skips them.
  static String? _recordableBody(
    RetrecApiMetadataCollectorService collector,
    List<MapEntry<String, String>> headers,
    String? body, {
    required bool isTruncated,
  }) {
    if (body == null || !RetrecHttpContentClassifierService.isFormContentType(headers)) return body;
    return collector.redactForm(body, isTruncated: isTruncated);
  }

  static RetrecApiRequestTruncation? _truncation(
    bool isMetadataTruncated,
    String? responseBody,
    bool isResponseBodyTruncated,
    bool isResponseBodyTruncationUnknown,
  ) {
    if (isMetadataTruncated) return RetrecApiRequestTruncation.truncated;
    if (responseBody == null) return null;
    if (isResponseBodyTruncated) return RetrecApiRequestTruncation.truncated;
    if (isResponseBodyTruncationUnknown) return RetrecApiRequestTruncation.unknown;
    return null;
  }
}
