import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show HitTestResult, kPrimaryButton;
import 'package:flutter/widgets.dart';

import '../../retrec_ux_tap_detector.dart';

/// Internal service tracking active pointer down/move/up/cancel state, tap slop, and multi-root deduplication.
final class RetrecUxPointerService {
  RetrecUxPointerService({
    required this._isSamplingActive,
    required this._nowMs,
    required this._inspectTapAt,
    required this._tapDetector,
  });

  final bool Function() _isSamplingActive;
  final int Function() _nowMs;
  final RetrecUxTapInspection? Function(Offset position, PointerDeviceKind kind, HitTestResult? hits) _inspectTapAt;
  final RetrecUxTapDetector _tapDetector;

  // Active pointer tracking for tap classification, plus deduplication across multiple attached roots.
  int? _activePointer;
  Offset? _downPosition;
  int _downAtMs = 0;
  Duration? _downTimeStamp;
  bool _isTapCandidate = false;
  RetrecUxTapInspection? _downInspection;
  int _lastEventPointer = -1;
  Duration _lastEventTimeStamp = Duration.zero;
  int _lastEventKind = -1;

  void handlePointerDown(PointerDownEvent event, {HitTestResult? hits}) {
    if (!_isSamplingActive() || _isDuplicateEvent(event, 0)) return;
    final isPrimaryOrTouch =
        event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus ||
        event.buttons == kPrimaryButton;
    if (!isPrimaryOrTouch) return;
    if (_activePointer != null) {
      reset();
      return;
    }
    final RetrecUxTapInspection? inspection;
    try {
      inspection = _inspectTapAt(event.position, event.kind, hits);
    } catch (_) {
      // Hit testing can invoke app clippers. Discard this optional observation without
      // forwarding potentially sensitive exception text to the Flutter error pipeline.
      return;
    }
    if (inspection == null) return;
    _activePointer = event.pointer;
    _downPosition = event.position;
    _downAtMs = _nowMs();
    _downTimeStamp = _inputTimeStamp(event);
    _isTapCandidate = true;
    _downInspection = inspection;
  }

  void handlePointerMove(PointerMoveEvent event) {
    // Two positions can share a timestamp. Repeating a move is harmless because rejection sticks until release.
    if (_activePointer != event.pointer || !_isTapCandidate) return;
    final isNonTouch =
        event.kind != PointerDeviceKind.touch &&
        event.kind != PointerDeviceKind.stylus &&
        event.kind != PointerDeviceKind.invertedStylus;
    if (isNonTouch && event.buttons != kPrimaryButton) {
      _isTapCandidate = false;
      return;
    }
    if (!_withinTapSlop(_downPosition, event.position)) _isTapCandidate = false;
  }

  void handlePointerUp(PointerUpEvent event) {
    if (_activePointer != event.pointer || _isDuplicateEvent(event, 2)) return;
    final inspection = _downInspection;
    final isTap =
        _isTapCandidate && inspection != null && _withinTapSlop(_downPosition, event.position) && _isSamplingActive();
    final downAtMs = _downAtMs;
    final downTimeStamp = _downTimeStamp;
    final upTimeStamp = _inputTimeStamp(event);
    final pos = event.position;
    reset();
    if (!isTap) return;
    _tapDetector.onTap(
      x: pos.dx,
      y: pos.dy,
      downAtMs: downAtMs,
      upAtMs: _nowMs(),
      heldFor: downTimeStamp == null || upTimeStamp == null ? null : upTimeStamp - downTimeStamp,
      inspection: inspection,
    );
  }

  void handlePointerCancel(PointerCancelEvent event) {
    if (_activePointer == event.pointer && !_isDuplicateEvent(event, 3)) {
      reset();
    }
  }

  void reset() {
    _activePointer = null;
    _downPosition = null;
    _isTapCandidate = false;
    _downInspection = null;
  }

  bool _isDuplicateEvent(PointerEvent event, int kind) {
    if (event.pointer == _lastEventPointer && event.timeStamp == _lastEventTimeStamp && kind == _lastEventKind) {
      return true;
    }
    _lastEventPointer = event.pointer;
    _lastEventTimeStamp = event.timeStamp;
    _lastEventKind = kind;
    return false;
  }

  static bool _withinTapSlop(Offset? down, Offset now) =>
      down != null && (now - down).distanceSquared <= RetrecUxTapDetector.nearDp * RetrecUxTapDetector.nearDp;

  // Synthesized and app-dispatched events may carry no input time.
  static Duration? _inputTimeStamp(PointerEvent event) =>
      event.synthesized || event.timeStamp <= Duration.zero ? null : event.timeStamp;
}
