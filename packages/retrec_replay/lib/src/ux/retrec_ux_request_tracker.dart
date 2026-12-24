import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// The start of the first API request recorded after this was handed out by [RetrecUxRequestTracker.nextRequestStart].
final class RetrecUxNextRequestStart {
  RetrecUxNextRequestStart._();

  int? _atMs;

  /// When that request started, or `null` while none has.
  int? get atMs => _atMs;
}

/// Tracks in-flight and recent API requests for UX issue detection (`LongSpinner`, `DeadTap`, `ExcessiveApiCalls`).
/// Mirrors the Android `RetrecUxRequestTracker`.
final class RetrecUxRequestTracker {
  static const int maxStarts = 16;
  static const int maxInFlightMs = 60000;

  final ListQueue<int> _startedAtMs = ListQueue<int>(maxStarts);
  final Map<int, int> _inFlight = <int, int>{};
  int? _evictedUntilMs;

  /// Handed out since the last request started. It only takes a later start, so clearing the history leaves it valid.
  RetrecUxNextRequestStart? _nextStart;
  int? _lastRequestFinishedAtMs;
  bool _isInterceptorInstalled = false;
  int _nextId = 1;

  /// Monotonic clock shared across all API call timing in this isolate so concurrent call intervals compare cleanly.
  final Stopwatch clock = Stopwatch()..start();

  bool get isInterceptorInstalled => _isInterceptorInstalled;

  int get inFlightCount => _inFlight.length;

  int nextRequestId() => _nextId++;

  void onInterceptorInstalled() {
    _isInterceptorInstalled = true;
  }

  void onRequestStarted(int id, {int? atMs}) {
    _isInterceptorInstalled = true;
    final now = atMs ?? clock.elapsedMilliseconds;
    _nextStart?._atMs = now;
    _nextStart = null;
    if (_startedAtMs.length == maxStarts) {
      _evictedUntilMs = _startedAtMs.removeFirst();
    }
    _startedAtMs.addLast(now);
    // Abandoned Dio attempts can outlive their exchanges on screens with no spinner.
    _expireRequests(now);
    _inFlight[id] = now;
  }

  // Unique IDs are inserted in monotonic start order. Inspect only the expired prefix.
  void _expireRequests(int now) {
    while (_inFlight.isNotEmpty) {
      final oldest = _inFlight.keys.first;
      if (now - _inFlight[oldest]! < maxInFlightMs) break;
      _inFlight.remove(oldest);
      _lastRequestFinishedAtMs = now;
    }
  }

  void onRequestFinished(int id, {int? atMs}) {
    if (_inFlight.remove(id) != null) {
      _lastRequestFinishedAtMs = atMs ?? clock.elapsedMilliseconds;
    }
  }

  /// Resolves the continuous quiet duration since [sinceMs] at [sampleAtMs]. Returns `null` while any tracked request
  /// is in flight, otherwise the updated quiet start timestamp. Invokes [onQuiet] once `sampleAtMs - quietSinceMs >= minQuietMs`.
  int? resolveQuiet(
    int? sinceMs,
    int sampleAtMs,
    int minQuietMs,
    void Function(int quietSinceMs, int durationMs) onQuiet, {
    int? firstSeenAtMs,
  }) {
    _expireRequests(sampleAtMs);
    if (_inFlight.isNotEmpty) return null;
    final finishedAtMs = _lastRequestFinishedAtMs;
    final floorMs = firstSeenAtMs ?? sampleAtMs;
    final int quietSinceMs;
    if (sinceMs == null) {
      quietSinceMs = finishedAtMs != null && finishedAtMs >= floorMs ? finishedAtMs : sampleAtMs;
    } else if (finishedAtMs != null && finishedAtMs > sinceMs) {
      quietSinceMs = finishedAtMs;
    } else {
      quietSinceMs = sinceMs;
    }
    final durationMs = sampleAtMs - quietSinceMs;
    if (durationMs >= minQuietMs) {
      onQuiet(quietSinceMs, durationMs);
    }
    return quietSinceMs;
  }

  /// Records the first request that starts after this call. Starts are recorded in time order, so it is the earliest of
  /// them and stays exact however many follow, unlike the bounded history [hasRequestStartedBetween] reads. Every
  /// caller until that start shares one instance.
  RetrecUxNextRequestStart nextRequestStart() => _nextStart ??= RetrecUxNextRequestStart._();

  /// Whether a request started in [fromMs]..[untilMs]. Once older starts are pushed out of the bounded history, any
  /// range that begins at or before the latest of them counts as answered.
  bool hasRequestStartedBetween(int fromMs, int untilMs) {
    final evicted = _evictedUntilMs;
    if (evicted != null && fromMs <= evicted) return true;
    for (final started in _startedAtMs) {
      if (started >= fromMs && started <= untilMs) return true;
    }
    return false;
  }

  void clearHistory() {
    _startedAtMs.clear();
    _evictedUntilMs = null;
  }

  void clear() {
    _startedAtMs.clear();
    _evictedUntilMs = null;
    _inFlight.clear();
    _lastRequestFinishedAtMs = null;
  }

  // Native compares requests within one isolate epoch. No stable identifier or key needs to
  // survive a restart, even for requests whose only distinguishing input is a private header.
  static final _identityEncoder = _newIdentityEncoder();

  static Converter<Object?, Digest> _newIdentityEncoder() {
    final random = Random.secure();
    final key = List<int>.generate(32, (_) => random.nextInt(256));
    return JsonUtf8Encoder().fuse(Hmac(sha256, key));
  }

  /// A 128-bit, isolate-local request fingerprint for overlapping-call detection.
  static String buildCallIdentity(String method, String url, Iterable<MapEntry<String, String>> headers) {
    final pairs =
        [
          for (final entry in headers) [entry.key.toLowerCase(), entry.value],
        ]..sort((a, b) {
          final names = a[0].compareTo(b[0]);
          return names != 0 ? names : a[1].compareTo(b[1]);
        });
    final digest = _identityEncoder.convert([method.toUpperCase(), url, pairs]);
    return digest.toString().substring(0, 32);
  }

  /// Whether a response `Content-Type` header indicates a JSON response (mirrors Android `RetrecUxApiRepeatDetector`).
  static bool isJsonContentType(Iterable<String> contentTypes) {
    for (final raw in contentTypes) {
      final mime = raw.split(';').first.trim().toLowerCase();
      if (mime == 'application/json' || mime == 'text/json' || mime.endsWith('+json')) {
        return true;
      }
    }
    return false;
  }
}
