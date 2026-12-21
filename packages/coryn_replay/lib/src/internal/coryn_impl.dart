import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../capture/coryn_capture_stats.dart';
import '../configuration.dart';
import '../errors/coryn_app_errors.dart';
import '../network/coryn_api_request.dart';
import '../screens/coryn_screen_arguments.dart';
import '../screens/coryn_screen_registration.dart';
import '../state/coryn_state.dart';
import '../ux/coryn_ux_issue.dart';
import 'coryn_runtime.dart';

/// Internal implementation backing the thin public [Coryn] facade (mirroring Android's `CorynImpl`).
final class CorynImpl {
  const CorynImpl();

  CorynRuntime get _runtime => CorynRuntime.instance;

  bool get isSupported => _runtime.platform.isSupported;

  Future<void> init(String apiKey, {CorynConfiguration? configuration}) => _runtime.initialize(apiKey, configuration);

  Future<void> startRecording({
    String? delayReason,
    CorynRecordingConfiguration? configuration,
    void Function(String sessionId)? onRecordingStarted,
  }) async {
    final snapshot = configuration == null ? null : _snapshotRecordingConfiguration(configuration);
    // A listener waiting for a session takes its place before attach, so a session in the attach reply reaches it ahead
    // of a later stop. One for a session already known hears that session after the attach await, once this future
    // exists, also when a stop came in between.
    final knownSessionId = _runtime.sessionId;
    final listener = onRecordingStarted != null && knownSessionId == null
        ? _runtime.addSessionListener(onRecordingStarted)
        : null;
    try {
      if (!await _runtime.ensureAttached()) {
        if (listener != null) _runtime.removeSessionListener(listener);
        return;
      }
      if (onRecordingStarted != null && knownSessionId != null) {
        CorynRuntime.notifySessionListener(onRecordingStarted, knownSessionId);
      }
      await _runtime.platform.startRecording(delayReason, snapshot);
    } catch (_) {
      // Only this request's own listener: an overlapping request may still start the session. A session native
      // announced before this reply has already removed it.
      if (listener != null) _runtime.removeSessionListener(listener);
      rethrow;
    }
  }

  static CorynRecordingConfiguration _snapshotRecordingConfiguration(CorynRecordingConfiguration configuration) {
    return CorynRecordingConfiguration(
      uiCapturingEnabled: configuration.uiCapturingEnabled,
      enableTouchRecording: configuration.enableTouchRecording,
      memoryLeakCodePackages: Set<String>.unmodifiable(configuration.memoryLeakCodePackages),
      ignoredUxIssues: Set<CorynRecordingUxIssue>.unmodifiable(configuration.ignoredUxIssues),
    );
  }

  Future<void> stopRecording([String? reason]) {
    return _runtime.stopping(() async {
      if (await _runtime.ensureAttached()) {
        await _runtime.platform.stopRecording(reason);
      }
    });
  }

  Future<void> setUserId(String? userId) async {
    if (!isSupported) return;
    await _call('setUserId', () => _runtime.platform.setUserId(userId));
  }

  Future<bool> eraseAllData() async {
    if (!isSupported) return false;
    return _runtime.stopping(() async {
      if (!await _runtime.ensureAttached().catchError((_) => false)) return false;
      try {
        return await _runtime.platform.eraseAllData();
      } catch (error) {
        _runtime.logFailureOnce('eraseAllData', error);
        return false;
      }
    });
  }

  String? get sessionId => _runtime.sessionId;

  bool get isRecording {
    if (!isSupported) return false;
    _runtime.attachInBackground();
    return _runtime.sessionId != null;
  }

  CorynScreenRegistration registerScreen(
    String name, {
    required bool isDialog,
    CorynScreenArguments? arguments,
    bool enableTouchRecording = true,
    bool enableUiCapturesRecording = true,
    Iterable<CorynRecordingUxIssue> ignoredUxIssues = const <CorynRecordingUxIssue>[],
  }) {
    return CorynScreenRegistrationImpl.register(
      _runtime,
      name,
      isDialog,
      arguments,
      CorynScreenRecordingConfiguration(
        enableTouchRecording: enableTouchRecording,
        enableUiCapturesRecording: enableUiCapturesRecording,
        ignoredUxIssues: ignoredUxIssues,
      ),
    );
  }

  void provideState(String stateId, CorynStateProvider<CorynState> provider) {
    if (!isSupported) return;
    _runtime.attachInBackground();
    _runtime.sampler.provide(stateId, provider);
  }

  void removeState(String stateId, {CorynStateProvider<CorynState>? provider}) {
    if (!isSupported) return;
    _runtime.sampler.remove(stateId, expected: provider);
  }

  void addEvent(String eventId, {CorynState? state, Duration timePassed = Duration.zero}) {
    if (!isSupported || _runtime.isRecordingStopped) return;
    // Native dates the event when the call arrives, which may wait for attach.
    final sinceCall = Stopwatch()..start();
    final stateJson = state == null ? null : _encodeEventState(eventId, state);
    unawaited(
      _call('addEvent', () {
        final timePassedMs = (timePassed + sinceCall.elapsed).inMilliseconds;
        return _runtime.platform.addEvent(eventId, stateJson, timePassedMs);
      }, recordingOnly: true),
    );
  }

  void addApiRequest(CorynApiRequest request) {
    if (!isSupported || _runtime.isRecordingStopped) return;
    final wire = request.toMap();
    unawaited(_call('addApiRequest', () => _runtime.platform.addApiRequest(wire), recordingOnly: true));
  }

  void showToast(String text, {bool isLong = false}) {
    if (!isSupported) return;
    unawaited(_call('showToast', () => _runtime.platform.showToast(text, isLong)));
  }

  CorynCaptureStats get captureStats => _runtime.capture.stats;

  Future<Map<String, Object?>> debugStats() async {
    if (!await _runtime.ensureAttached()) return const <String, Object?>{};
    return _runtime.platform.debugStats();
  }

  static String? _encodeEventState(String eventId, CorynState state) {
    try {
      return jsonEncode(state.toJson());
    } catch (error, stack) {
      presentAppError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'coryn_replay',
          context: ErrorDescription('while encoding the state of Coryn event "$eventId"'),
          silent: kReleaseMode,
        ),
      );
      return null;
    }
  }

  /// The channel may disappear after attach. An uncaught failure here could itself
  /// go through the error reporter and attempt another event on the same channel.
  Future<void> _call(String name, Future<void> Function() action, {bool recordingOnly = false}) async {
    if (!await _runtime.ensureAttached().catchError((_) => false)) return;
    if (recordingOnly && _runtime.isNativeStopped) return;
    try {
      await action();
    } catch (error) {
      _runtime.logFailureOnce(name, error);
    }
  }
}
