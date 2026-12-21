import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../capture/coryn_capture_scheduler.dart';
import '../configuration.dart';
import '../core/servicelocator/coryn_service_locator.dart';
import '../core/uitree/coryn_privacy_boundary_query.dart';
import '../errors/coryn_error_reporter.dart';
import '../errors/service/coryn_sdk_failure_service.dart';
import '../network/store/coryn_exchange_copy_store.dart';
import '../platform/coryn_default_platform.dart';
import '../platform/coryn_platform.dart';
import '../screens/coryn_screen_registration.dart';
import '../screens/model/coryn_screen_change_snapshot.dart';
import '../screens/store/coryn_screen_store.dart';
import '../state/coryn_state.dart';
import '../state/coryn_state_sampler.dart';
import '../ux/coryn_ux_monitor.dart';
import 'coryn_impl.dart';
import 'service/guard/coryn_capture_guard_service.dart';
import 'service/session/coryn_session_listener_service.dart';
import 'servicelocator/coryn_sdk_service_locator.dart';

/// Orchestrates the platform bridge, state sampler, capture scheduler, screen store/guards, failure service,
/// and UX monitor of the root isolate.
///
/// Mirrors Android's `CorynOrchestratorImpl` + `CorynServiceLocator`: holds no slice-internal data structures of its
/// own, delegating them to focused internal Services and in-RAM Stores.
final class CorynRuntime with WidgetsBindingObserver implements CorynPlatformListener, CorynStateBatchSink {
  CorynRuntime._(this.platform) {
    CorynSdkServiceLocator.bootstrap(platform);
    CorynScreenStore.reset();
    CorynExchangeCopyStore.clear();

    _sessionTransport = CorynServiceLocator.get<CorynSessionTransport>();
    _stateTransport = CorynServiceLocator.get<CorynStateTransport>();
    _uxTransport = CorynServiceLocator.get<CorynUxTransport>();
    _failureService = CorynServiceLocator.get<CorynSdkFailureService>();

    sampler = CorynStateSampler(this);
    capture = CorynCaptureScheduler(CorynServiceLocator.get<CorynCaptureTransport>(), _failureService);
    _captureGuards = CorynCaptureGuardService(
      screenTransport: CorynServiceLocator.get<CorynScreenTransport>(),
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
    ux = CorynUxMonitor(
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
      activeScreenName: () => _isActiveInstance ? CorynScreenStore.activeScreenName : null,
      isSamplingActive: () => _isUxSamplingActive,
      privacyBoundaryQuery: CorynServiceLocator.get<CorynPrivacyBoundaryQuery>(),
    );
  }

  /// Distinct SDK failure reasons attempted per isolate; failed attempts and later occurrences are not retried.
  static const int maxReportedFailures = CorynSdkFailureService.maxReportedFailures;

  /// Stack lines sent per failure; native keeps 1,000 characters of a failure's details.
  static const int maxStackLines = CorynSdkFailureService.maxStackLines;

  static CorynRuntime? _instance;

  /// The runtime of this isolate.
  static CorynRuntime get instance => _instance ??= CorynRuntime._(CorynDefaultPlatform.create());

  /// Replaces the runtime for tests.
  @visibleForTesting
  static void debugReset(CorynPlatform platform) {
    _instance?._dispose();
    CorynErrorReporter.debugReset();
    _instance = CorynRuntime._(platform);
  }

  final CorynPlatform platform;
  late final CorynSessionTransport _sessionTransport;
  late final CorynStateTransport _stateTransport;
  late final CorynUxTransport _uxTransport;
  late final CorynSdkFailureService _failureService;
  late final CorynCaptureGuardService _captureGuards;
  final CorynSessionListenerService _sessionListeners = CorynSessionListenerService();
  late final CorynStateSampler sampler;
  late final CorynCaptureScheduler capture;
  late final CorynUxMonitor ux;

  Future<bool>? _attached;
  String? _sessionId;
  bool _isDisposed = false;
  bool _isRecordingStopped = false;
  bool _nativeStopped = false;
  bool _isPaused = false;
  bool _isUxBridgeSupported = false;
  double? _nativeTargetFps;
  AppLifecycleState? _lifecycleState;
  bool _isCaptureEventSeen = false;
  bool _isGeometryEventSeen = false;
  bool _isSurfaceEventSeen = false;

  /// Whether this runtime is still the active isolate instance and allowed to mutate shared process-scope stores.
  bool get _isActiveInstance => !_isDisposed && identical(_instance, this);

  bool get _isUxSamplingActive =>
      _isActiveInstance &&
      _isUxBridgeSupported &&
      isRecording &&
      !_isPaused &&
      CorynScreenStore.allowVisuals &&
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
    final CorynNativeStatus status;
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
  void addScreenRecordingPolicy(Object owner, CorynScreenRecordingConfiguration policy) {
    if (!_isActiveInstance) return;
    if (CorynScreenStore.addPolicy(owner, policy)) _applyScreenRecordingPolicy();
  }

  void removeScreenRecordingPolicy(Object owner) {
    if (!_isActiveInstance) return;
    if (CorynScreenStore.removePolicy(owner)) _applyScreenRecordingPolicy();
  }

  void addCaptureGuard(Object owner, bool Function() isRestricting, VoidCallback onDropped) {
    if (_isDisposed) return;
    _captureGuards.addGuard(owner, isRestricting, onDropped);
  }

  void removeCaptureGuard(Object owner) => _captureGuards.removeGuard(owner);

  void _applyScreenRecordingPolicy() {
    final fps = _nativeTargetFps;
    if (_isActiveInstance && !_isRecordingStopped && CorynScreenStore.allowVisuals && fps != null) {
      capture.start(fps);
    } else {
      capture.stop();
    }
    ux.onRecordingStateChanged();
  }

  void addScreen(CorynScreenRegistrationImpl registration) {
    if (!_isActiveInstance) return;
    final result = CorynScreenStore.addScreen(registration);
    if (result.visualsChanged) _applyScreenRecordingPolicy();
    _notifyScreenChange(result.snapshot);
  }

  void raiseScreen(CorynScreenRegistrationImpl registration) {
    if (!_isActiveInstance) return;
    final snapshot = CorynScreenStore.raiseScreen(registration);
    if (snapshot != null) _notifyScreenChange(snapshot);
  }

  /// The screens registered after [registration], in order.
  List<CorynScreenRegistrationImpl> screensAbove(CorynScreenRegistrationImpl registration) =>
      _isActiveInstance ? CorynScreenStore.screensAbove(registration) : const <CorynScreenRegistrationImpl>[];

  /// The members of [screens] still registered, in order.
  List<CorynScreenRegistrationImpl> registeredIn(Set<CorynScreenRegistrationImpl> screens) =>
      _isActiveInstance ? CorynScreenStore.registeredIn(screens) : const <CorynScreenRegistrationImpl>[];

  void removeScreen(CorynScreenRegistrationImpl registration) {
    if (!_isActiveInstance) return;
    final snapshot = CorynScreenStore.removeScreen(registration);
    if (snapshot != null) _notifyScreenChange(snapshot);
  }

  void _notifyScreenChange(CorynScreenChangeSnapshot snapshot) {
    ux.onScreenChanged(
      snapshot.previousScreenName,
      snapshot.currentScreenName,
      screenIgnored: snapshot.frontIgnoredIssues,
    );
  }

  /// Active screen recording policies, for tests.
  @visibleForTesting
  int get screenRecordingPolicyCount => _isActiveInstance ? CorynScreenStore.screenRecordingPolicyCount : 0;

  @visibleForTesting
  int get captureGuardCount => _captureGuards.guardCount;

  /// Listeners waiting for a session, for tests.
  @visibleForTesting
  int get sessionListenerCount => _sessionListeners.listenerCount;

  /// Runs a Dart `Coryn.init`.
  Future<void> initialize(String apiKey, CorynConfiguration? configuration) async {
    if (!await ensureAttached()) return;
    const coryn = CorynImpl();
    CorynErrorReporter.install(
      includeMessages: configuration?.includeErrorMessages ?? false,
      isRecordingStopped: () => isRecordingStopped,
      addEvent: (String eventId, CorynState state) => coryn.addEvent(eventId, state: state),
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
      CorynSessionListenerService.notifyListener(listener, sessionId);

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
    if (_isActiveInstance) CorynExchangeCopyStore.clear();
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
    if (wasActive) CorynExchangeCopyStore.clear();
    _captureGuards.cancelRetries();
    _nativeTargetFps = null;
    capture.stop();
    sampler.clear();
    ux.dispose();
    if (_attached == null) return;
    WidgetsBinding.instance.removeObserver(this);
  }

  void _reportUxEvent(String eventId, {int timePassedMs = 0, int? durationMs}) {
    if (!_isUxSamplingActive || CorynScreenStore.isFrontEventIgnored(eventId)) return;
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
