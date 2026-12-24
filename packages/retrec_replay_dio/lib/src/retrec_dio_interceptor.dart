import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:retrec_replay/retrec_replay.dart';
import 'package:retrec_replay/retrec_replay_internal.dart';

import 'retrec_json_preview.dart';

/// Key in `RequestOptions.extra` / `Options.extra` for per-request `ExcessiveApiCalls` ignore control.
/// Accepts either a [RetrecIgnoreExcessiveApiCalls] instance or a [bool] (`true` to ignore, `false` to keep included).
const String retrecIgnoreExcessiveApiCallsKey = 'retrecIgnoreExcessiveApiCalls';

/// Key in `RequestOptions.extra` / `Options.extra` for per-request `ApiError` ignore control.
/// Accepts either a [RetrecIgnoreApiError] instance or a [bool] (`true` to ignore, `false` to keep included).
const String retrecIgnoreApiErrorKey = 'retrecIgnoreApiError';

/// Convenience helpers for setting [RetrecIgnoreExcessiveApiCalls] and [RetrecIgnoreApiError] on Dio [Options].
extension RetrecOptionsUxExtension on Options {
  /// Sets whether this request is excluded from `ExcessiveApiCalls` UX issue detection.
  Options retrecIgnoreExcessiveApiCalls([bool ignore = true]) {
    extra = <String, dynamic>{...?extra, retrecIgnoreExcessiveApiCallsKey: RetrecIgnoreExcessiveApiCalls(ignore)};
    return this;
  }

  /// Sets whether this request is excluded from `ApiError` UX issue detection (see [RetrecIgnoreApiError]).
  Options retrecIgnoreApiError([bool ignore = true]) {
    extra = <String, dynamic>{...?extra, retrecIgnoreApiErrorKey: RetrecIgnoreApiError(ignore)};
    return this;
  }
}

/// Convenience helpers for setting [RetrecIgnoreExcessiveApiCalls] and [RetrecIgnoreApiError] on Dio [RequestOptions].
extension RetrecRequestOptionsUxExtension on RequestOptions {
  /// Sets whether this request is excluded from `ExcessiveApiCalls` UX issue detection.
  ///
  /// Like [retrecIgnoreApiError], it replaces `extra` with a copy, so a const or shared map stays unchanged.
  RequestOptions retrecIgnoreExcessiveApiCalls([bool ignore = true]) {
    extra = <String, dynamic>{...extra, retrecIgnoreExcessiveApiCallsKey: RetrecIgnoreExcessiveApiCalls(ignore)};
    return this;
  }

  /// Sets whether this request is excluded from `ApiError` UX issue detection (see [RetrecIgnoreApiError]).
  ///
  /// Like [RetrecOptionsUxExtension.retrecIgnoreApiError], it replaces `extra` with a copy that holds the other entries
  /// and the marker: it works on an unmodifiable map (`extra: const {}`), leaves that map unchanged, and never marks
  /// other options that share it.
  RequestOptions retrecIgnoreApiError([bool ignore = true]) {
    extra = <String, dynamic>{...extra, retrecIgnoreApiErrorKey: RetrecIgnoreApiError(ignore)};
    return this;
  }
}

/// Called with every report; return a modified copy to redact it further, or `null` to skip it.
typedef RetrecDioRequestTransform = RetrecApiRequest? Function(RetrecApiRequest request);

/// A Dio interceptor that records requests made while a session records with `Retrec.addApiRequest`, like the Android
/// OkHttp interceptor.
///
/// Add it last so its request body and start time are taken after the other interceptors changed the request:
/// `dio.interceptors.add(RetrecDioInterceptor())`. It records an exchange when its `onResponse` or `onError` runs for
/// the options its `onRequest` saw. Dio skips the interceptors after one that completes an exchange, so such an
/// exchange is not recorded: one that an earlier interceptor completes in `onResponse` or `onError` with
/// `handler.resolve(response)` or `handler.reject(error)` (an error that a token-refresh or fallback interceptor
/// resolves, a response or error that it maps to another error), and, wherever this interceptor is, one that an
/// interceptor completes in `onRequest` (a cache). Where a handler's `resolve` or `reject` has the optional second
/// argument, passing `true` lets the following response or error interceptors run, and the exchange is then recorded
/// like any other: an earlier interceptor's `handler.reject(error, true)` in `onResponse`, or `handler.next(error)`
/// in `onError` (which every supported Dio version has), hands the error to this interceptor's `onError`, and an
/// `onRequest` that runs after this interceptor took its snapshot can call `handler.resolve(response, true)` or
/// `handler.reject(error, true)` and have the exchange recorded. A request such an interceptor sends again with
/// `dio.fetch` passes through the interceptors again and is recorded as its own request, unless an interceptor
/// completes it first. Similarly, an exchange whose `onResponse`/`onError` is bypassed via `handler.resolve`/`reject`
/// without `true` cannot signal request completion to `LongSpinner` detection until its options are collected or
/// the bounded in-flight timeout expires.
/// Dio still runs the later error interceptors for an error of type
/// `DioExceptionType.cancel`, even one an earlier interceptor rejects with the default arguments, so such an error
/// reaches this interceptor's `onError`; it is recorded only if it matches a pending request. Added before interceptors
/// that complete exchanges in `onResponse` or `onError`, it records those exchanges, but takes the request body and
/// start time before the interceptors after it change the request, and does not record a request whose options an
/// interceptor after it replaces (for example `handler.next(options.copyWith())`). An interceptor after it that changes
/// the base URL, path or method of the same options object before the exchange completes makes the exchange unrecorded;
/// one that clears its `data`, or replaces it with a different string or another object, gets it recorded without the
/// request body: strings are compared by content, byte arrays, maps and lists by live object identity. An options
/// object used for overlapping requests (sent again while a request of it is pending), whose route changed while a
/// request of it was pending, sent while no session recorded, or sent with data or headers this interceptor could not
/// read while taking its snapshot before sending (with request body capture on; that exchange included), is recorded
/// with the endpoint and method only (and the error type) from then on, for as long as it is reused, also for
/// sequential retries: which request a completion of it belongs to is not knowable. URL, query and request headers are
/// read from the options when the exchange completes, so values the app changes after sending are recorded as changed;
/// a value that cannot be read then gets that exchange recorded with endpoint and method only, without affecting later
/// requests. A request whose URL cannot be parsed is recorded with the endpoint `<invalid URL>`, its method and its
/// error type only; when only the endpoint cannot be formatted (a port too large for an `int`), just the endpoint is
/// `<invalid URL>` and the rest of the report is recorded as usual. When earlier interceptors can complete or reject
/// exchanges without this interceptor seeing them, send retries with fresh options (`options.copyWith()`): a reused
/// options object is matched by base URL, path and method only, and its saved request body is recorded only while its
/// data is still the same object, also when that object is changed in place. At most eight request snapshots are kept
/// per options object, the oldest dropped first; which of more than eight concurrent exchanges of one options object
/// goes unrecorded depends on their completion order. A recorded response that a later interceptor rejects to the error
/// interceptors is recorded once only when the error carries that same response: a rejection without it is recorded as
/// the error of another pending request of the same options, if there is one. Apart from cancellations (below), an
/// error another interceptor forwards is recorded for its request only when it keeps that request's options object, not
/// a copy (`copyWith`). A response is attributed to the request it was first seen with, also when its data or headers
/// could not be read then, or when it was first seen in an error recorded as a cancellation (an HTTP error that reached
/// this interceptor after its token was cancelled): an interceptor that hands it to another request (reassigning its
/// `requestOptions`) gets that request recorded without the response. A response object this interceptor never saw
/// before is recorded as Dio presents it, unless it carries the `Headers` object (or, for a stream, the `ResponseBody`)
/// of a response first seen with another request, or of one whose origin could not be established then (one of its
/// getters threw, or it carried another request's parts): then its request is recorded without it, and that object
/// keeps its first origin. Interceptors that fabricate or re-point responses are the app's responsibility.
/// A response whose data or `Headers` object cannot be read (a `Response` subclass whose getter throws) gets its request
/// recorded without it too. When an exchange's own response then has a status, header map or body preview that cannot
/// be read, that exchange is recorded with the endpoint and method only. One whose `requestOptions` cannot be read
/// completes no request (its request stays pending, like one another interceptor completes) and, when this interceptor
/// had not seen it before, is never recorded with any request. Each response getter is read at most once per callback,
/// the status and header values only for an exchange recorded with the response. Whatever recording does or fails to
/// do, this interceptor hands Dio the response or error it received, once.
///
/// A request cancelled with a `CancelToken` is recorded with its endpoint and method only, marked as cancelled (so it is
/// no `ApiError`) and with the error `DioException`, at the time this interceptor's `onError` observes the cancellation (two reports of one shared
/// cancellation can carry different times). An error that is a token's cancellation, or whose options identify a
/// cancelled token (also a copy of the cancellation, or an HTTP error queued before it), is recorded as that
/// cancellation for a pending request of the token; a cancel-type error for which no cancelled token is identified uses
/// only a pending request of its own options. Dio gives every request a token cancels the same exception, which names
/// one of them or none, so attribution among requests sharing a token or an options object is best effort, and
/// cancellation reports carry the endpoint and method only. A request sent with the token whose exchange an earlier
/// interceptor completed (not recorded) stays pending, so a cancellation can be recorded for it instead of for a
/// cancelled request, and a cancelled request then goes unrecorded. Cancellation is recorded only for a token set on
/// the options before this interceptor's `onRequest`: add it after interceptors that assign or replace
/// `options.cancelToken`.
///
/// Credentials in standard authentication/cookie headers and common secret URL parameters are always redacted (or left
/// out when you skip them). `redactedHeaders`, `skippedHeaders`, `redactedUrlParameters` and `skippedUrlParameters` add
/// names to these rules; none lets the value of a default name through; see [RetrecApiRequestBuilder]. [transform]
/// receives the redacted report, and what it returns is redacted by the same rules again. Bodies are opt-in and recorded
/// only when textual: a request body only when at most 8,192 UTF-16 code units, otherwise not at all, and a response
/// body up to its first 8,192 UTF-16 code units, marked truncated when longer. Recorded data is a `String`, bytes
/// (decoded as UTF-8) or a `Map`/`List` of plain JSON values, a request one only with a JSON content type: `FormData`
/// and form-encoded `Map` data are skipped, while a form-encoded body passed as a `String` or `Uint8List` is recorded
/// with its private fields redacted (see [RetrecApiRequestBuilder]), judged by its `Content-Type` both before its body
/// is kept and when its exchange completes, so a later interceptor that changes or removes that header cannot get them
/// recorded. Streamed responses are never read. A response with several content types is previewed only when all
/// are textual. A `gzip` response records no body: an interceptor cannot see whether a custom Dio `Transformer` or
/// `responseDecoder` handed the app still-compressed data in another form. Set `previewDecompressedGzipResponses` only
/// when the adapter decompresses gzip (the default adapter does) and no custom transformer or decoder hands the app
/// still-compressed data; a whole `gzip` response (not a range) is then previewed when there is no custom
/// `responseDecoder` and its data is a decoded JSON `Map`, a `List` that is not a `List<int>`, a `String` (also a
/// decoded bare JSON string) not starting with U+001F, or, with `ResponseType.bytes`, a byte list not starting with
/// 0x1F; numbers, booleans and `null` give no preview. With `ResponseType.bytes` any `List<int>` is decoded as UTF-8;
/// outside it, without `gzip`, a `Uint8List` is decoded as UTF-8 and another `List<int>` is recorded as a JSON array.
/// Objects with `toJson` are never converted: Dio converts them when it sends, and a second conversion could change
/// what it sends. So request data holding such an object records no request body, and response data holding one records
/// no response body unless the preview is full before the object is reached (then the text before it, marked
/// truncated). A request body is previewed as Dio's default transformer and encoding send it: with a custom
/// `requestEncoder` only `Uint8List` data, which Dio sends as is, is recorded. An interceptor cannot see the Dio's
/// transformer, so a client whose transformer serialises request data differently (a `SyncTransformer` with its own
/// `jsonEncodeCallback`, or a custom `Transformer` that drops or rewrites fields) can have fields recorded that it
/// never sends: such clients must leave request body capture off. With request body capture on, the request data, its
/// collections and its `Content-Type` and `Content-Encoding` header values are read through their standard interfaces
/// (`List` and `Map` access, `toString()`) before Dio sends them; objects whose accessors throw, have side effects or
/// return a different value on each read are not supported with capture on. Without it the request data is read only to see whether there is any,
/// and only when Dio declared no length for it.
/// When recording ends through `Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop, the interceptor
/// immediately releases its request body snapshots, even for requests that never complete. The app keeps its original
/// data and can still complete or cancel the requests.
/// The `report` and `transform` callbacks must not cancel, pause or otherwise drive the request or response they are
/// called for. UI hiding does not mask these fields. Nothing is recorded while no session records
/// ([Retrec.isRecording]), like the Android interceptor.
class RetrecDioInterceptor extends Interceptor {
  RetrecDioInterceptor({
    bool captureRequestBody = false,
    bool captureResponseBody = false,
    Set<String> redactedHeaders = const <String>{},
    Set<String> skippedHeaders = const <String>{},
    Set<String> redactedUrlParameters = const <String>{},
    Set<String> skippedUrlParameters = const <String>{},
    this._previewDecompressedGzipResponses = false,
    this.ignoreExcessiveApiCalls,
    this.ignoreApiError,
    this.transform,
    void Function(RetrecApiRequest request)? report,
  }) : _report = report ?? Retrec.addApiRequest,
       _builder = RetrecApiRequestBuilder(
         captureRequestBody: captureRequestBody,
         captureResponseBody: captureResponseBody,
         redactedHeaders: redactedHeaders,
         skippedHeaders: skippedHeaders,
         redactedUrlParameters: redactedUrlParameters,
         skippedUrlParameters: skippedUrlParameters,
       );

  final RetrecApiRequestBuilder _builder;
  final void Function(RetrecApiRequest request) _report;
  final bool Function(RequestOptions options)? ignoreExcessiveApiCalls;

  /// Whether a request is excluded from `ApiError` UX issue detection, unless its options carry their own
  /// [retrecIgnoreApiErrorKey] marker. Called once per `onRequest` while a session records, before the request's start
  /// time is taken, also without the UX bridge; one that throws is reported like a failing [transform] and opts the
  /// request out. The result is sent as [RetrecApiRequest.ignoreApiErrorEvent] with every report of that attempt, the
  /// endpoint-only ones included: [transform] receives it and can add the opt-out, but its result cannot drop a
  /// resolved one. Attempts of one options object that overlap (one sent while another is pending) cannot be told apart
  /// when they complete, so they share an opt-out: if one opts out, all of them do, until none of them is pending.
  final bool Function(RequestOptions options)? ignoreApiError;
  final RetrecDioRequestTransform? transform;
  final RetrecIntegrationCallbackFailureReporter _callbackFailureReporter = RetrecIntegrationCallbackFailureReporter(
    library: 'retrec_replay_dio',
    contextDescription: 'in an app callback or request conversion used by RetrecDioInterceptor',
  );

  final bool _previewDecompressedGzipResponses;

  /// Ensures a request bypassed by a later cache/short-circuit interceptor never strands its in-flight UX ID.
  static final Finalizer<int> _abandonedRequestFinalizer = Finalizer<int>(RetrecUxBridge.onApiRequestFinished);

  /// The interceptor API has no identity for one `fetch`: concurrent fetches of one options object pass the same
  /// options, and Dio rejects every request cancelled by one token with one exception naming the options of only one of
  /// them, or none. So each options object keeps a list of its pending attempts, outside the options so that the app
  /// never sees them: every `onRequest` adds one, and every response or error arriving with those options takes the
  /// most recent one, which a retry of the same options after an exchange another interceptor completed needs. Which
  /// start time and body pair with which of two concurrent completions is not knowable. An attempt that never completes
  /// here (another interceptor completed its exchange) stays until its options are collected or until it is the oldest
  /// of more than [_maxPendingRequests] attempts of its options, which is dropped.
  final Expando<List<_Request>> _pendingRequests = Expando<List<_Request>>();

  /// Concurrent fetches of one options object are few; the bound keeps a poller that reuses its options while another
  /// interceptor completes every exchange from keeping a snapshot (and body) per poll.
  static const int _maxPendingRequests = 8;

  /// The pending attempts of each cancel token, held weakly, for a cancellation that names another request's options.
  final Expando<Set<WeakReference<_Request>>> _cancellableRequests = Expando<Set<WeakReference<_Request>>>();

  /// The tokens this interceptor has pending attempts for, held weakly, to recognise their cancellation exception. A
  /// token leaves when its last pending attempt is consumed or dropped.
  final List<WeakReference<CancelToken>> _pendingTokens = <WeakReference<CancelToken>>[];

  /// Cancellation exceptions of tokens that have no pending attempt left: further deliveries of one take nothing.
  final Expando<bool> _exhaustedCancellations = Expando<bool>();

  /// The number of tokens tracked for pending attempts.
  @visibleForTesting
  int get trackedCancelTokenCount => _pendingTokens.length;

  /// Whether a pending attempt of [options] has its request body kept.
  @visibleForTesting
  bool hasRequestBodySnapshot(RequestOptions options) =>
      _pendingRequests[options]?.any((_Request request) => request.body != null) ?? false;

  /// The options each response was first seen with, held weakly, keyed by the response and by what Dio's typed copy of
  /// it shares: its `Headers`, or for `ResponseType.stream` its `ResponseBody`. An interceptor may reassign the
  /// response's `requestOptions` and hand it to another request. A mark is never replaced.
  final Expando<WeakReference<RequestOptions>> _responseOrigins = Expando<WeakReference<RequestOptions>>();

  /// The mark of a response or part whose origin cannot be established: it names no request's options.
  static final WeakReference<RequestOptions> _noOrigin = WeakReference<RequestOptions>(_noOptions);
  static final RequestOptions _noOptions = RequestOptions();

  /// The options each response was recorded with in `onResponse`, held weakly: a later rejection carrying the same
  /// response for the same options was recorded and takes no other attempt.
  final Expando<WeakReference<RequestOptions>> _recordedResponses = Expando<WeakReference<RequestOptions>>();

  /// Options objects whose exchanges cannot be attributed: sent while no session recorded, sent again while a request
  /// of them was pending, or with a pending attempt dropped for another route or by the bound. A completion of them may
  /// be another request's than the attempt it takes, so for the lifetime of the object every exchange is recorded with
  /// the endpoint and method only (and the error type); it still takes a pending attempt of a recorded start, so each
  /// recorded start is reported at most once.
  final Expando<bool> _unattributable = Expando<bool>();

  /// The time and the request body are taken now, before the app can change its data while the request runs.
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    RetrecUxBridge.onApiInterceptorInstalled();
    // Resolved once per attempt, before its start time is taken. The marker or predicate may stop recording: the
    // request then counts as sent while no session records.
    final isApiErrorIgnored = Retrec.isRecording && _isApiErrorIgnored(options);
    if (Retrec.isRecording) {
      final pending = _pendingRequests[options];
      // Read before a failing body read can drop the attempts this one overlaps (see [_Request.isApiErrorIgnored]).
      var isGroupIgnored = false;
      if (pending != null && pending.isNotEmpty) {
        _markUnattributable(options);
        isGroupIgnored = pending.first.isApiErrorIgnored;
      }
      // Dio has already rejected a request whose token is cancelled; its snapshot would never be completed.
      if (options.cancelToken?.isCancelled != true) {
        _snapshotRequest(options, isApiErrorIgnored: isApiErrorIgnored || isGroupIgnored);
      }
    } else {
      _markUnattributable(options);
      // A snapshot left from a session must not be recorded with this request's completion.
      _pendingRequests[options]?.toList().forEach(_consume);
    }
    handler.next(options);
  }

  /// A failing conversion (app objects' `toString`) is the app's, reported once per interceptor; the request is then
  /// recorded with its endpoint and method only.
  void _snapshotRequest(RequestOptions options, {required bool isApiErrorIgnored}) {
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    Object? data;
    String? body;
    String? bodyContentType;
    // Without body capture, or for options whose exchanges cannot be attributed, the data is not read at all.
    if (_builder.captureRequestBody && !(_unattributable[options] ?? false)) {
      try {
        data = options.data;
        body = _requestBody(options, data);
        bodyContentType = body == null ? null : _requestContentType(options);
      } catch (failure, stack) {
        // Its data or headers cannot be read: older attempts of its options are stale, and this request's own
        // exchange is recorded minimally.
        _markUnattributable(options);
        _pendingRequests[options]?.toList().forEach(_consume);
        data = null;
        body = null;
        _reportCallbackFailure(failure, stack);
      }
    }
    final uxRequestId = RetrecUxBridge.onApiRequestStarted();
    final sentAtUs = RetrecUxBridge.clock.elapsedMicroseconds;
    final request = _Request(
      options,
      startedAt: startedAt,
      stopwatch: stopwatch,
      uxRequestId: uxRequestId,
      sentAtUs: sentAtUs,
      isApiErrorIgnored: isApiErrorIgnored,
    );
    if (body != null) request.keepBody(data!, body, contentType: bodyContentType);
    if (uxRequestId != null) {
      _abandonedRequestFinalizer.attach(request, uxRequestId, detach: request);
    }
    final requests = _pendingRequests[options] ??= <_Request>[];
    if (requests.length == _maxPendingRequests) _discard(requests.first);
    // Only on overlap: the attempts it joins share one opt-out, so one that differs from theirs makes it `true`.
    if (requests.isNotEmpty && requests.first.isApiErrorIgnored != request.isApiErrorIgnored) {
      request.isApiErrorIgnored = true;
      for (final pending in requests) {
        pending.isApiErrorIgnored = true;
      }
    }
    requests.add(request);
    final cancelToken = request.cancelToken;
    if (cancelToken != null) _trackCancellation(cancelToken, request);
  }

  void _trackCancellation(CancelToken cancelToken, _Request request) {
    var requests = _cancellableRequests[cancelToken];
    if (requests == null) {
      requests = _cancellableRequests[cancelToken] = <WeakReference<_Request>>{};
      _pendingTokens
        ..removeWhere(_hasNoPendingRequest)
        ..add(WeakReference<CancelToken>(cancelToken));
    }
    requests
      ..removeWhere((WeakReference<_Request> reference) => reference.target == null)
      ..add(request.reference);
  }

  /// Whether [reference]'s token was collected or all its pending attempts were (their options were collected); its
  /// request set is then dropped.
  bool _hasNoPendingRequest(WeakReference<CancelToken> reference) {
    final token = reference.target;
    if (token == null) return true;
    final requests = _cancellableRequests[token];
    requests?.removeWhere((WeakReference<_Request> request) => request.target == null);
    if (requests != null && requests.isNotEmpty) return false;
    _cancellableRequests[token] = null;
    return true;
  }

  /// A response handed to another request than the one it was first seen with records that request without it; one
  /// whose options cannot be read takes no request. Dio gets [response] itself, once, whatever recording it did.
  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    try {
      final answeredAtUs = RetrecUxBridge.clock.elapsedMicroseconds;
      final (:options, :snapshot) = _inspect(response);
      if (options != null) {
        // A response arriving after its token was cancelled belongs to a cancelled request: onError records it.
        final (:request, :isAmbiguous) = _complete(options, isCancelledSkipped: true);
        if (request != null) _recordedResponses[response] = WeakReference<RequestOptions>(options);
        _record(request, snapshot, null, isMinimal: isAmbiguous, answeredAtUs: answeredAtUs);
      }
    } catch (failure, stack) {
      // Not uploaded: the failing value may be the app's.
      _reportCallbackFailure(failure, stack);
    }
    handler.next(response);
  }

  /// Takes the attempt a completion of [options] records, and whether it may be an unrecorded start's completion.
  ({_Request? request, bool isAmbiguous}) _complete(RequestOptions options, {bool isCancelledSkipped = false}) {
    final request = _take(options, isCancelledSkipped: isCancelledSkipped);
    return (request: request, isAmbiguous: _unattributable[options] ?? false);
  }

  /// Reads [response] for one callback, as an app inspection: the options it names, and its snapshot when it is theirs.
  ///
  /// A response is its options' when every mark of it, its own and its `Headers` object's (and `ResponseBody`'s), names
  /// them. It is marked with the options it names when first seen, before its other getters run, so that a getter that
  /// throws now and reads later cannot make a later request its first; one whose options cannot be read then is marked
  /// with [_noOrigin]. Its options, headers and data are each read once, on their own, so that a getter that throws
  /// leaves the others read: a part first seen with a response that is not its options' (one of its getters threw, or a
  /// mark conflicts) is marked with [_noOrigin]. A mark is never replaced, and one whose options were collected matches
  /// no live options. It runs also while no session records, so that a response first seen then keeps its origin. A
  /// getter that throws is the app's failure, reported only while a session records, the only time it changes a report.
  ({RequestOptions? options, _ResponseSnapshot? snapshot}) _inspect(Response<dynamic> response) {
    var isCertain = true;
    T? read<T>(T Function() getter) {
      try {
        return getter();
      } catch (failure, stack) {
        isCertain = false;
        if (Retrec.isRecording) _reportCallbackFailure(failure, stack);
        return null;
      }
    }

    final options = read(() => response.requestOptions);
    // First sight: marked before the getters that may throw now and read later.
    final origin = _responseOrigins[response] ??= options == null ? _noOrigin : WeakReference<RequestOptions>(options);
    final headers = read(() => response.headers);
    final data = read<Object?>(() => response.data);
    final body = data is ResponseBody ? data : null;
    final isOwn =
        isCertain && identical(origin.target, options) && _mayBelongTo(headers, options) && _mayBelongTo(body, options);
    // Unmarked parts join an established origin; otherwise theirs cannot be established either.
    final partOrigin = isOwn ? origin : _noOrigin;
    if (headers != null) _responseOrigins[headers] ??= partOrigin;
    if (body != null) _responseOrigins[body] ??= partOrigin;
    return (options: options, snapshot: isOwn ? _ResponseSnapshot(response, options!, data, headers!) : null);
  }

  /// Whether [part] of a response (its `Headers` or `ResponseBody`) is unmarked or marked with [options].
  bool _mayBelongTo(Object? part, RequestOptions? options) {
    if (part == null) return true;
    final mark = _responseOrigins[part];
    return mark == null || identical(mark.target, options);
  }

  /// An error of a cancelled token, whatever its type, is recorded as the cancellation: with the endpoint and method
  /// only, as the DioException, at the time this interceptor observes it. Its token is the tracked token whose
  /// `cancelError` it is, otherwise the token of its options when that is cancelled (a copy of the cancellation, or a
  /// queued error of the request). It takes a pending attempt of its options sent with that token, otherwise the most
  /// recent pending attempt of that token: Dio gives every request a token cancels the same exception, which names one
  /// of them or none, so which request it belongs to is not knowable. Any other error of type `DioExceptionType.cancel`
  /// takes only a pending attempt of its own options. An error carrying the very response already recorded in
  /// `onResponse` is not recorded again; one carrying a response first seen with other options (a refresh request's)
  /// or one that cannot be read records its own request without that response. Any other response an error carries,
  /// also one a cancellation is recorded without, is read once and marked with its origin as in `onResponse`. An error
  /// whose `response` getter throws is recorded like one without a response, so its request still ends; whether it
  /// carried the response recorded in `onResponse` is then not knowable, and it is recorded like such a rejection
  /// without it. Dio gets [err] itself, once, whatever recording it did.
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    try {
      final answeredAtUs = RetrecUxBridge.clock.elapsedMicroseconds;
      final response = _responseOf(err);
      final cancelToken = _cancelledToken(err);
      final isRecorded = response != null && identical(_recordedResponses[response]?.target, err.requestOptions);
      // Read once for every other error, also one recorded without it (a cancellation, a queued 403): a response first
      // seen here keeps its origin, so that a later request handed it, its Headers or its ResponseBody is recorded
      // without them. One recorded in onResponse was marked there.
      final snapshot = response == null || isRecorded ? null : _inspect(response).snapshot;
      if (isRecorded) {
        // Recorded in onResponse.
      } else if (_exhaustedCancellations[err] ?? false) {
        // Every pending attempt of its token was recorded.
      } else if (cancelToken != null) {
        // Whatever its type: an error of a cancelled token's request (a queued 403) belongs to the cancellation.
        final request = _take(err.requestOptions, cancelToken: cancelToken) ?? _takeCancelled(cancelToken);
        _record(request, null, cancelToken.cancelError ?? err, cancelledAt: DateTime.now(), answeredAtUs: answeredAtUs);
      } else if (err.type == DioExceptionType.cancel) {
        _record(_take(err.requestOptions), null, err, cancelledAt: DateTime.now(), answeredAtUs: answeredAtUs);
      } else {
        final (:request, :isAmbiguous) = _complete(err.requestOptions);
        _record(
          request,
          // A response naming other options than the error's is another request's.
          identical(snapshot?.options, err.requestOptions) && !isAmbiguous ? snapshot : null,
          _failure(err),
          isMinimal: isAmbiguous,
          answeredAtUs: answeredAtUs,
        );
      }
    } catch (failure, stack) {
      // Not uploaded: the failing value may be the app's.
      _reportCallbackFailure(failure, stack);
    }
    handler.next(err);
  }

  /// [error]'s response, `null` when it has none or its getter throws (an app's `DioException` subclass): that failure is
  /// the app's, reported only while a session records.
  Response<dynamic>? _responseOf(DioException error) {
    try {
      return error.response;
    } catch (failure, stack) {
      if (Retrec.isRecording) _reportCallbackFailure(failure, stack);
      return null;
    }
  }

  /// Dio also puts objects that are not failures in `error` (the rejected certificate of a `badCertificate`, a String).
  static Object _failure(DioException error) {
    final cause = error.error;
    return cause is Exception || cause is Error ? cause! : error;
  }

  CancelToken? _cancelledToken(DioException error) {
    for (final reference in _pendingTokens) {
      final token = reference.target;
      if (token != null && identical(token.cancelError, error)) return token;
    }
    final named = error.requestOptions.cancelToken;
    return named != null && named.isCancelled ? named : null;
  }

  /// The most recent pending attempt of [options]; for a token's cancellation, only one sent with that token. An
  /// attempt describes the request it was taken for only while the options keep its base URL, path and method
  /// (another interceptor may have completed its exchange unseen and the app reused the options for another request):
  /// any other attempt of [options] is dropped unrecorded, and with none left nothing is recorded. Its request body
  /// is recorded only while the options also keep the data it was taken from (see [_Request.isBodyOf]), so a report
  /// never mixes two request bodies.
  _Request? _take(RequestOptions options, {CancelToken? cancelToken, bool isCancelledSkipped = false}) {
    final requests = _pendingRequests[options];
    if (requests == null) return null;
    requests.where((_Request request) => !request.describes(options)).toList().forEach(_discard);
    for (final request in requests.reversed) {
      if (cancelToken != null && !identical(request.cancelToken, cancelToken)) continue;
      if (isCancelledSkipped && (request.cancelToken?.isCancelled ?? false)) continue;
      return _consume(request);
    }
    return null;
  }

  _Request? _takeCancelled(CancelToken? cancelToken) {
    final references = cancelToken == null ? null : _cancellableRequests[cancelToken];
    if (references == null) return null;
    for (final reference in references.toList().reversed) {
      final request = reference.target;
      if (request == null) continue;
      if (request.describes(request.options)) return _consume(request);
      _discard(request);
    }
    return null;
  }

  /// Marks [options] as unattributable; its pending attempts keep their timing and token but no longer their request
  /// body, which no report of them can use.
  void _markUnattributable(RequestOptions options) {
    if (_unattributable[options] ?? false) return;
    _unattributable[options] = true;
    for (final request in _pendingRequests[options] ?? const <_Request>[]) {
      request.releaseBody();
    }
  }

  /// Drops an attempt whose response may still arrive: its options' exchanges can no longer be attributed.
  void _discard(_Request request) {
    _markUnattributable(request.options);
    _consume(request);
  }

  _Request _consume(_Request request) {
    if (request.uxRequestId != null) {
      _abandonedRequestFinalizer.detach(request);
      RetrecUxBridge.onApiRequestFinished(request.uxRequestId);
    }
    final pending = _pendingRequests[request.options];
    if (pending != null && pending.remove(request) && pending.isEmpty) _pendingRequests[request.options] = null;
    final cancelToken = request.cancelToken;
    final requests = cancelToken == null ? null : _cancellableRequests[cancelToken];
    if (requests != null) {
      requests
        ..remove(request.reference)
        ..removeWhere((WeakReference<_Request> reference) => reference.target == null);
      if (requests.isEmpty) {
        final cancelError = cancelToken!.cancelError;
        if (cancelError != null) _exhaustedCancellations[cancelError] = true;
        _cancellableRequests[cancelToken] = null;
        _pendingTokens.removeWhere(
          (WeakReference<CancelToken> token) => token.target == null || identical(token.target, cancelToken),
        );
      }
    }
    return request;
  }

  /// Diagnostics never break the app's request. A failure to build the report is the SDK's and goes to the native
  /// error reporting; a failing [transform] or `report` callback, or a request URL or header conversion (app objects'
  /// `toString`), is the app's and goes to [FlutterError.reportError] once per interceptor. The URL, method and headers
  /// are read as the options are now: reading them before the request would convert app objects before Dio does. They
  /// and the response status and header values are read once, as app values outside the report building: the UX call
  /// reuses the recorded values. A cancellation's report (with [cancelledAt], at that time with duration zero) and an
  /// [isMinimal] one (an exchange that cannot be attributed, with its attempt's start and duration) have only the
  /// endpoint and the method, and the error type: they convert no header or query parameter of the app.
  void _record(
    _Request? request,
    _ResponseSnapshot? response,
    Object? error, {
    DateTime? cancelledAt,
    bool isMinimal = false,
    int? answeredAtUs,
  }) {
    if (request == null || !Retrec.isRecording || request.sessionId != Retrec.sessionId) return;
    if (cancelledAt != null || isMinimal) {
      _recordMinimal(request, error, cancelledAt: cancelledAt);
      return;
    }
    final options = request.options;
    final Uri url;
    final String method;
    final List<MapEntry<String, String>> requestHeaders;
    final String? requestBody;
    final bool hasBody;
    try {
      url = options.uri;
      method = options.method;
      requestHeaders = _requestHeaders(options);
      // Dio declares the length of any body but a stream, so the app's data getter is read only without one.
      final bodyLength = RetrecHttpIntegrationUtils.contentLength(requestHeaders);
      hasBody = bodyLength == null ? options.data != null : bodyLength > 0;
      requestBody = _builder.captureRequestBody && request.body != null && request.isBodyOf(options.data, _builder)
          ? request.body
          : null;
    } on FormatException {
      // A malformed URL: the request failed for the app already, nothing to report as an app error.
      _recordMinimal(request, error);
      return;
    } catch (failure, stack) {
      // The app's values cannot be read: the exchange is recorded without them.
      _reportCallbackFailure(failure, stack);
      _recordMinimal(request, error);
      return;
    }
    // App code run while the request was read may have stopped recording: the response is then not read.
    if (!Retrec.isRecording) return;
    final received = response == null ? null : _readResponse(response);
    // This exchange's own response cannot be read: no request metadata is recorded with it, and no UX call is made.
    if (response != null && received == null) {
      _recordMinimal(request, error);
      return;
    }
    final statusCode = received?.statusCode;
    final responseHeaders = received?.headers ?? const <MapEntry<String, String>>[];
    final responseBody = received?.body;
    final RetrecApiRequest report;
    try {
      report = _builder.build(
        url: url,
        method: method,
        duration: request.stopwatch.elapsed,
        startedAt: request.startedAt,
        requestHeaders: requestHeaders,
        requestBody: requestBody,
        responseCode: statusCode,
        responseHeaders: responseHeaders,
        responseBody: responseBody?.text,
        isResponseBodyTruncated: responseBody?.isTruncated ?? false,
        // With a response status recorded, it says how the request failed.
        error: statusCode == null ? error : null,
        requestBodySizeBytes: RetrecHttpIntegrationUtils.contentLength(requestHeaders),
        responseBodySizeBytes: RetrecHttpIntegrationUtils.contentLength(responseHeaders),
      );
    } catch (failure, stack) {
      RetrecSdkFailures.report('dio: report', failure, stack);
      _recordMinimal(request, error);
      return;
    }
    final recorded = _emit(report, isApiErrorIgnored: request.isApiErrorIgnored);
    // The callbacks may have changed or disposed of the options and the response: the call is described with the
    // values just recorded.
    if (request.uxRequestId != null &&
        recorded != null &&
        Retrec.isRecording &&
        !_isExcessiveApiCallsIgnored(options, recorded)) {
      RetrecUxBridge.onApiCallFinished(
        // A body is not compared, so a request with one has no identity, as on Android.
        identity: hasBody ? null : RetrecUxBridge.buildCallIdentity(method, url.toString(), requestHeaders),
        method: method,
        sentAtUs: request.sentAtUs,
        answeredAtUs: answeredAtUs ?? RetrecUxBridge.clock.elapsedMicroseconds,
        isSuccessful: statusCode != null && statusCode >= 200 && statusCode < 300,
        isJsonResponse: RetrecUxBridge.isJsonContentType(
          _responseHeaderValues(responseHeaders, Headers.contentTypeHeader),
        ),
      );
    }
  }

  /// The status, header values and body preview of [response], each read once, here, for the report and the UX call
  /// alike. `null` when one cannot be read: the exchange is then recorded with the endpoint and method only. A status or
  /// header map that cannot be read is reported with the static reason `dio: report` only, never the app's exception
  /// or stack; a body preview that fails (app data) is the app's error.
  ({int? statusCode, List<MapEntry<String, String>> headers, ({String text, bool isTruncated})? body})? _readResponse(
    _ResponseSnapshot response,
  ) {
    final int? statusCode;
    final List<MapEntry<String, String>> headers;
    final bool hasContentRange;
    try {
      statusCode = response.source.statusCode;
      final map = response.headers.map;
      headers = _entries(map);
      // For the gzip decision, from the map itself: a key without a value is a range too, and has no entry.
      hasContentRange =
          _previewDecompressedGzipResponses && map.keys.any((String key) => key.toLowerCase() == 'content-range');
    } catch (_) {
      RetrecSdkFailures.report('dio: report', null, null);
      return null;
    }
    try {
      return (
        statusCode: statusCode,
        headers: headers,
        body: _responseBody(response, statusCode, headers, hasContentRange: hasContentRange),
      );
    } catch (failure, stack) {
      _reportCallbackFailure(failure, stack);
      return null;
    }
  }

  /// A marker or predicate that cannot be read or fails is the app's error and leaves the call out.
  bool _isExcessiveApiCallsIgnored(RequestOptions options, RetrecApiRequest report) {
    if (report.ignoreExcessiveApiCalls) return true;
    try {
      final marker = options.extra[retrecIgnoreExcessiveApiCallsKey];
      if (marker is RetrecIgnoreExcessiveApiCalls) return marker.ignore;
      if (marker is bool) return marker;
      final predicate = ignoreExcessiveApiCalls;
      return predicate != null && predicate(options);
    } catch (failure, stack) {
      _reportCallbackFailure(failure, stack);
      return true;
    }
  }

  /// The options' own marker wins over [ignoreApiError]. A marker or predicate (or a subclass's getter) that cannot be
  /// read or fails is the app's error and opts the request out, like one for `ExcessiveApiCalls`; a predicate is not
  /// called after a stop.
  bool _isApiErrorIgnored(RequestOptions options) {
    try {
      final marker = options.extra[retrecIgnoreApiErrorKey];
      if (marker is RetrecIgnoreApiError) return marker.ignore;
      if (marker is bool) return marker;
      final predicate = ignoreApiError;
      return predicate != null && Retrec.isRecording && predicate(options);
    } catch (failure, stack) {
      _reportCallbackFailure(failure, stack);
      return true;
    }
  }

  /// The endpoint, method, timing and error type only. It reads no app value, and an endpoint that cannot be built is
  /// recorded as [RetrecApiRequestBuilder.invalidUrlEndpoint].
  void _recordMinimal(_Request request, Object? error, {DateTime? cancelledAt}) {
    final options = request.options;
    final RetrecApiRequest report;
    try {
      final endpoint = _endpoint(options);
      final minimal = _builder.build(
        url: endpoint ?? Uri(),
        method: options.method,
        duration: cancelledAt == null ? request.stopwatch.elapsed : Duration.zero,
        startedAt: cancelledAt ?? request.startedAt,
        requestHeaders: const <MapEntry<String, String>>[],
        error: error,
        isCanceled: cancelledAt != null,
      );
      report = endpoint == null ? _withInvalidUrl(minimal) : minimal;
    } catch (failure, stack) {
      RetrecSdkFailures.report('dio: minimal report', failure, stack);
      return;
    }
    _emit(report, isApiErrorIgnored: request.isApiErrorIgnored);
  }

  /// [isApiErrorIgnored] is set on the report before [transform]; a transform may add it, and a report it returns
  /// without it gets it back.
  RetrecApiRequest? _emit(RetrecApiRequest built, {required bool isApiErrorIgnored}) {
    // App code run while the report was built (a `toString`, the app's error handler) may have stopped recording.
    if (!Retrec.isRecording) return null;
    try {
      final report = isApiErrorIgnored ? built.withIgnoreApiErrorEvent() : built;
      final transform = this.transform;
      // So may a subclass's transform getter.
      if (!Retrec.isRecording) return null;
      final transformed = transform == null ? report : transform(report);
      // A transform may stop recording.
      if (transformed == null || !Retrec.isRecording) return null;
      final redacted = transform == null ? transformed : retrecRedactedRequest(_builder, transformed);
      final recorded = isApiErrorIgnored && !redacted.ignoreApiErrorEvent
          ? redacted.withIgnoreApiErrorEvent()
          : redacted;
      _report(recorded);
      return recorded;
    } catch (failure, stack) {
      _reportCallbackFailure(failure, stack);
      return null;
    }
  }

  /// The request URL without its query, resolved by Dio from the base URL and path only: no app header or query
  /// parameter is converted. `null` for a malformed URL.
  static Uri? _endpoint(RequestOptions options) {
    try {
      return RequestOptions(baseUrl: options.baseUrl, path: options.path).uri.replace(query: '');
    } on FormatException {
      return null;
    }
  }

  static RetrecApiRequest _withInvalidUrl(RetrecApiRequest report) => RetrecApiRequest(
    endpoint: RetrecApiRequestBuilder.invalidUrlEndpoint,
    method: report.method,
    durationMs: report.durationMs,
    error: report.error,
    startedAtUnixMs: report.startedAtUnixMs,
    truncation: report.truncation,
    isCanceled: report.isCanceled,
  );

  void _reportCallbackFailure(Object error, StackTrace stack) => _callbackFailureReporter.reportOnce(error, stack);

  static List<MapEntry<String, String>> _requestHeaders(RequestOptions options) {
    final entries = <MapEntry<String, String>>[];
    options.headers.forEach((String key, Object? value) {
      if (value is Iterable<Object?>) {
        for (final item in value) {
          entries.add(MapEntry<String, String>(key, '$item'));
        }
      } else if (value != null) {
        entries.add(MapEntry<String, String>(key, '$value'));
      }
    });
    return entries;
  }

  static List<MapEntry<String, String>> _entries(Map<String, List<String>> map) => <MapEntry<String, String>>[
    for (final MapEntry<String, List<String>>(:key, :value) in map.entries)
      for (final item in value) MapEntry<String, String>(key, item),
  ];

  /// The values of the response header [name] (lowercase) among [headers], in any key case.
  static List<String> _responseHeaderValues(List<MapEntry<String, String>> headers, String name) =>
      RetrecHttpIntegrationUtils.headerValues(headers, name);

  /// From the headers: `RequestOptions.contentType` throws for a list value, which Dio accepts.
  static String? _requestContentType(RequestOptions options) {
    final contentTypes = _headerValues(options.headers, 'content-type');
    return contentTypes.isEmpty ? null : contentTypes.join(',');
  }

  /// A request body is recorded whole or not at all, like the Android interceptor.
  String? _requestBody(RequestOptions options, Object? data) {
    if (data == null) return null;
    final contentType = _requestContentType(options);
    final encodings = _headerValues(options.headers, 'content-encoding');
    final isPreviewable = RetrecApiRequestBuilder.isPreviewableBody(contentType, encodings);
    if (!isPreviewable) return null;
    if (data is! Uint8List && options.requestEncoder != null) return null;
    // Dio JSON-encodes structured data only for a JSON content type; otherwise it is sent differently (a form).
    final isEncodedByDio = data is! String && data is! Uint8List;
    if (isEncodedByDio && !Transformer.isJsonMimeType(contentType)) return null;
    // Longer bytes decode to more code units (more than 3 bytes each, after a byte-order mark the decoder drops).
    if (data is Uint8List && data.length > RetrecApiRequestBuilder.maxFieldSize * 3 + 3) return null;
    final preview = _preview(data);
    if (preview == null || preview.isTruncated) return null;
    // A form is redacted by the Content-Type it has now, before it is kept: a later interceptor may change that
    // header while the data stays the same. The builder checks the recorded one again.
    return retrecRecordableBody(_builder, preview.text, contentType: contentType, isTruncated: false);
  }

  /// Values of the request header [name] (lowercase) in [headers] (any key case, lists and comma-separated values).
  static List<String> _headerValues(Map<String, Object?> headers, String name) {
    final values = <String>[];
    for (final MapEntry<String, Object?>(:key, :value) in headers.entries) {
      if (key.toLowerCase() != name) continue;
      final items = value is Iterable<Object?> ? value : <Object?>[value];
      for (final item in items) {
        if (item != null) values.addAll('$item'.split(','));
      }
    }
    return values;
  }

  /// With `previewDecompressedGzipResponses`, a `gzip` response the adapter may have decompressed is previewed only
  /// without a custom `responseDecoder`, and only when its data is not gzip data: decoded JSON, or text or bytes not
  /// starting with 0x1F (the start of the gzip magic number). In `ResponseType.bytes` only byte lists are previewed, as
  /// bytes. Everything comes from [response]'s snapshot and the [statusCode], [headers] and [hasContentRange] read with
  /// it.
  ({String text, bool isTruncated})? _responseBody(
    _ResponseSnapshot response,
    int? statusCode,
    List<MapEntry<String, String>> headers, {
    required bool hasContentRange,
  }) {
    if (!_builder.captureResponseBody) return null;
    final options = response.options;
    final encodings = _responseHeaderValues(headers, Headers.contentEncodingHeader);
    final isGzip =
        _previewDecompressedGzipResponses &&
        options.responseDecoder == null &&
        RetrecApiRequestBuilder.isWholeGzip(statusCode ?? 0, encodings, hasContentRange: hasContentRange);
    final contentTypes = _responseHeaderValues(headers, Headers.contentTypeHeader);
    final isPreviewable = RetrecApiRequestBuilder.isPreviewableBody(
      contentTypes.isEmpty ? null : contentTypes.join(','),
      isGzip ? const <String>[] : encodings,
    );
    if (!isPreviewable) return null;
    final data = response.data;
    if (options.responseType == ResponseType.bytes) {
      if (data is! List<int>) return null;
      if (isGzip && data.isNotEmpty && data.first == 0x1f) return null;
      return _decode(data);
    }
    if (isGzip && data is String && data.startsWith('\u001f')) return null;
    if (isGzip && data is List<int>) return null;
    // A custom transformer decoded this form. The builder reads field names from form text, not from the JSON preview.
    final isFormText = data is String || data is Uint8List;
    if (!isFormText && RetrecHttpIntegrationUtils.isFormContentType(headers)) return null;
    return _preview(data);
  }

  /// At most [RetrecApiRequestBuilder.maxFieldSize] characters of a body: text as is, bytes decoded as UTF-8 and decoded
  /// JSON (`Map`/`List`) re-encoded. The work is bounded by the preview, not by the body. `null` for anything else.
  static ({String text, bool isTruncated})? _preview(Object? data) => switch (data) {
    String() => RetrecApiRequestBuilder.preview(data),
    final Uint8List bytes => _decode(bytes),
    final Map<Object?, Object?> map => jsonPreview(map),
    final List<Object?> list => jsonPreview(list),
    _ => null,
  };

  /// Bytes (`ResponseType.bytes`, raw request bodies) as UTF-8 text, at most [RetrecApiRequestBuilder.maxFieldSize]
  /// characters; only the bytes that can hold them are decoded. A `Uint8List` is decoded only up to a whole character
  /// within [_maxDecodedBytes] (a split last one would take the decoder's slow path for the whole preview); another
  /// list is app code, read as before.
  static ({String text, bool isTruncated}) _decode(List<int> bytes) {
    const maxBytes = RetrecApiRequestBuilder.maxFieldSize * 4;
    final hasMoreBytes = bytes.length > maxBytes;
    final head = bytes is Uint8List
        ? bytes.length > _maxDecodedBytes
              ? Uint8List.sublistView(bytes, 0, RetrecHttpIntegrationUtils.utf8CharacterEnd(bytes, _maxDecodedBytes))
              : bytes
        : hasMoreBytes
        ? bytes.sublist(0, maxBytes)
        : bytes;
    final preview = RetrecApiRequestBuilder.preview(utf8.decode(head, allowMalformed: true));
    return (text: preview.text, isTruncated: hasMoreBytes || preview.isTruncated);
  }

  /// Enough to decode more than 8,192 UTF-16 code units: more than 3 bytes per code unit (the most UTF-8 needs, also for
  /// malformed sequences), plus a byte-order mark the decoder drops at the start and a split last character cut before
  /// decoding, up to 3 bytes each.
  static const int _maxDecodedBytes = RetrecApiRequestBuilder.maxFieldSize * 3 + 1 + 3 + 3;
}

/// A response as one callback read it, for provenance, the report and the UX call alike: the options it names, its data
/// and its `Headers` object, each read once. Its status and header values are read from [source] only for an exchange
/// recorded with it. It lives for the callback only.
final class _ResponseSnapshot {
  _ResponseSnapshot(this.source, this.options, this.data, this.headers);

  final Response<dynamic> source;
  final RequestOptions options;
  final Object? data;
  final Headers headers;
}

/// The start of a recorded request and its body as sent.
final class _Request {
  _Request(
    this.options, {
    required this.startedAt,
    required this.stopwatch,
    required this.uxRequestId,
    required this.sentAtUs,
    required this.isApiErrorIgnored,
  }) : _cancelToken = options.cancelToken == null ? null : WeakReference<CancelToken>(options.cancelToken!),
       _baseUrl = options.baseUrl,
       _path = options.path,
       _method = options.method;

  final RequestOptions options;
  final int? uxRequestId;
  final int sentAtUs;
  final String? sessionId = Retrec.sessionId;

  /// This attempt's `ApiError` opt-out, resolved in `onRequest` and sent with whichever report records it.
  ///
  /// A completion takes the most recent pending attempt of its options, so with overlapping attempts of one options
  /// object, an error may carry another attempt's opt-out. They therefore share one: an attempt sent while others of
  /// its options are pending is combined with them by logical OR, and every pending attempt of one options object
  /// holds the same value. The trade-off is that an error from an attempt that did not opt out may be kept from
  /// `ApiError` detection, rather than an error from one that did being reported. The group ends when its last pending
  /// attempt is taken or dropped. Later attempts of the same options and attempts of other options (also ones that
  /// share a cancel token) keep their own opt-outs. A dropped attempt (its route changed, see `_take`, or recording
  /// stopped) leaves the group even if its response can still arrive.
  bool isApiErrorIgnored;

  /// Held weakly: Dio's `CancelToken.requestOptions` can hold another request's upload. A collected token is none.
  final WeakReference<CancelToken>? _cancelToken;
  CancelToken? get cancelToken => _cancelToken?.target;
  late final WeakReference<_Request> reference = WeakReference<_Request>(this);
  final String _baseUrl;
  final String _path;
  final String _method;

  final DateTime startedAt;
  final Stopwatch stopwatch;

  /// Held by the runtime, not here, so that a terminal stop releases it also while the app keeps the options of a
  /// request that never completes.
  String? get body => RetrecRequestBodies.of(this);

  /// The data [body] was taken from when it is not a string (a `Map`, `List` or `Uint8List`), held weakly so that a
  /// replaced upload is not kept alive. Nothing is kept without a body.
  WeakReference<Object>? _data;

  /// The `Content-Type` [body] was redacted by.
  String? _bodyContentType;

  /// Does nothing after a terminal stop, also one made by app code while [body] was taken.
  void keepBody(Object data, String body, {required String? contentType}) {
    if (!RetrecRequestBodies.keep(this, body)) return;
    _bodyContentType = contentType;
    if (data is! String) _data = WeakReference<Object>(data);
  }

  void releaseBody() {
    RetrecRequestBodies.release(this);
    _data = null;
    _bodyContentType = null;
  }

  /// Whether [options] still have the route and method this attempt was taken for.
  bool describes(RequestOptions options) =>
      options.baseUrl == _baseUrl && options.path == _path && options.method == _method;

  /// Whether [data] is still what [body] was taken from: a string that [builder] records as the same body, or the same
  /// live object. A collected object matches nothing.
  bool isBodyOf(Object? data, RetrecApiRequestBuilder builder) {
    final body = this.body;
    if (body == null) return false;
    final saved = _data;
    if (saved == null) {
      if (data is! String || data.length > RetrecApiRequestBuilder.maxFieldSize) return false;
      return body == retrecRecordableBody(builder, data, contentType: _bodyContentType, isTruncated: false);
    }
    final target = saved.target;
    return target != null && identical(target, data);
  }
}
