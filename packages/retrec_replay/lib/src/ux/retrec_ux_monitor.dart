import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/widgets.dart';

import '../core/uitree/retrec_privacy_boundary_query.dart';
import 'model/retrec_ux_tree_sample_result.dart';
import 'retrec_ux_issue.dart';
import 'retrec_ux_long_spinner_tracker.dart';
import 'retrec_ux_request_tracker.dart';
import 'retrec_ux_rotation_state_tracker.dart';
import 'retrec_ux_tap_detector.dart';
import 'service/hitinspector/retrec_ux_hit_inspector_service.dart';
import 'service/pointer/retrec_ux_pointer_service.dart';
import 'service/treesampler/retrec_ux_tree_sampler_service.dart';

/// Orchestrates Flutter-side UX issue detection (`LongSpinner`, `StateLostOnRotation`, `DeadTap`, `DisabledTap`,
/// `RageTap`) and network request tracking (`RetrecUxRequestTracker`) under `RetrecRoot`.
///
/// Delegates pointer state, hit-testing/portal inspection, and periodic tree sampling to focused internal services.
final class RetrecUxMonitor {
  RetrecUxMonitor({
    required RetrecUxEventSink reportEvent,
    required this._onNativeInterceptorInstalled,
    required this._onNativeRequestStarted,
    required this._onNativeRequestFinished,
    required this._onNativeCallFinished,
    required this._activeScreenName,
    required this._isSamplingActive,
    required RetrecPrivacyBoundaryQuery privacyBoundaryQuery,
  }) : _privacyQuery = privacyBoundaryQuery {
    longSpinner = RetrecUxLongSpinnerTracker(reportEvent, requestTracker);
    rotationState = RetrecUxRotationStateTracker(reportEvent);
    tapDetector = RetrecUxTapDetector(
      report: reportEvent,
      requestTracker: requestTracker,
      nowMs: () => requestTracker.clock.elapsedMilliseconds,
      visualRevision: () => _visualRevision,
      screenRevision: () => _screenRevision,
    );
    _pointerService = RetrecUxPointerService(
      isSamplingActive: _isSamplingActive,
      nowMs: () => requestTracker.clock.elapsedMilliseconds,
      inspectTapAt: (Offset position, PointerDeviceKind kind, HitTestResult? hits) => _hitInspector.inspectTapAt(
        globalPosition: position,
        dispatchedHits: hits,
        deviceKind: kind,
        rootElement: _rootElement,
        rootRenderBox: _rootRenderBox,
        visualRevision: _visualRevision,
        screenRevision: _screenRevision,
        isRageTapIgnoredByScreen: _screenIgnored.contains(RetrecRecordingUxIssue.rageTap),
      ),
      tapDetector: tapDetector,
    );
  }

  static const Duration sampleInterval = Duration(milliseconds: 500);
  static const int maxTreeNodes = 512;

  /// Elements one sample walks. A text field alone takes about 50, so this covers a form of about 10.
  static const int maxSampledNodes = 1024;

  /// A walk that threw is repeated at the next ticks at most this many times until a new frame or a sampler reset, so
  /// a transient app failure cannot leave a static screen unsampled and a persistent one cannot walk it forever.
  static const int maxFailedWalkRetries = 2;

  final void Function() _onNativeInterceptorInstalled;
  final void Function(int id) _onNativeRequestStarted;
  final void Function(int id) _onNativeRequestFinished;
  final void Function({
    required String? identity,
    required String method,
    required int sentAtUs,
    required int answeredAtUs,
    required bool isSuccessful,
    required bool isJsonResponse,
  })
  _onNativeCallFinished;
  final String? Function() _activeScreenName;
  final bool Function() _isSamplingActive;
  final RetrecPrivacyBoundaryQuery _privacyQuery;

  final RetrecUxRequestTracker requestTracker = RetrecUxRequestTracker();
  final RetrecUxHitInspectorService _hitInspector = const RetrecUxHitInspectorService(maxTreeNodes: maxTreeNodes);
  final RetrecUxTreeSamplerService _treeSampler = const RetrecUxTreeSamplerService(maxTreeNodes: maxSampledNodes);
  late final RetrecUxLongSpinnerTracker longSpinner;
  late final RetrecUxRotationStateTracker rotationState;
  late final RetrecUxTapDetector tapDetector;
  late final RetrecUxPointerService _pointerService;

  Timer? _sampleTimer;
  Element? _rootElement;
  RenderBox? _rootRenderBox;
  int _visualRevision = 0;
  int _lastSampledVisualRevision = -1;

  /// Changes whenever the trackers are reset, also from app code a walk runs, so that walk's result is dropped.
  int _sampleGeneration = 0;
  int _failedWalks = 0;
  int _failedWalkRevision = -1;
  int _screenRevision = 0;

  /// What the screen in front ignores, as `RetrecRuntime` picked it at the last screen change. Kept apart from the
  /// element ignores of `RetrecIgnoreUxIssues`: a screen ignore is never added to them.
  Iterable<RetrecRecordingUxIssue> _screenIgnored = const <RetrecRecordingUxIssue>{};
  bool _isBridgeSupported = false;
  bool _isNativeInterceptorNotified = false;

  void onAttached({required bool isSupported}) {
    _isBridgeSupported = isSupported;
    _isNativeInterceptorNotified = false;
    if (isSupported && requestTracker.isInterceptorInstalled) {
      _notifyNativeInterceptorInstalledOnce();
    }
    onRecordingStateChanged();
  }

  void attachRoot(Element element, RenderBox renderBox) {
    if (!identical(_rootRenderBox, renderBox)) {
      _resetRootTracking();
      _invalidateSample();
    }
    _rootElement = element;
    _rootRenderBox = renderBox;
    _syncTimer();
  }

  void detachRoot(RenderBox renderBox) {
    if (identical(_rootRenderBox, renderBox)) {
      _rootElement = null;
      _rootRenderBox = null;
      _resetRootTracking();
      _invalidateSample();
      _stopTimer();
    }
  }

  void _resetRootTracking() {
    _pointerService.reset();
    tapDetector.clear();
    longSpinner.reset();
  }

  void _invalidateSample() {
    _lastSampledVisualRevision = -1;
    _sampleGeneration++;
    _failedWalks = 0;
  }

  /// Called on each Flutter frame to bump [_visualRevision] when a frame was produced.
  void onFrameProduced() {
    // First, so a press whose response window has already ended is not answered by this frame.
    tapDetector.onFrame();
    _visualRevision++;
  }

  /// [screenIgnored] is what the screen in front now, as native picks it, ignores (a set). While it ignores
  /// `LongSpinner` or `StateLostOnRotation`, that tracker is reset and not fed, so no quiet period or rotation baseline
  /// starts on it and none carries over once the ignore is gone.
  void onScreenChanged(
    String? previousScreen,
    String? nextScreen, {
    Iterable<RetrecRecordingUxIssue> screenIgnored = const <RetrecRecordingUxIssue>{},
  }) {
    _screenRevision++;
    _screenIgnored = screenIgnored;
    _invalidateSample();
    if (screenIgnored.contains(RetrecRecordingUxIssue.longSpinner)) longSpinner.reset();
    final atMs = requestTracker.clock.elapsedMilliseconds;
    if (previousScreen != null && previousScreen != nextScreen) {
      rotationState.onScreenLeft(previousScreen, true, atMs);
    }
    if (screenIgnored.contains(RetrecRecordingUxIssue.stateLostOnRotation)) {
      rotationState.onDetectionDisabled();
    } else {
      rotationState.onScreenEntered(nextScreen);
    }
  }

  void onRecordingStateChanged() {
    _syncTimer();
    if (!_isSamplingActive()) {
      longSpinner.reset();
      rotationState.onDetectionDisabled();
      tapDetector.clear();
      _pointerService.reset();
      _invalidateSample();
    }
  }

  void onApiInterceptorInstalled() {
    final wasInstalled = requestTracker.isInterceptorInstalled;
    requestTracker.onInterceptorInstalled();
    if (!wasInstalled) {
      _lastSampledVisualRevision = -1;
    }
    _notifyNativeInterceptorInstalledOnce();
  }

  void _notifyNativeInterceptorInstalledOnce() {
    if (!_isBridgeSupported || _isNativeInterceptorNotified) return;
    _isNativeInterceptorNotified = true;
    _onNativeInterceptorInstalled();
  }

  int? onApiRequestStarted() {
    if (!_isBridgeSupported) return null;
    final id = requestTracker.nextRequestId();
    requestTracker.onRequestStarted(id);
    _notifyNativeInterceptorInstalledOnce();
    _onNativeRequestStarted(id);
    return id;
  }

  void onApiRequestFinished(int id) {
    requestTracker.onRequestFinished(id);
    if (_isBridgeSupported) {
      _onNativeRequestFinished(id);
    }
  }

  void onApiCallFinished({
    required String? identity,
    required String method,
    required int sentAtUs,
    required int answeredAtUs,
    required bool isSuccessful,
    required bool isJsonResponse,
  }) {
    if (!_isBridgeSupported) return;
    _onNativeCallFinished(
      identity: identity,
      method: method,
      sentAtUs: sentAtUs,
      answeredAtUs: answeredAtUs,
      isSuccessful: isSuccessful,
      isJsonResponse: isJsonResponse,
    );
  }

  /// [hits] is Flutter's own hit test for [event], if it reached the root.
  void handlePointerDown(PointerDownEvent event, {HitTestResult? hits}) =>
      _pointerService.handlePointerDown(event, hits: hits);

  void handlePointerMove(PointerMoveEvent event) => _pointerService.handlePointerMove(event);

  void handlePointerUp(PointerUpEvent event) => _pointerService.handlePointerUp(event);

  void handlePointerCancel(PointerCancelEvent event) => _pointerService.handlePointerCancel(event);

  /// Runs one UX sampling pass (for `LongSpinner` and `StateLostOnRotation`). Exposed for deterministic tests.
  /// Returns `true` if a tree walk was executed, `false` if skipped (inactive or idle screen).
  bool sampleNow({int? atMs, RetrecUxOrientation? orientationOverride, bool forceWalk = false}) {
    if (!_isSamplingActive()) return false;
    final root = _rootElement;
    if (root == null || !root.mounted) return false;

    // A tracker whose issue the screen in front ignores is neither fed nor seeded; it was reset at the screen change.
    final collectSpinners =
        requestTracker.isInterceptorInstalled && !_screenIgnored.contains(RetrecRecordingUxIssue.longSpinner);
    final screen = _activeScreenName();
    // A previous form can only be matched once a named screen returns. A screen change wakes the sampler.
    final collectFields =
        screen != null && screen.isNotEmpty && !_screenIgnored.contains(RetrecRecordingUxIssue.stateLostOnRotation);
    final needsRotationSample =
        collectFields && (rotationState.hasPendingDeparture || rotationState.needsBaselineSample);

    // A settled spinner only needs another walk after the next frame, when it may have disappeared.
    final isIdle =
        !forceWalk &&
        _visualRevision == _lastSampledVisualRevision &&
        !longSpinner.hasPendingSpinners &&
        !needsRotationSample;
    if (isIdle || (!collectSpinners && !collectFields)) {
      if (!collectSpinners) longSpinner.reset();
      return false;
    }
    final revision = _visualRevision;
    final generation = _sampleGeneration;
    _lastSampledVisualRevision = revision;

    final nowMs = atMs ?? requestTracker.clock.elapsedMilliseconds;
    final maskRevision = _privacyQuery.maskRevision;
    final RetrecUxTreeSampleResult sample;
    try {
      sample = _treeSampler.walk(
        root: root,
        rootRenderBox: _rootRenderBox,
        privacyQuery: _privacyQuery,
        collectSpinners: collectSpinners,
        collectFields: collectFields,
        initialGeneration: generation,
        currentGeneration: () => _sampleGeneration,
      );
      if (sample.maskRevisionChanged) {
        rotationState.onDetectionDisabled();
        _lastSampledVisualRevision = -1;
        return false;
      }
    } catch (_) {
      // App code reset the sampler and then threw: the new state keeps its trackers and its retries.
      if (generation != _sampleGeneration && maskRevision == _privacyQuery.maskRevision) return false;
      // A controller getter or clipper can fail. A partial sample cannot establish
      // continuous visibility or prove a field lost its value during rotation.
      longSpinner.reset();
      rotationState.onDetectionDisabled();
      if (_failedWalkRevision != revision) {
        _failedWalkRevision = revision;
        _failedWalks = 0;
      }
      if (_failedWalks++ < maxFailedWalkRetries) _lastSampledVisualRevision = -1;
      return false;
    }
    // App code in the walk stopped the recording, blocked UI captures or changed the screen: whoever did reset the
    // trackers, and this sample may predate that.
    if (generation != _sampleGeneration) return false;
    _failedWalks = 0;

    if (collectSpinners) {
      longSpinner.onSample(sources: sample.spinners, ignoredSources: sample.ignoredSpinners, atMs: nowMs);
    } else {
      longSpinner.reset();
    }

    if (collectFields) {
      final orientation = orientationOverride ?? _currentOrientation();
      rotationState.onSample(
        fields: sample.fields,
        orientation: orientation,
        screen: screen,
        isScreenIdentified: true,
        atMs: nowMs,
      );
    }
    return true;
  }

  RetrecUxOrientation? _currentOrientation() {
    final renderBox = _rootRenderBox;
    if (renderBox == null || !renderBox.attached || !renderBox.hasSize) return null;
    final size = renderBox.size;
    if (size.width == 0 || size.height == 0) return null;
    return size.width > size.height ? RetrecUxOrientation.landscape : RetrecUxOrientation.portrait;
  }

  void _syncTimer() {
    if (_isSamplingActive() && _rootElement != null) {
      _sampleTimer ??= Timer.periodic(sampleInterval, (_) => sampleNow());
    } else {
      _stopTimer();
    }
  }

  void _stopTimer() {
    _sampleTimer?.cancel();
    _sampleTimer = null;
  }

  void dispose() {
    _stopTimer();
    tapDetector.clear();
    longSpinner.reset();
    rotationState.onDetectionDisabled();
    requestTracker.clear();
    _pointerService.reset();
    _isNativeInterceptorNotified = false;
    _invalidateSample();
    _rootElement = null;
    _rootRenderBox = null;
  }
}
