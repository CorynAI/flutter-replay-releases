import 'dart:collection';

import 'retrec_ux_issue.dart';
import 'retrec_ux_request_tracker.dart';

/// Callback used by Flutter UX trackers to emit an internal UX event to native Android.
typedef RetrecUxEventSink = void Function(String eventId, {int timePassedMs, int? durationMs});

/// Tracks visible progress indicators and reports `LongSpinner` when an indicator stays visible for at least
/// [longSpinnerMs] without tracked network activity. Mirrors Android's `RetrecUxLongSpinnerTracker`.
final class RetrecUxLongSpinnerTracker {
  RetrecUxLongSpinnerTracker(this._report, this._requestTracker);

  static final String eventId = retrecUxEventId(RetrecRecordingUxIssue.longSpinner);
  static const int longSpinnerMs = 5000;
  static const int maxTrackedSources = 128;

  final RetrecUxEventSink _report;
  final RetrecUxRequestTracker _requestTracker;
  final Map<Object, _Spinner> _spinners = LinkedHashMap<Object, _Spinner>.identity();

  bool get hasPendingSpinners => _spinners.values.any((spinner) => !spinner.isReported);

  void onSample({required List<Object> sources, required Set<Object> ignoredSources, required int atMs}) {
    if (!_requestTracker.isInterceptorInstalled) {
      _spinners.clear();
      return;
    }
    final active = Set<Object>.identity()..addAll(sources);
    _spinners.removeWhere((Object source, _Spinner _) => !active.contains(source));

    for (final source in sources) {
      final isFull = _spinners.length >= maxTrackedSources && !_spinners.containsKey(source);
      if (isFull) continue;

      final spinner = _spinners.putIfAbsent(source, () => _Spinner(atMs));
      if (spinner.isReported) continue;

      spinner.quietSinceMs = _requestTracker.resolveQuiet(spinner.quietSinceMs, atMs, longSpinnerMs, (
        int quietSinceMs,
        int durationMs,
      ) {
        spinner.isReported = true;
        if (!ignoredSources.contains(source)) {
          final timePassedMs = (atMs - quietSinceMs).clamp(0, atMs);
          _report(eventId, timePassedMs: timePassedMs, durationMs: durationMs);
        }
      }, firstSeenAtMs: spinner.firstSeenAtMs);
    }
  }

  void reset() => _spinners.clear();
}

final class _Spinner {
  _Spinner(this.firstSeenAtMs) : quietSinceMs = firstSeenAtMs;

  final int firstSeenAtMs;
  int? quietSinceMs;
  bool isReported = false;
}
