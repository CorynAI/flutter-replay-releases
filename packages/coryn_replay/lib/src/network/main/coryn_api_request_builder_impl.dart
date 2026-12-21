import '../coryn_api_request.dart';
import '../service/content/coryn_http_content_classifier_service.dart';
import '../service/metadata/coryn_api_metadata_collector_service.dart';
import '../service/redaction/coryn_default_redaction_rules.dart';
import '../service/redaction/coryn_parameter_redactor_service.dart';

/// Internal orchestrator backing the thin public [CorynApiRequestBuilder].
final class CorynApiRequestBuilderImpl {
  CorynApiRequestBuilderImpl({
    required this.captureRequestBody,
    required this.captureResponseBody,
    required Set<String> redactedHeaders,
    required Set<String> skippedHeaders,
    required Set<String> redactedUrlParameters,
    required Set<String> skippedUrlParameters,
  }) : _redactedHeaders = CorynDefaultRedactionRules.lowercaseAll(<String>{
         ...CorynDefaultRedactionRules.defaultRedactedHeaders,
         ...redactedHeaders,
       }),
       _skippedHeaders = CorynDefaultRedactionRules.lowercaseAll(skippedHeaders),
       _redactor = CorynParameterRedactorService(
         CorynDefaultRedactionRules.lowercaseAll(skippedUrlParameters),
         CorynDefaultRedactionRules.lowercaseAll(<String>{
           ...CorynDefaultRedactionRules.defaultRedactedUrlParameters.difference(
             CorynDefaultRedactionRules.wholeNameDefaultUrlParameters,
           ),
           ...redactedUrlParameters,
         }),
       );

  final bool captureRequestBody;
  final bool captureResponseBody;
  final Set<String> _redactedHeaders;
  final Set<String> _skippedHeaders;
  final CorynParameterRedactorService _redactor;

  CorynApiRequest build({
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
  }) {
    final collector = _collector();
    final parameters = collector.parameters(url);
    final headers = collector.headers(requestHeaders);
    final hasResponse = responseCode != null;
    final recordedResponseHeaders = hasResponse ? collector.headers(responseHeaders) : null;
    final endpoint = CorynHttpContentClassifierService.endpoint(url);
    final isMetadataTruncated =
        parameters.isTruncated ||
        headers.isTruncated ||
        (recordedResponseHeaders?.isTruncated ?? false) ||
        endpoint.isTruncated;
    final recordedRequestBody = captureRequestBody ? _requestBody(collector, requestHeaders, requestBody) : null;
    final recordedResponseBody = captureResponseBody ? responseBody : null;
    final truncation = _truncation(
      isMetadataTruncated,
      recordedResponseBody,
      isResponseBodyTruncated,
      isResponseBodyTruncationUnknown,
    );
    return CorynApiRequest(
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
    );
  }

  String? recordableRequestBody(String body, {required String? contentType}) {
    if (contentType == null) return body;
    final headers = <MapEntry<String, String>>[MapEntry<String, String>('content-type', contentType)];
    return _requestBody(_collector(), headers, body);
  }

  /// A collector with this builder's rules, for one report or one `corynRecordableRequestBody` check.
  CorynApiMetadataCollectorService _collector() => CorynApiMetadataCollectorService(
    skippedHeaders: _skippedHeaders,
    redactedHeaders: _redactedHeaders,
    redactor: _redactor,
  );

  /// [body], or `null` for a URL-encoded form with a private field name ([CorynApiMetadataCollectorService.isPrivateForm]).
  /// The form is recognised from the request's own `Content-Type` values in [headers], before the report redacts or
  /// skips them.
  static String? _requestBody(
    CorynApiMetadataCollectorService collector,
    List<MapEntry<String, String>> headers,
    String? body,
  ) {
    if (body == null || !CorynHttpContentClassifierService.isFormContentType(headers)) return body;
    return collector.isPrivateForm(body) ? null : body;
  }

  static CorynApiRequestTruncation? _truncation(
    bool isMetadataTruncated,
    String? responseBody,
    bool isResponseBodyTruncated,
    bool isResponseBodyTruncationUnknown,
  ) {
    if (isMetadataTruncated) return CorynApiRequestTruncation.truncated;
    if (responseBody == null) return null;
    if (isResponseBodyTruncated) return CorynApiRequestTruncation.truncated;
    if (isResponseBodyTruncationUnknown) return CorynApiRequestTruncation.unknown;
    return null;
  }
}
