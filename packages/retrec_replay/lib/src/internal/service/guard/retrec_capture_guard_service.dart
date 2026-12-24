import 'dart:async';

import 'package:flutter/scheduler.dart';

import '../../../errors/retrec_failure_reporter.dart';
import '../../../platform/transport/retrec_screen_transport.dart';

/// Coordinates covered-route capture guards and reports UI-capture screen blocks to native.
final class RetrecCaptureGuardService {
  RetrecCaptureGuardService({
    required this._screenTransport,
    required this._failures,
    required this._ensureAttached,
    required this._isRecordingStopped,
    required this._isBlocked,
    required this._setBlocked,
    required this._onOutOfMemory,
  });

  final RetrecScreenTransport _screenTransport;
  final RetrecFailureReporter _failures;
  final Future<bool> Function() _ensureAttached;
  final bool Function() _isRecordingStopped;
  final bool Function() _isBlocked;
  final void Function(bool isBlocked) _setBlocked;
  final void Function() _onOutOfMemory;

  /// Guards that block UI captures during frames in which a covered or leaving restricted route is drawn.
  final Map<Object, (bool Function(), VoidCallback)> _guards = <Object, (bool Function(), VoidCallback)>{};

  /// A failed call may or may not have reached native. Retry only the latest policy.
  bool? _isNativeToldBlocked = false;
  bool _isBlockReportScheduled = false;
  int _blockReportRevision = 0;
  Timer? _blockRetry;
  Timer? _guardRetry;

  bool get isEmpty => _guards.isEmpty;
  bool get isNotEmpty => _guards.isNotEmpty;
  int get guardCount => _guards.length;

  /// Installs a frame-level capture guard owned by [owner].
  void addGuard(Object owner, bool Function() isRestricting, VoidCallback onDropped) {
    _guards[owner] = (isRestricting, onDropped);
  }

  /// Removes [owner]'s capture guard; unblocks immediately when no guards remain, otherwise schedules a frame to
  /// re-evaluate the remaining guards.
  void removeGuard(Object owner) {
    if (_guards.remove(owner) == null) return;
    if (_guards.isEmpty) {
      cancelGuardRetry();
      updateBlocked(false);
    } else {
      SchedulerBinding.instance.scheduleFrame();
    }
  }

  /// Drops all guards on terminal stop and notifies each owner via its `onDropped` callback.
  void dropGuards() {
    cancelGuardRetry();
    final dropped = List<(bool Function(), VoidCallback)>.of(_guards.values);
    _guards.clear();
    updateBlocked(false);
    for (final (_, onDropped) in dropped) {
      onDropped();
    }
  }

  void cancelRetries() {
    _blockRetry?.cancel();
    _blockRetry = null;
    cancelGuardRetry();
  }

  void cancelGuardRetry() {
    _guardRetry?.cancel();
    _guardRetry = null;
  }

  // A block can stop the native capture timer. Re-evaluate only in a painted frame,
  // and keep the block in force until the guards actually succeed.
  void retryGuards() {
    if (_isRecordingStopped() || _guards.isEmpty) return;
    _guardRetry ??= Timer(const Duration(seconds: 3), () {
      _guardRetry = null;
      SchedulerBinding.instance.scheduleFrame();
    });
  }

  /// Evaluates all installed capture guards during a painted frame.
  /// Returns `false` if an `OutOfMemoryError` interrupted evaluation and capture should be skipped.
  bool applyGuardsOnFrame() {
    if (_guards.isEmpty) return true;
    try {
      var isGuarded = false;
      var failed = false;
      for (final (isRestricting, _) in List<(bool Function(), VoidCallback)>.of(_guards.values)) {
        try {
          if (isRestricting()) isGuarded = true;
        } on OutOfMemoryError {
          rethrow;
        } catch (error, stack) {
          isGuarded = true;
          failed = true;
          _failures.reportFailure('capture: guard', error, stack);
        }
      }
      if (failed) {
        retryGuards();
      } else {
        cancelGuardRetry();
      }
      updateBlocked(isGuarded && _guards.isNotEmpty);
      return true;
    } on OutOfMemoryError {
      // Even the guard snapshot may fail. Revoke pending pixels until a new
      // frame can establish the current screen policy.
      _onOutOfMemory();
      updateBlocked(_guards.isNotEmpty);
      retryGuards();
      return false;
    }
  }

  /// The local block is immediate; native hears about it later, stops its UI capture (Dart gets a capture stop) and
  /// reports the UI captures as disabled by a screen, and starts a new capture after the block. The report waits for
  /// the frame's post-frame callbacks (and the microtasks they queue) and for attach, so a block that ended meanwhile
  /// tells native nothing.
  void updateBlocked(bool isBlocked) {
    if (_isBlocked() == isBlocked) return;
    _setBlocked(isBlocked);
    _blockRetry?.cancel();
    _blockRetry = null;
    if (_isBlockReportScheduled) return;
    _isBlockReportScheduled = true;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      // A microtask later, so microtasks queued by every post-frame callback of this frame have run.
      scheduler.addPostFrameCallback((_) => scheduleMicrotask(() => unawaited(_reportBlocked())));
    } else {
      unawaited(_reportBlocked());
    }
  }

  /// Decided right before the call, which is sent synchronously, so calls reach native in order. After a terminal stop
  /// native records nothing, so it is not told.
  Future<void> _reportBlocked() async {
    final isAttached = await _ensureAttached().catchError((_) => false);
    _isBlockReportScheduled = false;
    final isBlocked = _isBlocked();
    if (!isAttached || _isRecordingStopped() || isBlocked == _isNativeToldBlocked) return;
    // An older call may have failed and armed a retry during the attach wait.
    _blockRetry?.cancel();
    _blockRetry = null;
    _isNativeToldBlocked = isBlocked;
    final revision = ++_blockReportRevision;
    try {
      await _screenTransport.setUiCapturesDisabledByScreen(isBlocked);
    } catch (error, stack) {
      if (!_isRecordingStopped() && revision == _blockReportRevision) {
        _isNativeToldBlocked = null;
        // A failed unblock leaves no capture timer to drive another attempt on a static screen.
        _blockRetry = Timer(const Duration(seconds: 3), () => unawaited(_reportBlocked()));
      }
      if (error is OutOfMemoryError) {
        _onOutOfMemory();
      } else {
        _failures.reportFailure('call setUiCapturesDisabledByScreen', error, stack);
      }
    }
  }
}
