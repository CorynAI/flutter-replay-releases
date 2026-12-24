import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:retrec_replay/retrec_replay.dart';
import 'package:retrec_replay/retrec_replay_internal.dart';

import 'previewed_response.dart' if (dart.library.io) 'previewed_response_io.dart';

final Expando<RetrecIgnoreExcessiveApiCalls> _ignoredExcessiveApiCalls = Expando<RetrecIgnoreExcessiveApiCalls>();
final Expando<RetrecIgnoreApiError> _ignoredApiErrors = Expando<RetrecIgnoreApiError>();

/// Convenience helpers for setting [RetrecIgnoreExcessiveApiCalls] and [RetrecIgnoreApiError] on a `package:http`
/// [http.BaseRequest] in memory. The markers are never sent over the network.
extension RetrecHttpRequestUxExtension on http.BaseRequest {
  /// Sets whether this request is excluded from `ExcessiveApiCalls` UX issue detection.
  /// Pass `true` (default) to ignore, or `false` to keep included (overriding any client-level predicate).
  void retrecIgnoreExcessiveApiCalls([bool ignore = true]) {
    _ignoredExcessiveApiCalls[this] = RetrecIgnoreExcessiveApiCalls(ignore);
  }

  /// Sets whether this request is excluded from `ApiError` UX issue detection (see [RetrecIgnoreApiError]).
  /// Pass `true` (default) to ignore, or `false` to keep included (overriding any client-level predicate).
  void retrecIgnoreApiError([bool ignore = true]) {
    _ignoredApiErrors[this] = RetrecIgnoreApiError(ignore);
  }
}

/// Called with every report; return a modified copy to redact it further, or `null` to skip it.
typedef RetrecApiRequestTransform = RetrecApiRequest? Function(RetrecApiRequest request);

/// Builds the app's own response again when [RetrecHttpClient] previews a response body, for an inner client whose
/// [http.StreamedResponse] subclass the app relies on (casts to it, reads its fields or calls its methods). [original]
/// is the inner client's response as it returned it, and [stream] carries its body: the original bytes, which the
/// client copies for the preview as the app reads them. Return a response of the app's own type made from [original]'s
/// fields and [stream], or `null` for a type the builder does not know: the client then returns the response it builds
/// itself.
///
/// [stream] must be listened to once, by the app through the returned response; never read `original.stream`, which
/// [stream] reads. Returning [original] itself keeps that response and its body unchanged: the client then reports the
/// exchange at once, without a response body. A builder that throws makes the client return [original] unrecorded and
/// report the error once through [FlutterError.reportError]; one that listened to [stream] before throwing has taken
/// [original]'s body, which the app can then no longer read. The builder sees only the original response, never what
/// the report records.
typedef RetrecResponseBuilder = http.StreamedResponse? Function(
  http.StreamedResponse original,
  Stream<List<int>> stream,
);

/// An [http.Client] that records requests made while a session records with `Retrec.addApiRequest`, like the Android
/// OkHttp interceptor. A response is reported when the inner client returns it, except one selected for a body preview
/// (`captureResponseBody: true` and a previewable body), which is reported later; such a response whose body the app
/// never reads is not reported (see below). Request headers are copied when the response arrives.
///
/// Credentials in standard authentication/cookie headers and common secret URL parameters are always redacted (or left
/// out when you skip them). `redactedHeaders`, `skippedHeaders`, `redactedUrlParameters` and `skippedUrlParameters` add
/// names to these rules; none lets the value of a default name through; see [RetrecApiRequestBuilder]. [transform]
/// receives the redacted report, and what it returns is redacted by the same rules again.
///
/// Bodies are opt-in. Request bodies are recorded only for [http.Request] with a textual content type and at most 8,192
/// UTF-16 code units. A response preview records up to 8,192 UTF-16 code units, decoded from at most the first 32,768
/// bytes the app consumes (as Latin-1 when the content type's first `charset` parameter names Latin-1 in a form Dart's
/// `Encoding.getByName` knows, otherwise as UTF-8); the report is emitted when those bytes are collected or the body
/// completes or fails, whichever comes first, or, for an eligible whole `gzip` response, at its first non-empty chunk
/// when that still starts with 0x1F (without a preview), so leave [captureResponseBody] off for streams. A body the app
/// listens to and cancels before then is reported without a response body when the cancellation triggers the report
/// (package:http's `RetryClient` cancels the responses it retries), unless the preview's copy of a chunk of that body
/// failed: then a cancellation reports nothing, as before. Such a report is marked truncated only when its metadata was
/// cut. A response selected for a preview whose body the app never listens to, or whose socket it detaches first, is
/// not reported. A whole `gzip` response (not a range) that the inner client already decompressed (`IOClient` does) is
/// previewed; one whose first byte is still 0x1F is not. A `101 Switching Protocols` response, or a 2xx response to
/// `CONNECT`, is reported at once and returned unchanged.
///
/// A request counts as running, for the UX issues that look at running requests, until its response headers arrive; the
/// Android interceptor counts it until the body was read. Without a [transform], a `report` or a subclass, a failed
/// response selected for a preview counts as an `ApiError` at its headers, also when its body is never read.
///
/// The original request and response bytes pass through unchanged. A previewed response has the same fields and final
/// URL; one from `IOClient` is still an `IOStreamedResponse` whose `detachSocket` detaches the original connection. Any
/// other [http.StreamedResponse] subclass that the inner client returns is replaced by a plain one, unless
/// [responseBuilder] builds the app's own type again.
/// If a request or response getter throws after the inner client answers, the recorder skips that exchange
/// and returns the original response with its body unread. It reports the error through [FlutterError.reportError]
/// once per client. A getter that stops recording also leaves the original response unchanged.
/// With request body capture on, an `http.Request` is read through its `bodyBytes` and `body` (with its `encoding`)
/// before it is sent; requests or encodings whose accessors throw, have side effects or return a different value on
/// each read are not supported with capture on. The recorded body is the request's `body` text as it is when this
/// client is called, before the inner client runs: a request whose `finalize()`, or an inner client that removes or
/// rewrites fields before sending, has them recorded as they were, so such clients must leave `captureRequestBody`
/// off. The private fields of a URL-encoded form (see [RetrecApiRequestBuilder]) are redacted by its `Content-Type`
/// then, before the body is kept, and again by the one the report records, so an inner client that changes or removes
/// that header cannot get them recorded. The `report` and `transform` callbacks must not cancel, pause or otherwise drive
/// the response they are called for. When a cancellation triggers the report (the body was cancelled before its
/// report), they run inside that `cancel()` call: before an app data handler that cancels returns, and before the
/// future of a helper such as `first` completes. A report the chunk itself triggered (the preview became full) is
/// emitted after that chunk's handler returns, also when the handler cancels. UI hiding does not mask these fields.
///
/// A report that waits for a body preview is redacted when the response arrives, and only its redacted fields wait with
/// the preview: the client keeps only what the report records, not the raw URL and headers with their credentials and
/// skipped values. With the UX bridge, the repeat-call fingerprint of the raw URL and request headers is also computed
/// then, and only that keyed fingerprint waits; a report emitted at once computes it only when it notifies. A failing
/// fingerprint (a custom URL's `toString` is app code) leaves only the repeat-call notification out.
///
/// Nothing is recorded or copied while no session records ([Retrec.isRecording]), like the Android interceptor. A
/// terminal stop (`Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop) at once drops what the client copied
/// for pending exchanges: the request body of a request still waiting for its response, and a response preview with
/// its redacted report (and the request body kept for it), also while the body is paused, quiet or unread. The garbage
/// collector frees them later; nothing is overwritten. An app pause or a native capture stop drops nothing. The app's
/// request, response and chunks, and what the inner client or the app's callbacks keep, are not the client's copies.
class RetrecHttpClient extends http.BaseClient {
  RetrecHttpClient({
    http.Client? inner,
    bool captureRequestBody = false,
    bool captureResponseBody = false,
    Set<String> redactedHeaders = const <String>{},
    Set<String> skippedHeaders = const <String>{},
    Set<String> redactedUrlParameters = const <String>{},
    Set<String> skippedUrlParameters = const <String>{},
    this.ignoreExcessiveApiCalls,
    this.ignoreApiError,
    this.transform,
    this.responseBuilder,
    void Function(RetrecApiRequest request)? report,
  }) : _inner = inner ?? http.Client(),
       _report = report ?? Retrec.addApiRequest,
       _isDefaultReport = report == null,
       _builder = RetrecApiRequestBuilder(
         captureRequestBody: captureRequestBody,
         captureResponseBody: captureResponseBody,
         redactedHeaders: redactedHeaders,
         skippedHeaders: skippedHeaders,
         redactedUrlParameters: redactedUrlParameters,
         skippedUrlParameters: skippedUrlParameters,
       );

  final http.Client _inner;
  final RetrecApiRequestBuilder _builder;
  final void Function(RetrecApiRequest request) _report;
  final bool _isDefaultReport;
  final bool Function(http.BaseRequest request)? ignoreExcessiveApiCalls;

  /// Whether a request is excluded from `ApiError` UX issue detection, unless the request carries its own
  /// `retrecIgnoreApiError` marker. Called once per [send] while a session records, before the request goes out, also
  /// without the UX bridge; one that throws is reported like a failing [transform] and opts the request out. The
  /// result is sent as [RetrecApiRequest.ignoreApiErrorEvent]: [transform] receives it and can add the opt-out, but its
  /// result cannot drop a resolved one.
  final bool Function(http.BaseRequest request)? ignoreApiError;
  final RetrecApiRequestTransform? transform;

  /// Builds the app's own response type again for a response whose body is previewed (see [RetrecResponseBuilder]).
  /// Called only then: with [captureResponseBody] on, for a previewable body, while a session records, once per
  /// response. Without it, or when it returns `null`, a previewed response is a plain [http.StreamedResponse] (still an
  /// `IOStreamedResponse` for one from `IOClient`, and with its final URL), so a cast to another subclass fails.
  /// A builder's own `IOStreamedResponse` subclass detaches the socket with its own `detachSocket`, which the client
  /// does not see: the exchange of a detached response is then not reported, and its redacted report waits until the
  /// app releases the response or recording ends.
  final RetrecResponseBuilder? responseBuilder;

  /// Resolves [transform] through this client when it emits, so a subclass overriding it controls reporting.
  late final _Reporter _reporter = _Reporter(this);

  /// How many response previews were decoded, for tests; counted only while assertions are enabled.
  @visibleForTesting
  static int debugPreviewDecodeCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    RetrecUxBridge.onApiInterceptorInstalled();
    if (!Retrec.isRecording) return _inner.send(request);
    // Resolved once per attempt, before its UX tracking and timing start. The marker or predicate may have stopped
    // recording: the request then goes out unrecorded.
    final isApiErrorIgnored = _isApiErrorIgnored(request);
    if (!Retrec.isRecording) return _inner.send(request);
    final sessionId = Retrec.sessionId;
    final uxRequestId = RetrecUxBridge.onApiRequestStarted();
    final sentAtUs = RetrecUxBridge.clock.elapsedMicroseconds;
    final isExcessiveIgnored = uxRequestId == null || _isExcessiveApiCallsIgnored(request);
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    // The predicate or the app's error handler may have stopped recording. The request still goes out unchanged and
    // its started request is still finished.
    final requestBodyKey = _builder.captureRequestBody && Retrec.isRecording ? _keepRequestBody(request) : null;
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error) {
      RetrecUxBridge.onApiRequestFinished(uxRequestId);
      final requestBody = _takeRequestBody(requestBodyKey);
      _reporter.emit(
        () => _builder.build(
          url: request.url,
          method: request.method,
          duration: stopwatch.elapsed,
          startedAt: startedAt,
          requestHeaders: _entries(request.headers),
          requestBody: requestBody,
          error: error,
          isCanceled: error is http.RequestAbortedException,
          requestBodySizeBytes: _bodySize(_requestLength(request)),
        ),
        sessionId: sessionId,
        isApiErrorIgnored: isApiErrorIgnored,
      );
      rethrow;
    }
    final requestBody = _takeRequestBody(requestBodyKey);
    final answeredAtUs = RetrecUxBridge.clock.elapsedMicroseconds;
    RetrecUxBridge.onApiRequestFinished(uxRequestId);
    final duration = stopwatch.elapsed;
    // A session that stopped while the request ran records nothing, and nothing is copied.
    if (!Retrec.isRecording || sessionId != Retrec.sessionId) return response;
    // From here on the client only records the answer and never replaces it. The request and response getters are
    // app or inner client code (a custom request or response may read a disposed provider or native handle): they are
    // read once, and a failure returns the inner client's response unchanged and unrecorded.
    final String method;
    final Uri url;
    final int statusCode;
    final Map<String, String> responseHeaders;
    final List<MapEntry<String, String>> requestEntries;
    final List<MapEntry<String, String>> responseEntries;
    final int? requestLength;
    final int? responseLength;
    try {
      method = request.method;
      url = request.url;
      statusCode = response.statusCode;
      requestEntries = _entries(request.headers);
      responseHeaders = response.headers;
      responseEntries = _entries(responseHeaders);
      requestLength = _requestLength(request);
      final isCoded = _encodings(responseEntries).any((encoding) => encoding.trim().toLowerCase() != 'identity');
      responseLength = isCoded ? null : response.contentLength;
    } catch (error, stack) {
      _reporter.reportCallbackFailure(error, stack);
      return response;
    }
    // Those getters may have stopped recording.
    if (!Retrec.isRecording) return response;
    _PreviewStream? stream;
    try {
      // Request presence ended at the response headers even for an unread body. The separate repeat-call notification
      // waits for the report filter, which may depend on the response preview.
      // The app takes over the connection of a 101 response or a successful CONNECT: there is no body to preview.
      final isTunnel =
          statusCode == 101 || (method.toUpperCase() == 'CONNECT' && statusCode >= 200 && statusCode < 300);
      final preview = _builder.captureResponseBody && !isTunnel ? _responsePreview(statusCode, responseEntries) : null;
      // The report records the headers as sent (finalized by the inner client, which sets a multipart boundary) and
      // received, copied now.
      final build = _successReport(
        _builder,
        url: url,
        method: method,
        duration: duration,
        startedAt: startedAt,
        requestHeaders: requestEntries,
        requestBody: requestBody,
        responseCode: statusCode,
        responseHeaders: responseEntries,
        requestBodySizeBytes: _bodySize(requestLength),
        responseBodySizeBytes: responseLength,
      );
      if (preview == null) {
        // Emitted before this returns, so the notification is made only when the filtered report still counts the call:
        // nothing is fingerprinted for a report that `transform` drops or opts out. This closure is never kept.
        _reporter.emit(
          build,
          sessionId: sessionId,
          notifyCall: isExcessiveIgnored
              ? null
              : () => _callNotification(
                  _reporter,
                  method,
                  url,
                  requestEntries,
                  responseEntries,
                  statusCode,
                  sentAtUs,
                  answeredAtUs,
                  hasBody: requestLength != 0,
                )?.call(),
          isApiErrorIgnored: isApiErrorIgnored,
        );
        return response;
      }
      // A previewed report waits for the body, possibly until a terminal stop. Its metadata is redacted now and only the
      // result waits, never the URL or the header entries, which hold values the report leaves out. The builder reads
      // only these copies and the URL, so building later gave the same metadata. `transform` and `report` run later.
      // What waits is made by static helpers: a closure made in this method would keep its context, with the request.
      final RetrecApiRequest redacted;
      try {
        redacted = build();
      } catch (error, stack) {
        // As a failed build of a report emitted now: nothing is recorded or notified for this exchange.
        RetrecSdkFailures.report('http: report', error, stack);
        return response;
      }
      // The builder reads the URL's getters, app code for a custom URL, which may have stopped recording: nothing is
      // fingerprinted or kept then.
      if (!Retrec.isRecording) return response;
      // Only a pending preview's notification is made now, so it waits without the raw URL and header entries. A failed
      // fingerprint only leaves the call out.
      final notifyCall = isExcessiveIgnored
          ? null
          : _callNotification(
              _reporter,
              method,
              url,
              requestEntries,
              responseEntries,
              statusCode,
              sentAtUs,
              answeredAtUs,
              hasBody: requestLength != 0,
            );
      // The URL's `toString` or the app's error handler may have stopped recording: the response stays unchanged.
      if (!Retrec.isRecording) return response;
      // Keep the headers-time notification for the unfiltered client, even if nobody consumes the body.
      // Subclasses may override the transform getter, which must be resolved only at report time.
      final notifyNow = notifyCall != null && runtimeType == RetrecHttpClient && transform == null ? notifyCall : null;
      final notifyAtReport = notifyNow == null ? notifyCall : null;
      // A failure counts at the headers, as on Android, also when the app never reads the body. Only without a
      // `transform`, `report` or subclass, which decide about the report later.
      final isFailureDetectable = runtimeType == RetrecHttpClient && transform == null && _isDefaultReport;
      final isFailureDetected = !isApiErrorIgnored && isFailureDetectable && RetrecUxBridge.detectApiFailure(redacted);
      final previewStream = _PreviewStream(
        preview,
        _previewReport(
          _reporter,
          redacted,
          notifyAtReport,
          sessionId: sessionId,
          isApiErrorIgnored: isApiErrorIgnored || isFailureDetected,
        ),
      );
      stream = previewStream;
      _debugTrack(request, previewStream);
      final http.StreamedResponse previewed;
      final bool isOriginalKept;
      try {
        final body = previewStream.bind(response.stream);
        // The app's builder gets the original response and its bytes, never the report.
        final built = responseBuilder?.call(response, body);
        isOriginalKept = identical(built, response);
        previewed = built ?? previewedResponse(response, statusCode, responseHeaders, body, previewStream._release);
      } catch (error, stack) {
        // The response's other getters and the builder are app or inner client code too. Nothing listened to its body
        // yet, unless a builder did before it threw.
        previewStream._release();
        _reporter.reportCallbackFailure(error, stack);
        return response;
      }
      // Those getters or the builder may have stopped recording, which dropped the preview.
      if (!Retrec.isRecording) {
        previewStream._release();
        return response;
      }
      // Only once the app is certain to get its response: a failure leaves no notification without its exchange, and
      // the report of the preview never notifies again.
      notifyNow?.call();
      if (isOriginalKept) {
        // The app reads the original body, which the preview never sees: the exchange is reported now, without it.
        previewStream._take(hasBody: false)?.call();
        return response;
      }
      return previewed;
    } catch (error, stack) {
      // The SDK's own bookkeeping failed: nothing more is recorded or kept for this exchange.
      stream?._release();
      RetrecSdkFailures.report('http: response', error, stack);
      return response;
    }
  }

  /// Copies the request body into the runtime and returns the key it is kept under, or `null` when none was kept.
  /// [send] holds only the key while the inner client runs, so a terminal stop drops the copy.
  Object? _keepRequestBody(http.BaseRequest request) {
    final body = _safeRequestBody(request);
    if (body == null) return null;
    final key = Object();
    if (!RetrecRequestBodies.keep(key, body)) return null;
    _debugTrack(request, key);
    return key;
  }

  static String? _takeRequestBody(Object? key) {
    if (key == null) return null;
    final body = RetrecRequestBodies.of<String>(key);
    RetrecRequestBodies.release(key);
    return body;
  }

  /// The latest key each request's copies were kept under, held weakly; recorded only while assertions are enabled.
  static final Expando<WeakReference<Object>> _debugCopyKeys = Expando<WeakReference<Object>>();

  static void _debugTrack(http.BaseRequest request, Object key) {
    assert(() {
      _debugCopyKeys[request] = WeakReference<Object>(key);
      return true;
    }());
  }

  /// Whether the SDK still keeps copies for the latest exchange of [request]: its request body while the inner client
  /// runs, then a response preview with its report data until the report. For tests; `false` without assertions.
  @visibleForTesting
  static bool debugKeepsCopies(http.BaseRequest request) {
    final key = _debugCopyKeys[request]?.target;
    return key != null && RetrecRequestBodies.of<Object>(key) != null;
  }

  /// The repeat-call notification of an exchange, which may wait for a previewed body's report, or `null` when its
  /// optional fingerprint failed or the session stopped: only the call is then left out, never the report or the
  /// preview. Its keyed fingerprint of the raw URL and request headers and its other fields are computed now, so the
  /// notification keeps only them: never the URL, the header entries, the request, the response or the client. Called
  /// only with the UX bridge, while a session records.
  static void Function()? _callNotification(
    _Reporter reporter,
    String method,
    Uri url,
    List<MapEntry<String, String>> requestHeaders,
    List<MapEntry<String, String>> responseHeaders,
    int statusCode,
    int sentAtUs,
    int answeredAtUs, {
    required bool hasBody,
  }) {
    // The closure below captures only the values it reads, not the URL, the raw header entries or `rawUrl`.
    final String rawUrl;
    try {
      // A custom URL's `toString` is app code.
      rawUrl = url.toString();
    } catch (error, stack) {
      reporter.reportCallbackFailure(error, stack);
      return null;
    }
    // It may have stopped recording: nothing is fingerprinted then.
    if (!Retrec.isRecording) return null;
    final String? identity;
    final bool isJsonResponse;
    try {
      // A body is not compared, so a request with one has no identity, as on Android.
      identity = hasBody ? null : RetrecUxBridge.buildCallIdentity(method, rawUrl, requestHeaders);
      isJsonResponse = RetrecUxBridge.isJsonContentType(_values(responseHeaders, 'content-type'));
    } catch (error, stack) {
      RetrecSdkFailures.report('http: call identity', error, stack);
      return null;
    }
    final isSuccessful = statusCode >= 200 && statusCode < 300;
    return () => RetrecUxBridge.onApiCallFinished(
      identity: identity,
      method: method,
      sentAtUs: sentAtUs,
      answeredAtUs: answeredAtUs,
      isSuccessful: isSuccessful,
      isJsonResponse: isJsonResponse,
    );
  }

  bool _isExcessiveApiCallsIgnored(http.BaseRequest request) {
    final marker = _ignoredExcessiveApiCalls[request];
    if (marker != null) return marker.ignore;
    try {
      // A subclass may override the getter: reading it runs app code too, after the UX request started.
      final predicate = ignoreExcessiveApiCalls;
      return predicate != null && predicate(request);
    } catch (error, stack) {
      _reporter.reportCallbackFailure(error, stack);
      return true;
    }
  }

  /// The request's own marker wins over [ignoreApiError]. A predicate (or a subclass's getter) that fails is the app's
  /// error and opts the request out, like a failing [ignoreExcessiveApiCalls]; one is not called after a stop.
  bool _isApiErrorIgnored(http.BaseRequest request) {
    final marker = _ignoredApiErrors[request];
    if (marker != null) return marker.ignore;
    try {
      final predicate = ignoreApiError;
      return predicate != null && Retrec.isRecording && predicate(request);
    } catch (error, stack) {
      _reporter.reportCallbackFailure(error, stack);
      return true;
    }
  }

  /// The preview of a response whose body is text in an encoding the SDK can read, otherwise `null`. Reads the headers
  /// copied for the report, so the response's getters run once.
  static _ResponsePreview? _responsePreview(int statusCode, List<MapEntry<String, String>> headers) {
    final encodings = _encodings(headers);
    final isGzip = RetrecApiRequestBuilder.isWholeGzip(
      statusCode,
      encodings,
      hasContentRange: _values(headers, 'content-range').isNotEmpty,
    );
    final contentType = _contentType(headers);
    final isPreviewable = RetrecApiRequestBuilder.isPreviewableBody(contentType, isGzip ? const <String>[] : encodings);
    return isPreviewable ? _ResponsePreview(contentType!, isGzip: isGzip) : null;
  }

  /// Builds the report, without a response body, from copied values only: a closure made here keeps no request,
  /// response or client alive. It still holds the raw URL and header entries, so it is called before [send] returns and
  /// never kept.
  static RetrecApiRequest Function() _successReport(
    RetrecApiRequestBuilder builder, {
    required Uri url,
    required String method,
    required Duration duration,
    required DateTime startedAt,
    required List<MapEntry<String, String>> requestHeaders,
    required String? requestBody,
    required int responseCode,
    required List<MapEntry<String, String>> responseHeaders,
    required int? requestBodySizeBytes,
    required int? responseBodySizeBytes,
  }) =>
      () => builder.build(
        url: url,
        method: method,
        duration: duration,
        startedAt: startedAt,
        requestHeaders: requestHeaders,
        requestBody: requestBody,
        responseCode: responseCode,
        responseHeaders: responseHeaders,
        requestBodySizeBytes: requestBodySizeBytes,
        responseBodySizeBytes: responseBodySizeBytes,
      );

  /// Emits [redacted], the report built at the response headers, with the preview's body. Holds only that report and
  /// the notification, both free of raw metadata. The preview is taken and decoded only inside the build callback,
  /// which `_Reporter.emit` runs once it confirmed that a session records. The preview left the shared state before
  /// (see [_PreviewStream._take]), so this is its only use.
  static _PreviewReport _previewReport(
    _Reporter reporter,
    RetrecApiRequest redacted,
    void Function()? notifyCall, {
    required String? sessionId,
    required bool isApiErrorIgnored,
  }) =>
      (_ResponsePreview? preview, {required bool isUnknown}) => reporter.emit(
        () {
          if (preview == null) return redacted;
          final (:text, :isTruncated) = preview.takeResult();
          // [redacted] was built without a body, so the builder's rules for a form are applied here.
          final body = text == null
              ? null
              : retrecRecordableBody(
                  reporter._client._builder,
                  text,
                  contentType: preview.contentType,
                  isTruncated: isTruncated || isUnknown,
                );
          return _withResponseBody(redacted, body, isTruncated: isTruncated, isUnknown: isUnknown);
        },
        notifyCall: notifyCall,
        sessionId: sessionId,
        isApiErrorIgnored: isApiErrorIgnored,
      );

  /// [report], built by the builder without a response body, with the previewed [body] and the truncation mark the
  /// builder gives a report with that body: a cut in the metadata (the only mark [report] can have) wins, then the
  /// body's [isTruncated], then [isUnknown]; no body adds no mark. Its maps are [report]'s, which is used once. A field
  /// added to [RetrecApiRequest] must be copied here too, as in [RetrecApiRequest.withIgnoreApiErrorEvent].
  static RetrecApiRequest _withResponseBody(
    RetrecApiRequest report,
    String? body, {
    required bool isTruncated,
    required bool isUnknown,
  }) {
    if (body == null) return report;
    final bodyTruncation = isTruncated
        ? RetrecApiRequestTruncation.truncated
        : isUnknown
        ? RetrecApiRequestTruncation.unknown
        : null;
    return RetrecApiRequest(
      endpoint: report.endpoint,
      method: report.method,
      durationMs: report.durationMs,
      headers: report.headers,
      body: report.body,
      urlParams: report.urlParams,
      responseCode: report.responseCode,
      responseHeaders: report.responseHeaders,
      responseBody: body,
      error: report.error,
      startedAtUnixMs: report.startedAtUnixMs,
      truncation: report.truncation ?? bodyTruncation,
      ignoreExcessiveApiCalls: report.ignoreExcessiveApiCalls,
      ignoreApiErrorEvent: report.ignoreApiErrorEvent,
      isCanceled: report.isCanceled,
      requestBodySizeBytes: report.requestBodySizeBytes,
      responseBodySizeBytes: report.responseBodySizeBytes,
    );
  }

  /// A body its declared encoding cannot decode is not previewed; any other failure is the SDK's.
  String? _safeRequestBody(http.BaseRequest request) {
    try {
      return _requestBody(request);
    } on FormatException {
      return null;
    } catch (error, stack) {
      RetrecSdkFailures.report('http: request body preview', error, stack);
      return null;
    }
  }

  String? _requestBody(http.BaseRequest request) {
    if (request is! http.Request) return null;
    final contentType = _contentType(request.headers.entries);
    final isPreviewable = RetrecApiRequestBuilder.isPreviewableBody(contentType, _encodings(request.headers.entries));
    if (!isPreviewable) return null;
    final isBounded = request.bodyBytes.length <= RetrecApiRequestBuilder.maxFieldSize * 4;
    if (!isBounded) return null;
    final String body;
    try {
      body = request.body;
    } on FormatException {
      return null;
    } catch (error, stack) {
      // The request's encoding is app code.
      _reporter.reportCallbackFailure(error, stack);
      return null;
    }
    if (body.length > RetrecApiRequestBuilder.maxFieldSize) return null;
    // A form is redacted by the Content-Type it is sent with, before it is kept: the inner client may change
    // that header before the report reads it. The builder checks the recorded one again.
    return retrecRecordableBody(_builder, body, contentType: contentType, isTruncated: false);
  }

  static List<String> _values(Iterable<MapEntry<String, String>> headers, String name) =>
      RetrecHttpIntegrationUtils.headerValues(headers, name);

  static List<String> _encodings(Iterable<MapEntry<String, String>> headers) =>
      RetrecHttpIntegrationUtils.contentEncodings(headers);

  static String? _contentType(Iterable<MapEntry<String, String>> headers) =>
      RetrecHttpIntegrationUtils.contentType(headers);

  /// The length alone: the body is not read for it. A custom request that cannot tell it has no known length.
  static int? _requestLength(http.BaseRequest request) {
    try {
      return request.contentLength;
    } catch (_) {
      return null;
    }
  }

  /// `package:http` gives a request without a body the length 0.
  static int? _bodySize(int? requestLength) => requestLength == 0 ? null : requestLength;

  static List<MapEntry<String, String>> _entries(Map<String, String> headers) =>
      headers.entries.toList(growable: false);

  @override
  void close() => _inner.close();
}

/// Emits reports and reports app callback failures once per client. Holds the client, never a request or response.
final class _Reporter {
  _Reporter(this._client);

  final RetrecHttpClient _client;
  final RetrecIntegrationCallbackFailureReporter _callbackFailureReporter = RetrecIntegrationCallbackFailureReporter(
    library: 'retrec_replay_http',
    contextDescription: 'in an app callback or request conversion used by RetrecHttpClient',
  );

  /// Diagnostics never break the app's request. A failure to build the report is the SDK's and goes to the native
  /// error reporting; a failing [transform] or `report` callback, or the request's encoding, is the app's and goes to
  /// [FlutterError.reportError] once per client. [isApiErrorIgnored] is set on the report before [transform]; a
  /// transform may add it, and a report it returns without it gets it back. A report of a request sent in another
  /// session than [sessionId] is dropped.
  void emit(
    RetrecApiRequest Function() build, {
    void Function()? notifyCall,
    required String? sessionId,
    required bool isApiErrorIgnored,
  }) {
    final RetrecApiRequest request;
    try {
      if (!Retrec.isRecording || sessionId != Retrec.sessionId) return;
      final built = build();
      request = isApiErrorIgnored ? built.withIgnoreApiErrorEvent() : built;
    } catch (error, stack) {
      RetrecSdkFailures.report('http: report', error, stack);
      return;
    }
    try {
      // A failed request's report runs the request's getters, and a subclass may override the transform getter:
      // either may stop recording.
      if (!Retrec.isRecording) return;
      final transform = _client.transform;
      if (!Retrec.isRecording) return;
      final transformed = transform == null ? request : transform(request);
      // A transform may stop recording.
      if (transformed == null || !Retrec.isRecording) return;
      final redacted = transform == null ? transformed : retrecRedactedRequest(_client._builder, transformed);
      final recorded = isApiErrorIgnored && !redacted.ignoreApiErrorEvent
          ? redacted.withIgnoreApiErrorEvent()
          : redacted;
      if (!recorded.ignoreExcessiveApiCalls) notifyCall?.call();
      // A notification made now reads the URL's `toString`, app code for a custom URL, and may report its failure to
      // the app's error handler: either may stop recording.
      if (!Retrec.isRecording) return;
      _client._report(recorded);
    } catch (error, stack) {
      reportCallbackFailure(error, stack);
    }
  }

  void reportCallbackFailure(Object error, StackTrace stack) => _callbackFailureReporter.reportOnce(error, stack);
}

/// Builds and emits a previewed body's report, with the body of the preview it is given.
typedef _PreviewReport = void Function(_ResponsePreview? preview, {required bool isUnknown});

/// The previewed body. The runtime keeps its preview and the callback that emits the report (with the report redacted at
/// the response headers, which holds the request body when captured) under this stream until the report is emitted or
/// the socket is detached, so a terminal stop drops them also while the body is paused, quiet or unread, and a response
/// the app keeps keeps neither.
final class _PreviewStream {
  _PreviewStream(_ResponsePreview preview, _PreviewReport report) {
    RetrecRequestBodies.keep(this, (preview, report));
  }

  /// The preview failed to copy a chunk; Dart then cancels a `cancelOnError` subscription before it delivers that
  /// error, so from then on a cancellation reports nothing, as at b6b6996.
  bool _isCopyFailed = false;

  (_ResponsePreview, _PreviewReport)? get _pending => RetrecRequestBodies.of(this);

  void _release() => RetrecRequestBodies.release(this);

  /// Takes the pending report out of the shared state: an app cancelling the body from its handler, or a `report`
  /// callback cancelling it, can then neither lose the report nor the event that triggered it.
  void Function()? _take({bool isUnknown = false, bool hasBody = true}) {
    final pending = _pending;
    _release();
    if (pending == null) return null;
    final (preview, report) = pending;
    final body = hasBody ? preview : null;
    return () => report(body, isUnknown: isUnknown);
  }

  /// A body cancelled before its report is reported without a response body, after the cancellation reached the source,
  /// with the cancel future returned unchanged; its bytes are released.
  Future<void> _cancel(StreamSubscription<List<int>> source) {
    final report = _take(hasBody: false);
    final cancelled = source.cancel();
    if (!_isCopyFailed) report?.call();
    return cancelled;
  }

  /// The app's bytes and errors are forwarded unchanged, before the report is emitted. The preview copies its bounded
  /// part of a chunk before the app gets it, so an app changing the chunk in place cannot change the report. Nothing is
  /// copied once the session stopped: a terminal stop dropped the preview.
  Stream<List<int>> bind(Stream<List<int>> source) => _CancellingStream(source, _cancel).transform(
    StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleData: (List<int> data, EventSink<List<int>> sink) {
        final preview = _pending?.$1;
        try {
          preview?.add(data);
        } catch (_) {
          _isCopyFailed = true;
          rethrow;
        }
        final report = (preview?.isFull ?? false) ? _take() : null;
        sink.add(data);
        report?.call();
      },
      handleError: (Object error, StackTrace stack, EventSink<List<int>> sink) {
        final report = _take(isUnknown: true);
        sink.addError(error, stack);
        report?.call();
      },
      handleDone: (EventSink<List<int>> sink) {
        final report = _take();
        sink.close();
        report?.call();
      },
    ),
  );
}

/// The response body as the inner client gives it. Its subscription is the inner one, with every member delegated; only
/// `cancel` goes through [_onCancel], which cancels the inner one, so the pending report is emitted when the app
/// cancels the body. The app listens to the transformer's own subscription on top of it, so its streaming behaviour is
/// the transformer's, as without this.
final class _CancellingStream extends Stream<List<int>> {
  _CancellingStream(this._source, this._onCancel);

  final Stream<List<int>> _source;
  final Future<void> Function(StreamSubscription<List<int>> source) _onCancel;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _CancellingSubscription(
    _source.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError),
    _onCancel,
  );
}

final class _CancellingSubscription implements StreamSubscription<List<int>> {
  _CancellingSubscription(this._source, this._onCancel);

  final StreamSubscription<List<int>> _source;
  final Future<void> Function(StreamSubscription<List<int>> source) _onCancel;

  @override
  Future<void> cancel() => _onCancel(_source);

  @override
  void onData(void Function(List<int> data)? handleData) => _source.onData(handleData);

  @override
  void onError(Function? handleError) => _source.onError(handleError);

  @override
  void onDone(void Function()? handleDone) => _source.onDone(handleDone);

  @override
  void pause([Future<void>? resumeSignal]) => _source.pause(resumeSignal);

  @override
  void resume() => _source.resume();

  @override
  bool get isPaused => _source.isPaused;

  @override
  Future<E> asFuture<E>([E? futureValue]) => _source.asFuture<E>(futureValue);
}

/// Keeps the first bytes of a textual body (enough for 8,192 characters) and decodes them once, when reported, with a
/// decoder that never throws on malformed or split multi-byte sequences. A `gzip` body whose first byte is 0x1F may
/// still be compressed and is not previewed. Single use: [takeResult] hands the kept bytes to the decoder and empties
/// the preview.
final class _ResponsePreview {
  _ResponsePreview(this.contentType, {required this._isGzip})
    : _isLatin1 = Encoding.getByName(RetrecApiRequestBuilder.charset(contentType)) == latin1;

  /// UTF-8 needs at most 4 bytes per character.
  static const int _maxBytes = RetrecApiRequestBuilder.maxFieldSize * 4;

  /// Enough to decode more than 8,192 UTF-16 code units: more than 3 bytes per code unit (the most UTF-8 needs, also
  /// for malformed sequences), plus a byte-order mark the decoder drops at the start and a split last character cut
  /// before decoding, up to 3 bytes each.
  static const int _maxDecodedBytes = RetrecApiRequestBuilder.maxFieldSize * 3 + 1 + 3 + 3;

  /// The response's `Content-Type` values, joined with commas, as read at its headers.
  final String contentType;
  final bool _isLatin1;
  final bool _isGzip;

  /// Must stay copying: [add] gives it views of the app's chunks, which it copies before the app gets them.
  final BytesBuilder _bytes = BytesBuilder(copy: true);
  bool _hasMore = false;
  bool _isCompressed = false;
  bool _isTaken = false;

  /// Enough bytes were kept, the body is longer than the preview, or it is not previewed.
  bool get isFull => _isCompressed || _hasMore || _bytes.length >= _maxBytes;

  /// The previewed text and whether the body had more, from one decode. Takes the kept bytes without copying them, so
  /// it is called once, after the last [add]: the report takes the preview after it left the shared state.
  ({String? text, bool isTruncated}) takeResult() {
    assert(!_isTaken, 'a response preview is taken once');
    _isTaken = true;
    if (_isCompressed) return (text: null, isTruncated: false);
    final preview = RetrecApiRequestBuilder.preview(_decode());
    return (text: preview.text, isTruncated: _hasMore || preview.isTruncated);
  }

  void add(List<int> data) {
    assert(!_isTaken, 'a taken response preview collects nothing');
    if (isFull) {
      _hasMore = true;
      return;
    }
    if (_isGzip && _bytes.isEmpty && data.isNotEmpty && data.first == 0x1f) {
      _isCompressed = true;
      return;
    }
    final remaining = _maxBytes - _bytes.length;
    final isTooLong = data.length > remaining;
    if (isTooLong) {
      // A `Uint8List` is passed as a view of its bounded part, so the builder's copy, made at once, is the only one. Any
      // other list (also another typed list, whose view would be of its bytes, not its elements) is cut with its own
      // `sublist`, which reads each kept element once and throws before the builder keeps any.
      _bytes.add(data is Uint8List ? Uint8List.sublistView(data, 0, remaining) : data.sublist(0, remaining));
      _hasMore = true;
      return;
    }
    _bytes.add(data);
  }

  String _decode() {
    assert(() {
      RetrecHttpClient.debugPreviewDecodeCount++;
      return true;
    }());
    // A copying builder's `takeBytes` returns a view of its buffer and clears it, without the copy `toBytes` makes. The
    // view only lives for this decode, and both decoders copy what they read into a new string.
    final bytes = _bytes.takeBytes();
    if (_isLatin1) return latin1.decode(bytes);
    // Decoding ends at a whole character: a split last one would take the decoder's slow path for the whole preview.
    final isLong = bytes.length > _maxDecodedBytes;
    return utf8.decode(
      isLong
          ? Uint8List.sublistView(bytes, 0, RetrecHttpIntegrationUtils.utf8CharacterEnd(bytes, _maxDecodedBytes))
          : bytes,
      allowMalformed: true,
    );
  }
}
