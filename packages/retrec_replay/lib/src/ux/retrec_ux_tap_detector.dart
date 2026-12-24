import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kLongPressTimeout;

import 'retrec_ux_issue.dart';
import 'retrec_ux_long_spinner_tracker.dart' show RetrecUxEventSink;
import 'retrec_ux_request_tracker.dart';

/// Snapshot of the tapped target inspected at pointer down/up.
final class RetrecUxTapInspection {
  const RetrecUxTapInspection({
    required this.isInteractive,
    required this.isDisabled,
    required this.ignoredIssues,
    required this.visualRevision,
    required this.screenRevision,
    this.isRageTapIgnoredByScreen = false,
  });

  final bool isInteractive;
  final bool isDisabled;
  final Set<RetrecUxIssue> ignoredIssues;
  final int visualRevision;
  final int screenRevision;

  /// Whether the screen in front at the press ignores `RageTap`. A run can be decided after that screen left, when
  /// native no longer applies its ignores. Its `DeadTap` and `DisabledTap` ignores do not suppress a `RageTap`.
  final bool isRageTapIgnoredByScreen;
}

/// Detects `DeadTap`, `DisabledTap`, and `RageTap` on Flutter widgets using the same thresholds and ignore rules as
/// Android's `RetrecUxTapController`.
final class RetrecUxTapDetector {
  RetrecUxTapDetector({
    required this._report,
    required this._requestTracker,
    required this._nowMs,
    required this._visualRevision,
    required this._screenRevision,
  });

  static final String rageTapEventId = retrecUxEventId(RetrecRecordingUxIssue.rageTap);
  static final String deadTapEventId = retrecUxEventId(RetrecRecordingUxIssue.deadTap);
  static final String disabledTapEventId = retrecUxEventId(RetrecRecordingUxIssue.disabledTap);

  static const int responseWindowMs = 1000;
  static const int rageGapMs = 500;
  static const int rageWindowMs = 1500;
  static const int holdMs = rageWindowMs + responseWindowMs;
  static const double rageRadiusDp = 30.0;
  static const double nearDp = 8.0;
  static const int minRageTaps = 3;
  static const int maxPending = 32;

  final RetrecUxEventSink _report;
  final RetrecUxRequestTracker _requestTracker;
  final int Function() _nowMs;
  final int Function() _visualRevision;
  final int Function() _screenRevision;

  final List<_PendingTap> _pending = <_PendingTap>[];

  /// Number of pending taps currently tracked (exposed for tests).
  int get pendingCount => _pending.length;

  /// Records a completed tap at logical coordinates ([x], [y]). [heldFor] is the press length from input timestamps;
  /// without it the long-press cutoff uses [downAtMs] and [upAtMs], which were stamped when the events were handled.
  void onTap({
    required double x,
    required double y,
    required int downAtMs,
    required int upAtMs,
    required RetrecUxTapInspection inspection,
    Duration? heldFor,
  }) {
    // A long-press handler can consume a held press with nothing drawn, so Android does not judge it either.
    final held = heldFor == null || heldFor.isNegative ? Duration(milliseconds: upAtMs - downAtMs) : heldFor;
    if (held >= kLongPressTimeout) return;
    // As on Android, a press on nothing that promises an answer is never judged, and neither joins nor ends a run.
    if (!inspection.isInteractive && !inspection.isDisabled) return;
    // As on Android, a request since the earliest press still pending on this screen that went down within the rage
    // window before this press went down may also answer this press. Unlike run membership, the release plays no part.
    var requestsFromMs = downAtMs;
    for (final earlier in _pending) {
      if (earlier.inspection.screenRevision == inspection.screenRevision &&
          downAtMs - earlier.downAtMs <= rageWindowMs) {
        requestsFromMs = math.min(requestsFromMs, earlier.downAtMs);
      }
    }
    // The requests recorded so far are judged now, while the tracker's bounded history still holds them, so later
    // requests cannot push them out before a late response timer runs. Later starts come after the press and are
    // recorded in time order, so if any of them falls in the window the first one does. Checking that one alone is
    // exact however many follow, so no burst after the deadline answers the press.
    final requestedByRelease = _requestTracker.hasRequestStartedBetween(requestsFromMs, upAtMs + responseWindowMs);
    if (_pending.length >= maxPending) {
      _pending.removeAt(0).cancelTimers();
    }
    final tap = _PendingTap(
      x: x,
      y: y,
      downAtMs: downAtMs,
      upAtMs: upAtMs,
      requestedByRelease: requestedByRelease,
      nextRequest: requestedByRelease ? null : _requestTracker.nextRequestStart(),
      inspection: inspection,
    );
    _pending.add(tap);

    final delayMs = math.max(0, responseWindowMs - (_nowMs() - upAtMs));
    tap.responseTimer = Timer(Duration(milliseconds: delayMs), () => _resolveResponse(tap));
    // A press that can join the run anchored here is released within [rageWindowMs] of this press, so its response
    // window ends by this hold: the run is decided once, with all of its presses known.
    tap.holdTimer = Timer(const Duration(milliseconds: holdMs), () => _decide(tap));
  }

  /// Called for each Flutter frame before it changes the visual revision. On a busy isolate a frame can be drawn after
  /// a press's deadline and before its late response timer, so a press whose window has ended keeps whether a frame
  /// was drawn by then.
  void onFrame() {
    if (_pending.isEmpty) return;
    final nowMs = _nowMs();
    for (final tap in _pending) {
      if (tap.drawnByDeadline == null && tap.outcome == _TapOutcome.pending && nowMs - tap.upAtMs > responseWindowMs) {
        tap.drawnByDeadline = _visualRevision() != tap.inspection.visualRevision;
      }
    }
  }

  /// The app went from resumed to inactive, as when a press opens a system sheet or permission dialog that covers the
  /// app, so Flutter may draw nothing. A press on an enabled control still inside its response window counts as
  /// answered. A disabled control cannot open a sheet, and a press whose window had ended is judged as before.
  void onAppInactive() {
    final nowMs = _nowMs();
    for (final tap in _pending) {
      if (tap.outcome == _TapOutcome.pending && !tap.inspection.isDisabled && nowMs - tap.upAtMs <= responseWindowMs) {
        tap.responseTimer?.cancel();
        tap.responseTimer = null;
        tap.outcome = _TapOutcome.responded;
      }
    }
  }

  void _resolveResponse(_PendingTap tap) {
    tap.responseTimer?.cancel();
    tap.responseTimer = null;
    if (tap.outcome != _TapOutcome.pending) return;
    final screenChanged = _screenRevision() != tap.inspection.screenRevision;
    // Up to the nominal deadline: a timer that runs late must not count a later request.
    final nextRequestAtMs = tap.nextRequest?.atMs;
    final requested =
        tap.requestedByRelease || (nextRequestAtMs != null && nextRequestAtMs <= tap.upAtMs + responseWindowMs);
    if (tap.inspection.isDisabled) {
      tap.outcome = screenChanged || requested ? _TapOutcome.responded : _TapOutcome.disabled;
      return;
    }
    final drawn = tap.drawnByDeadline ?? _visualRevision() != tap.inspection.visualRevision;
    tap.outcome = screenChanged || requested || drawn ? _TapOutcome.responded : _TapOutcome.dead;
  }

  /// Holds end in press order, so every earlier press has been decided and the pending presses after [first] are the
  /// later ones, in order.
  void _decide(_PendingTap first) {
    _pending.remove(first);
    first.cancelTimers();
    if (!_isUnanswered(first)) return;
    final run = <_PendingTap>[first];
    for (final next in _pending) {
      if (!_joinsRun(first, run.last, next)) break;
      run.add(next);
    }

    final timePassedMs = math.max(0, _nowMs() - first.downAtMs);
    if (run.length >= minRageTaps) {
      for (final tap in run) {
        tap.cancelTimers();
      }
      _pending.removeWhere(run.contains);
      // Every press of the run was made and judged on one screen, so a later route change does not answer it, and that
      // screen's `RageTap` ignore, taken at the press, still applies. Native still applies the ignores in force now.
      if (first.inspection.isRageTapIgnoredByScreen || run.any(_isRageIgnored)) return;
      _report(rageTapEventId, timePassedMs: timePassedMs, durationMs: math.max(0, run.last.upAtMs - first.downAtMs));
      return;
    }

    // A route change during the hold may be the answer, so Android does not report the press either.
    if (_screenRevision() != first.inspection.screenRevision) return;
    if (first.inspection.ignoredIssues.contains(_aloneIssue(first))) return;
    final eventId = first.outcome == _TapOutcome.disabled ? disabledTapEventId : deadTapEventId;
    _report(eventId, timePassedMs: timePassedMs);
  }

  /// The first later press that is not soon after the previous one, near [first] on its screen, released within
  /// [rageWindowMs] of it and unanswered ends the run.
  bool _joinsRun(_PendingTap first, _PendingTap previous, _PendingTap next) {
    final dx = next.x - first.x;
    final dy = next.y - first.y;
    final isInRun =
        next.inspection.screenRevision == first.inspection.screenRevision &&
        next.downAtMs - previous.upAtMs <= rageGapMs &&
        next.upAtMs - first.downAtMs <= rageWindowMs &&
        math.sqrt(dx * dx + dy * dy) <= rageRadiusDp;
    return isInRun && _isUnanswered(next);
  }

  /// A response timer due at the same moment as the deciding hold can run after it, so a press whose response window
  /// has ended is judged here.
  bool _isUnanswered(_PendingTap tap) {
    if (tap.outcome == _TapOutcome.pending && _nowMs() - tap.upAtMs >= responseWindowMs) {
      _resolveResponse(tap);
    }
    return tap.outcome == _TapOutcome.dead || tap.outcome == _TapOutcome.disabled;
  }

  /// As on Android, a tap suppresses its whole run when it ignores `RageTap` or the issue it would be reported as on
  /// its own, and only that one: a disabled tap's ignored `DeadTap` does not count.
  static bool _isRageIgnored(_PendingTap tap) {
    final ignored = tap.inspection.ignoredIssues;
    return ignored.contains(RetrecUxIssue.rageTap) || ignored.contains(_aloneIssue(tap));
  }

  static RetrecUxIssue _aloneIssue(_PendingTap tap) =>
      tap.outcome == _TapOutcome.disabled ? RetrecUxIssue.disabledTap : RetrecUxIssue.deadTap;

  void clear() {
    for (final tap in _pending) {
      tap.cancelTimers();
    }
    _pending.clear();
  }
}

enum _TapOutcome { pending, responded, dead, disabled }

final class _PendingTap {
  _PendingTap({
    required this.x,
    required this.y,
    required this.downAtMs,
    required this.upAtMs,
    required this.requestedByRelease,
    required this.nextRequest,
    required this.inspection,
  });

  final double x;
  final double y;
  final int downAtMs;
  final int upAtMs;

  /// Whether a request recorded by the time the release was handled started in the response window.
  final bool requestedByRelease;

  /// The first request started after the release was handled, or `null` when [requestedByRelease] answers the press.
  final RetrecUxNextRequestStart? nextRequest;
  final RetrecUxTapInspection inspection;
  _TapOutcome outcome = _TapOutcome.pending;

  /// Whether a frame was drawn between the press and its deadline, set by the first frame drawn after the deadline
  /// while the press is still unjudged.
  bool? drawnByDeadline;
  Timer? responseTimer;
  Timer? holdTimer;

  void cancelTimers() {
    responseTimer?.cancel();
    responseTimer = null;
    holdTimer?.cancel();
    holdTimer = null;
  }
}
