import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../capture/retrec_capture_scheduler.dart';
import '../configuration.dart';
import '../core/servicelocator/retrec_service_locator.dart';
import '../core/uitree/retrec_privacy_boundary_query.dart';
import '../errors/retrec_error_reporter.dart';
import '../errors/service/retrec_sdk_failure_service.dart';
import '../network/store/retrec_exchange_copy_store.dart';
import '../platform/retrec_default_platform.dart';
import '../platform/retrec_platform.dart';
import '../screens/model/retrec_screen_change_snapshot.dart';
import '../screens/retrec_screen_registration.dart';
import '../screens/store/retrec_screen_store.dart';
import '../state/retrec_state.dart';
import '../state/retrec_state_sampler.dart';
import '../ux/retrec_ux_monitor.dart';
import 'retrec_impl.dart';
import 'service/guard/retrec_capture_guard_service.dart';
import 'service/session/retrec_session_listener_service.dart';
import 'servicelocator/retrec_sdk_service_locator.dart';

/// Orchestrates the platform bridge, state sampler, capture scheduler, screen store/guards, failure service,
/// and UX monitor of the root isolate.
///
/// Mirrors Android's `RetrecOrchestratorImpl` + `RetrecServiceLocator`: holds no slice-internal data structures of its
/// own, delegating them to focused internal Services and in-RAM Stores.
final class RetrecRuntime with WidgetsBindingObserver implements RetrecPlatformListener, RetrecStateBatchSink {
  RetrecRuntime._(this.platform) {
    RetrecSdkServiceLocator.bootstrap(platform);
    RetrecScreenStore.reset();
    RetrecExchangeCopyStore.clear();

    _sessionTransport = RetrecServiceLocator.get<RetrecSessionTransport>();
    _stateTransport = RetrecServiceLocator.get<RetrecStateTransport>();
    _uxTransport = RetrecServiceLocator.get<RetrecUxTransport>();
    _failureService = RetrecServiceLocator.get<RetrecSdkFailureService>();

    sampler = RetrecStateSampler(this);
    capture = RetrecCaptureScheduler(RetrecServiceLocator.get<RetrecCaptureTransport>(), _failureService);
    _captureGuards = RetrecCaptureGuardService(
      screenTransport: RetrecServiceLocator.get<RetrecScreenTransport>(),
      failures: _failureService,
      ensureAttached: ensureAttached,
      isRecordingStopped: () => _isRecordingStopped,
      isBlocked: () => capture.isBlocked,
      setBlocked: (bool isBlocked) {
        capture.isBlocked = isBlocked;
        ux.onRecordingStateChanged();
      },
      onOutOfMemory: capture.onOutOfMemory,
    );
    ux = RetrecUxMonitor(
      reportEvent: _reportUxEvent,
      onNativeInterceptorInstalled: () => _callPlatform(() => _uxTransport.onApiInterceptorInstalled()),
      onNativeRequestStarted: (int id) => _callPlatform(() => _uxTransport.onApiRequestStarted(id)),
      // Balance a previously started request even after stop. This only sends its numeric ID.
      onNativeRequestFinished: (int id) => _callPlatform(() => _uxTransport.onApiRequestFinished(id), cleanup: true),
      onNativeCallFinished:
          ({
            required String? identity,
            required String method,
            required int sentAtUs,
            required int answeredAtUs,
            required bool isSuccessful,
            required bool isJsonResponse,
          }) => _callPlatform(
            () => _uxTransport.onApiCallFinished(
              identity: identity,
              method: method,
              sentAtUs: sentAtUs,
              answeredAtUs: answeredAtUs,
              isSuccessful: isSuccessful,
              isJsonResponse: isJsonResponse,
            ),
          ),
      activeScreenName: () => _isActiveInstance ? RetrecScreenStore.activeScreenName : null,
      isSamplingActive: () => _isUxSamplingActive,
      privacyBoundaryQuery: RetrecServiceLocator.get<RetrecPrivacyBoundaryQuery>(),
    );
  }

  /// Stack lines sent per failure; native keeps 1,000 characters of a failure's details.
  static const int maxStackLines = RetrecSdkFailureService.maxStackLines;

  static RetrecRuntime? _instance;

  /// The runtime of this isolate.
  static RetrecRuntime get instance => _instance ??= RetrecRuntime._(RetrecDefaultPlatform.create());

  /// Replaces the runtime for tests.
  @visibleForTesting
  static void debugReset(RetrecPlatform platform) {
    _instance?._dispose();
    RetrecErrorReporter.debugReset();
    _instance = RetrecRuntime._(platform);
  }

  final RetrecPlatform platform;
  late final RetrecSessionTransport _sessionTransport;
  late final RetrecStateTransport _stateTransport;
  late final RetrecUxTransport _uxTransport;
  late final RetrecSdkFailureService _failureService;
  late final RetrecCaptureGuardService _captureGuards;
  final RetrecSessionListenerService _sessionListeners = RetrecSessionListenerService();
  late final RetrecStateSampler sampler;
  late final RetrecCaptureScheduler capture;
  late final RetrecUxMonitor ux;

  Future<bool>? _attached;
  String? _sessionId;
  bool _isDisposed = false;
  bool _isRecordingStopped = false;
  bool _nativeStopped = false;
  bool _isPaused = false;
  bool _isUxBridgeSupported = false;
  bool _isApiFailureDetectionSupported = false;
  bool _isUiCapturesPaused = false;
  double? _nativeTargetFps;
  AppLifecycleState? _lifecycleState;
  bool _isCaptureEventSeen = false;
  bool _isGeometryEventSeen = false;
  bool _isSurfaceEventSeen = false;

  /// Whether this runtime is still the active isolate instance and allowed to mutate shared process-scope stores.
  bool get _isActiveInstance => !_isDisposed && identical(_instance, this);

  /// Like Android, samples the screen and taps only while native captures the UI.
  bool get _isUxSamplingActive =>
      _isActiveInstance &&
      _isUxBridgeSupported &&
      isRecording &&
      !_isPaused &&
      !_isUiCapturesPaused &&
      _nativeTargetFps != null &&
      RetrecScreenStore.allowVisuals &&
      !capture.isBlocked;

  /// A native terminal notification also retires reports queued before attach.
  /// A local stop request alone preserves the order of earlier explicit calls.
  bool get isNativeStopped => _nativeStopped;

  /// Id of the native session, once it started.
  String? get sessionId => _sessionId;

  bool get isRecording => _sessionId != null && !_isRecordingStopped;

  /// Whether this isolate stopped for good. Native has stopped too and drops what is sent after the stop.
  bool get isRecordingStopped => _isRecordingStopped;

  /// Whether guards can still be asked: not on an unsupported platform and not after a terminal stop.
  bool get isAskingCaptureGuards => platform.isSupported && !_isRecordingStopped;

  /// Attaches to the native plugin once per isolate and completes with whether native calls can be made.
  Future<bool> ensureAttached() => _attached ??= _attach();

  /// Starts attaching for callers that do not wait; an attach failure was reported and reaches only awaiting callers.
  void attachInBackground() => ensureAttached().ignore();

  Future<bool> _attach() async {
    if (!platform.isSupported) return false;
    final binding = WidgetsFlutterBinding.ensureInitialized();
    binding.addObserver(this);
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _onFrame());
    _applyLifecycle(binding.lifecycleState);
    final RetrecNativeStatus status;
    try {
      status = await _sessionTransport.attach(this);
    } on MissingPluginException catch (error) {
      logFailureOnce('attach', error);
      return false;
    } catch (error, stack) {
      logFailureOnce('attach', error);
      reportFailure('call attach', error, stack);
      rethrow;
    }
    if (status.isRecordingStopped) {
      onRecordingStopped();
      return true;
    }
    _isUxBridgeSupported = status.isUxBridgeSupported;
    _isApiFailureDetectionSupported = status.isApiFailureDetectionSupported;
    ux.onAttached(isSupported: _isUxBridgeSupported);
    if (!_isGeometryEventSeen) capture.geometryRevision = status.geometryRevision;
    if (!_isSurfaceEventSeen) capture.isSurfaceLive = status.isSurfaceLive;
    final targetFps = status.captureTargetFps;
    if (!_isRecordingStopped && !_isCaptureEventSeen) {
      _nativeTargetFps = targetFps;
      capture.captureRun = status.captureRun;
    }
    _applyScreenRecordingPolicy();
    final sessionId = status.sessionId;
    if (sessionId != null) onRecordingStarted(sessionId);
    return true;
  }

  /// Screen recording policies & capture guard delegation.
  void addScreenRecordingPolicy(Object owner, RetrecScreenRecordingConfiguration policy) {
    if (!_isActiveInstance) return;
    if (RetrecScreenStore.addPolicy(owner, policy)) _applyScreenRecordingPolicy();
  }

  void removeScreenRecordingPolicy(Object owner) {
    if (!_isActiveInstance) return;
    if (RetrecScreenStore.removePolicy(owner)) _applyScreenRecordingPolicy();
  }

  void addCaptureGuard(Object owner, bool Function() isRestricting, VoidCallback onDropped) {
    if (_isDisposed) return;
    _captureGuards.addGuard(owner, isRestricting, onDropped);
  }

  void removeCaptureGuard(Object owner) => _captureGuards.removeGuard(owner);

  void _applyScreenRecordingPolicy() {
    final fps = _nativeTargetFps;
    final isAllowed = _isActiveInstance && !_isRecordingStopped && !_isUiCapturesPaused;
    if (isAllowed && RetrecScreenStore.allowVisuals && fps != null) {
      capture.start(fps);
    } else {
      capture.stop();
    }
    ux.onRecordingStateChanged();
  }

  /// Takes effect at once, before native hears of it.
  void setUiCapturesPaused(bool isPaused) {
    _isUiCapturesPaused = isPaused;
    _applyScreenRecordingPolicy();
  }

  /// Returns whether native was asked.
  bool detectApiFailure(Map<String, Object?> request) {
    if (!_isApiFailureDetectionSupported) return false;
    _callPlatform(() => _uxTransport.detectApiFailure(request));
    return true;
  }

  void addScreen(RetrecScreenRegistrationImpl registration) {
    if (!_isActiveInstance) return;
    final result = RetrecScreenStore.addScreen(registration);
    if (result.visualsChanged) _applyScreenRecordingPolicy();
    _notifyScreenChange(result.snapshot);
  }

  void raiseScreen(RetrecScreenRegistrationImpl registration) {
    if (!_isActiveInstance) return;
    final snapshot = RetrecScreenStore.raiseScreen(registration);
    if (snapshot != null) _notifyScreenChange(snapshot);
  }

  /// The screens registered after [registration], in order.
  List<RetrecScreenRegistrationImpl> screensAbove(RetrecScreenRegistrationImpl registration) =>
      _isActiveInstance ? RetrecScreenStore.screensAbove(registration) : const <RetrecScreenRegistrationImpl>[];

  /// The members of [screens] still registered, in order.
  List<RetrecScreenRegistrationImpl> registeredIn(Set<RetrecScreenRegistrationImpl> screens) =>
      _isActiveInstance ? RetrecScreenStore.registeredIn(screens) : const <RetrecScreenRegistrationImpl>[];

  void removeScreen(RetrecScreenRegistrationImpl registration) {
    if (!_isActiveInstance) return;
    final snapshot = RetrecScreenStore.removeScreen(registration);
    if (snapshot != null) _notifyScreenChange(snapshot);
  }

  void _notifyScreenChange(RetrecScreenChangeSnapshot snapshot) {
    ux.onScreenChanged(
      snapshot.previousScreenName,
      snapshot.currentScreenName,
      screenIgnored: snapshot.frontIgnoredIssues,
    );
  }

  /// Active screen recording policies, for tests.
  @visibleForTesting
  int get screenRecordingPolicyCount => _isActiveInstance ? RetrecScreenStore.screenRecordingPolicyCount : 0;

  @visibleForTesting
  int get captureGuardCount => _captureGuards.guardCount;

  /// Listeners waiting for a session, for tests.
  @visibleForTesting
  int get sessionListenerCount => _sessionListeners.listenerCount;

  /// Runs a Dart `Retrec.init`.
  Future<void> initialize(String apiKey, RetrecConfiguration? configuration) async {
    if (!await ensureAttached()) return;
    const retrec = RetrecImpl();
    RetrecErrorReporter.install(
      isRecordingStopped: () => isRecordingStopped,
      addEvent: (String eventId, RetrecState state) => retrec.addEvent(eventId, state: state),
    );
    await _sessionTransport.init(apiKey, configuration);
  }

  void logFailureOnce(String call, Object error) => _failureService.logFailureOnce(call, error);

  @override
  void reportFailure(String reason, Object? error, StackTrace? stack) =>
      _failureService.reportFailure(reason, error, stack);

  /// Calls [listener] once the native session started (immediately when it already has); never after a terminal stop.
  /// Returns the token of a listener that waits, for [removeSessionListener].
  int? addSessionListener(void Function(String sessionId) listener) =>
      _sessionListeners.addListener(listener, currentSessionId: _sessionId, isRecordingStopped: _isRecordingStopped);

  void removeSessionListener(int token) => _sessionListeners.removeListener(token);

  /// A throwing listener must not keep the others from hearing about the session.
  static void notifySessionListener(void Function(String sessionId) listener, String sessionId) =>
      RetrecSessionListenerService.notifyListener(listener, sessionId);

  /// Runs [call], the native `stopRecording` or `eraseAllData`, and stops this isolate for good right after [call]
  /// queued its native call, so a call made by a provider's `onProviderRemove` follows the stop.
  Future<T> stopping<T>(Future<T> Function() call) {
    final result = call();
    onStopRequested();
    return result;
  }

  /// Dart's `stopRecording` is terminal in the native SDK: stop producing captures and states for good. Nothing records
  /// from now on, also before native confirms the stop with `recordingStopped`.
  void onStopRequested() {
    _isRecordingStopped = true;
    if (_isActiveInstance) RetrecExchangeCopyStore.clear();
    _captureGuards.cancelRetries();
    _captureGuards.dropGuards();
    _sessionId = null;
    _nativeTargetFps = null;
    capture.stop();
    sampler.stop();
    ux.onRecordingStateChanged();
  }

  void _dispose() {
    final wasActive = _isActiveInstance;
    _isDisposed = true;
    _isRecordingStopped = true;
    if (wasActive) RetrecExchangeCopyStore.clear();
    _captureGuards.cancelRetries();
    _nativeTargetFps = null;
    capture.stop();
    sampler.clear();
    ux.dispose();
    if (_attached == null) return;
    WidgetsBinding.instance.removeObserver(this);
  }

  void _reportUxEvent(String eventId, {int timePassedMs = 0, int? durationMs}) {
    if (!_isUxSamplingActive || RetrecScreenStore.isFrontEventIgnored(eventId)) return;
    _callPlatform(() => _uxTransport.reportUxEvent(eventId, timePassedMs: timePassedMs, durationMs: durationMs));
  }

  void _callPlatform(Future<void> Function() call, {bool cleanup = false}) {
    if (!platform.isSupported) return;
    unawaited(
      ensureAttached()
          .then((bool ok) {
            if (!ok || (_nativeStopped && !cleanup)) return null;
            return call();
          })
          .catchError((Object error, StackTrace stack) {
            logFailureOnce('ux', error);
          }),
    );
  }

  void _onFrame() {
    if (_isRecordingStopped) return;
    // Counted before the SDK's own work below, which must not make a frame finished before a press's response deadline
    // look late. It runs no app code and reports nothing; a guard that blocks captures still clears pending presses.
    ux.onFrameProduced();
    if (!_captureGuards.applyGuardsOnFrame()) return;
    capture.onFrame();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _applyLifecycle(state);

  @override
  void didHaveMemoryPressure() => capture.onMemoryPressure();

  /// Inactive windows can still be visible (PiP, split screen or an overlay), as with native View capture. Surface
  /// readiness gates snapshots independently; hidden, paused and detached apps stop capturing. Going from resumed to
  /// inactive answers presses on enabled controls still waiting for a response: a system sheet or permission dialog
  /// may have covered the app.
  void _applyLifecycle(AppLifecycleState? state) {
    if (_lifecycleState == AppLifecycleState.resumed && state == AppLifecycleState.inactive) {
      ux.tapDetector.onAppInactive();
    }
    _lifecycleState = state;
    final isPaused = switch (state) {
      AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached => true,
      AppLifecycleState.resumed || AppLifecycleState.inactive || null => false,
    };
    _isPaused = isPaused;
    sampler.isPaused = isPaused;
    capture.isPaused = isPaused;
    ux.onRecordingStateChanged();
  }

  /// A capture start or stop that arrived while attaching is newer than the attach reply's capture rate.
  @override
  void onCaptureStart(double targetFps, int run) {
    _isCaptureEventSeen = true;
    if (_isRecordingStopped) return;
    _nativeTargetFps = targetFps;
    capture.captureRun = run;
    _applyScreenRecordingPolicy();
  }

  @override
  void onCaptureStop() {
    _isCaptureEventSeen = true;
    _nativeTargetFps = null;
    _applyScreenRecordingPolicy();
  }

  /// A geometry event that arrived while attaching is newer than the attach reply's revision.
  @override
  void onCaptureInvalidate(int geometryRevision) {
    _isGeometryEventSeen = true;
    capture.invalidate(geometryRevision);
  }

  @override
  void onCaptureReady() => capture.onNativeReady();

  /// A surface event that arrived while attaching is newer than the attach reply's snapshot.
  @override
  void onSurfaceLive(bool isLive) {
    _isSurfaceEventSeen = true;
    capture.isSurfaceLive = isLive;
  }

  /// The native session started: sample providers from now on. A start that native announced before this isolate's
  /// stop reached it still reaches the listeners (the session's data exists), but nothing records any more.
  @override
  void onRecordingStarted(String sessionId) {
    if (!_isRecordingStopped) {
      _sessionId = sessionId;
      sampler.isRecording = true;
      ux.onRecordingStateChanged();
    }
    _sessionListeners.notifyAll(sessionId);
  }

  /// The native recorder stopped, possibly not on Dart's request (critical error, remote disablement). A native stop
  /// is final for the process (one recorder per process), so this isolate stops for good as after `stopRecording`:
  /// providers are removed (and notified) and later registrations are refused.
  @override
  void onRecordingStopped() {
    _nativeStopped = true;
    _sessionId = null;
    _sessionListeners.clear();
    onStopRequested();
  }

  @override
  Future<bool> sendStateBatch(Uint8List batch) async {
    final isAttached = await ensureAttached();
    return isAttached && !_isRecordingStopped && await _stateTransport.sendStateBatch(batch);
  }
}
