import 'capture/retrec_capture_stats.dart';
import 'configuration.dart';
import 'internal/retrec_impl.dart';
import 'network/retrec_api_request.dart';
import 'screens/retrec_screen_arguments.dart';
import 'screens/retrec_screen_registration.dart';
import 'state/retrec_state.dart';
import 'ux/retrec_ux_issue.dart';

/// Entry point of the Retrec Session Replay SDK for Flutter. Mirrors the Android `Retrec` facade.
///
/// Android only for now: on other platforms nothing is recorded. Every call returns at once, `RetrecRoot` only adds a
/// repaint boundary, the other widgets only render their child, and a `RetrecNavigatorObserver` still calls the app's
/// naming, argument and configuration callbacks. Only the root (UI) isolate records; in other isolates (`compute`,
/// `Isolate.run`) every call is a no-op too.
///
/// Call [init] first, on every app start. A call that reaches native and needs it initialised ([startRecording],
/// [stopRecording], [registerScreen] and the screen widgets, [addEvent], [addApiRequest], [showToast], [setUserId],
/// [eraseAllData]) made before init crashes the app, as in the Android SDK. [debugStats] needs no init, and
/// [provideState] and [removeState] only register in Dart until a recording starts.
abstract final class Retrec {
  static const RetrecImpl _impl = RetrecImpl();

  /// Whether this platform records sessions.
  static bool get isSupported => _impl.isSupported;

  /// Initialises the SDK with [apiKey]. The first `init` in a process wins, including the native `RetrecFlutter.init`
  /// in `Application.onCreate` (recommended: it also covers crashes before the Flutter engine starts). Calling that
  /// needs the app module to depend on `io.retrec.replay.internal:flutter` itself, at the version this plugin pins: the
  /// plugin's own dependency is not on the app's compile classpath. The first init of the process fixes the native API
  /// key and settings: a later call does not change them, but still hands native this engine's current Activity. In
  /// each attached engine's root isolate, the first call installs the error hooks, before its native init; later calls
  /// leave them as they are. A call from a non-root isolate, or in an engine without the plugin, completes without
  /// installing them. Either init entry point satisfies the native prerequisite of the other calls; a Dart call adds,
  /// per engine, the Dart error hooks and hands native the engine's current Activity.
  ///
  /// The future completes without a native init where there is no plugin or the platform is unsupported, and with an
  /// error when the plugin attach fails (a malformed attach reply). Otherwise it completes once the native init call
  /// returned; native storage work may still be pending. As in the Android SDK, an exception the native init throws
  /// (an invalid configuration, for example) crashes the app.
  /// `RetrecFlutter.init(application, apiKey)` uses the native defaults and
  /// `RetrecFlutter.init(application, apiKey, networkBaseUrl)` sets a self-hosted URL; no native overload takes the
  /// other [RetrecConfiguration] settings (metered uploads, pre-erase, Log Viewer indicator), so an app that needs them
  /// initialises from Dart only.
  ///
  /// It also records uncaught Dart errors as `FlutterError` events by chaining `FlutterError.onError` and
  /// `PlatformDispatcher.instance.onError`; call it after other error reporters set theirs. An error's message
  /// is never recorded, because it can carry user data. Every error still reaches the previous handlers.
  ///
  /// The previous `PlatformDispatcher.instance.onError` handler is then called in the zone in which `init` ran, not in
  /// the one in which it was set: call `init` in the zone where the other reporter set its handler, or have that
  /// handler bound to its zone (`Zone.current.bindBinaryCallback`) when it is set.
  static Future<void> init(String apiKey, {RetrecConfiguration? configuration}) =>
      _impl.init(apiKey, configuration: configuration);

  /// Requests recording. The first request in a process wins, also over a native start from the host app or another
  /// engine: the [configuration] of a later request, [RetrecRecordingConfiguration.ignoredUxIssues] included, is not
  /// applied. [onRecordingStarted] receives the session id once the native session starts (immediately if it already
  /// has), for correlation with other analytics. If the request fails, the future completes with its error and
  /// [onRecordingStarted] is dropped unless it has already run.
  ///
  /// [configuration] is copied when this is called, so later changes to its collections have no effect.
  static Future<void> startRecording({
    String? delayReason,
    RetrecRecordingConfiguration? configuration,
    void Function(String sessionId)? onRecordingStarted,
  }) => _impl.startRecording(
    delayReason: delayReason,
    configuration: configuration,
    onRecordingStarted: onRecordingStarted,
  );

  /// Stops recording; what was recorded is kept. Recording cannot be restarted in this process (native contract).
  ///
  /// Init must come first: [init], or `RetrecFlutter.init` in `Application.onCreate`.
  static Future<void> stopRecording([String? reason]) => _impl.stopRecording(reason);

  /// Sets the ID of the signed-in user of your app, so that the sessions in which a person was signed in can be found
  /// and erased on request. Pass an internal account ID, not an email, phone number or name, and `null` when the user
  /// signs out.
  ///
  /// The ID identifies sessions, not data inside a session: a request to erase a user's data removes every whole
  /// session in which that ID was set, including what was recorded in it before or after the ID was set. The ID is
  /// recorded as a State of the session, from the moment it is set until another ID or `null` is set. A recording
  /// carries it only when it is set or changed during that recording; the first recording of a session carries the ID
  /// the session starts with. Setting the same ID again does nothing, so it can be called at every app start or
  /// sign-in. It does not count toward the recording size limit and is always recorded. Where it might not be, the call
  /// is refused: when it could give one recording (15 seconds) more than 10 user IDs, calls not yet applied and the ID
  /// the first recording of a session starts with included and sign-outs not counted, or when the ID is longer than
  /// 1,024 characters, counted as `String.length` counts them. A refused call stops recording. The session that was
  /// recording is deleted from the device, and nothing more of it is uploaded but a request that was already being
  /// sent; what it uploaded before stays. When 100 sessions already wait for that deletion, or the session cannot be
  /// stored as one waiting for it, everything the SDK stored on the device is erased instead, as [eraseAllData] does.
  /// Before [startRecording] a refused call keeps recording from starting.
  /// It may be called before [startRecording]: the session then starts with that ID.
  ///
  /// Before presenting any information of a new user, `await setUserId(id)` and present it only after the returned
  /// future has completed; at sign-out, `await setUserId(null)` before showing the signed-out state. Data that is shown
  /// before the ID is set is already being recorded: if the session ends or the process dies before the ID is recorded,
  /// or a recording that holds that data is rolled over and uploaded and the ID is never set, that data sits in a
  /// session that carries no ID and cannot be found by a request to erase that user's data. The SDK does not enforce
  /// this order: awaiting creates no capture boundary inside the SDK, and UI captures, events and states are recorded
  /// at their own time, with nothing held back, dropped or re-attributed around the call. Keeping the order is the
  /// app's part, and awaiting the future is how the app keeps it.
  ///
  /// The future completes once the plugin has attached and the native `Retrec.setUserId` has returned: native has then
  /// taken the ID, dated at that moment, and writes it to the recording on its own recorder thread, unless it refused
  /// the call as described above. It never completes with an error, and it also completes, without setting the ID,
  /// where the call cannot reach the native SDK: outside the root (UI) isolate, where every Retrec call is a no-op, or
  /// where the plugin could not attach. A channel failure after attach also completes the future without
  /// confirming that native received the ID. Call it from the root isolate after init ([init], or `RetrecFlutter.init` in
  /// `Application.onCreate`); the plugin hands it to the native SDK on the Android main thread. Do not call it from a
  /// [RetrecStateProvider].
  static Future<void> setUserId(String? userId) => _impl.setUserId(userId);

  /// Stops UI captures, the UI sampling of UX issue detection and touch recording until [continueUiCaptures] is called.
  ///
  /// Normally, hide sensitive content with `RetrecHide`, or keep a whole screen out of UI captures with
  /// `enableUiCapturesRecording: false`. Pause only in the rare cases where the app's own flow requires stopping and
  /// continuing UI captures by hand. UI captures taken before the pause stay in the session. Events, States, screen
  /// names and arguments and network requests are still recorded.
  ///
  /// Flutter UI captures stop before this returns. Touch recording, and UI captures of native screens in the same app,
  /// stop once the returned future completes: await it before presenting the sensitive content. The future completes
  /// with an error when the native SDK cannot pause; touches are then
  /// still recorded. Pausing again does nothing. The pause is independent of screens and of the recording and remote
  /// configuration: UI captures run only while none of them stops them. It may be called after init and before
  /// [startRecording], which then starts paused. It ends with this isolate, also at a hot restart. The native
  /// `Retrec.pauseUiCaptures` and other Flutter engines pause on their own: captures continue once none of them pauses.
  static Future<void> pauseUiCaptures() => _impl.setUiCapturesPaused(true);

  /// Ends a pause started by [pauseUiCaptures]. Call it only after the sensitive content has left the screen, including
  /// any exit animation: what is drawn from now on can be captured. Continuing without a pause does nothing. The future fails
  /// with a native SDK that cannot pause, like that of [pauseUiCaptures].
  static Future<void> continueUiCaptures() => _impl.setUiCapturesPaused(false);

  /// Deletes what the SDK stored on this device: recordings, UI captures, crash and duration data, diagnostics and
  /// launch history. Cached feature flags and the last invalid API key remain. It does not delete server data, the
  /// app's own data or system logs. Init must come first: [init], or `RetrecFlutter.init` in `Application.onCreate`.
  ///
  /// It first cancels the ongoing recording and stops uploads for the rest of the app process: recording cannot be
  /// started again until the next app start. Then it persists an erase-pending flag and completes with `true` once that
  /// flag is written: from then on no new upload of data recorded so far starts, and if the deletion does not finish in
  /// this process, the next app start repeats it before any upload. An upload already in flight may still reach the
  /// server. `false` means the erasure could not be scheduled and nothing is guaranteed; call it again. It is also
  /// `false` where there is no plugin or the plugin attach failed.
  static Future<bool> eraseAllData() => _impl.eraseAllData();

  /// Id of the current native session, once it started.
  static String? get sessionId => _impl.sessionId;

  /// Whether a native session is recording now, as far as this isolate knows (always `false` outside the root
  /// isolate). HTTP integrations record nothing and take no request body while it is `false`, like the Android OkHttp
  /// interceptor. The Dio interceptor still keeps its bookkeeping for an options object sent then: it marks the object
  /// so that later exchanges of it are recorded with endpoint and method only, and drops the attempts and bodies it
  /// kept for it.
  static bool get isRecording => _impl.isRecording;

  /// Registers a screen until [RetrecScreenRegistration.unregister]. Prefer `RetrecNavigatorObserver` or `RetrecScreen`.
  /// Init must come first: [init], or `RetrecFlutter.init` in `Application.onCreate`.
  ///
  /// While the screen is registered, [enableTouchRecording] and [enableUiCapturesRecording] combine with AND with the
  /// `RetrecRecordingConfiguration` passed to `Retrec.startRecording` and with every other registered screen: a screen
  /// can only turn recording off. Without screens the recording configuration decides; a `RetrecNavigatorObserver` route
  /// that restricts UI captures blocks UI captures while it is drawn, and touches once the Android SDK has applied that
  /// block. Touches need UI captures:
  /// [enableUiCapturesRecording] `false` turns touches off too.
  ///
  /// With [enableUiCapturesRecording] `false`, UI captures are blocked in Dart from the registration until, after
  /// [RetrecScreenRegistration.unregister], native has answered every call for the screen. Android blocks
  /// touch recording once it has accepted a registration with either flag `false`, a short time later also during a
  /// recording, and this returns before that: for such a registration, with a working Android plugin, await
  /// [RetrecScreenRegistration.acknowledged] before showing what must not be recorded. With both flags `true` (the
  /// default) the screen restricts nothing.
  ///
  /// [isDialog] tells whether the screen is a dialog or a bottom sheet shown above another screen.
  /// [arguments] are copied at registration and recorded unredacted, so never pass private data (see
  /// [RetrecScreenArguments] for when Android records them as unreadable).
  ///
  /// [ignoredUxIssues] are not reported while the screen is in front (see
  /// [RetrecScreenRecordingConfiguration.ignoredUxIssues]); copied at registration. They only add to what the recording
  /// ignores: a type ignored by `RetrecRecordingConfiguration.ignoredUxIssues` stays ignored.
  static RetrecScreenRegistration registerScreen(
    String name, {
    required bool isDialog,
    RetrecScreenArguments? arguments,
    bool enableTouchRecording = true,
    bool enableUiCapturesRecording = true,
    Iterable<RetrecRecordingUxIssue> ignoredUxIssues = const <RetrecRecordingUxIssue>[],
  }) => _impl.registerScreen(
    name,
    isDialog: isDialog,
    arguments: arguments,
    enableTouchRecording: enableTouchRecording,
    enableUiCapturesRecording: enableUiCapturesRecording,
    ignoredUxIssues: ignoredUxIssues,
  );

  /// Adds (or replaces) the provider of [stateId]. Call [removeState] when it is no longer valid. On Android a
  /// [stateId] longer than 1,024 UTF-8 bytes throws an [ArgumentError].
  static void provideState(String stateId, RetrecStateProvider<RetrecState> provider) =>
      _impl.provideState(stateId, provider);

  /// Removes the provider of [stateId]; its state ends on the timeline. With [provider], removes it only while it is
  /// still the provider of [stateId], so a newer registration of the same id stays (the native `expectedProvider`).
  static void removeState(String stateId, {RetrecStateProvider<RetrecState>? provider}) =>
      _impl.removeState(stateId, provider: provider);

  /// Adds an event, optionally with a [state]. [timePassed] says how long ago it happened. When encoding [state]
  /// throws, the event is sent without it; when its JSON exceeds the Android SDK's limits (see [RetrecState.toJson]),
  /// Android drops the whole event.
  static void addEvent(String eventId, {RetrecState? state, Duration timePassed = Duration.zero}) =>
      _impl.addEvent(eventId, state: state, timePassed: timePassed);

  /// Reports a completed HTTP request. UI hiding does not mask these fields; see [RetrecApiRequest]. The request is
  /// copied now, so the caller may reuse its maps and lists afterwards. It bypasses the builder's redaction
  /// (`RetrecApiRequestBuilder`); the native recorder still applies its size limits.
  static void addApiRequest(RetrecApiRequest request) => _impl.addApiRequest(request);

  /// Shows a native Android Toast tracked by the SDK (`Retrec.acceptToast`). The native SDK draws accepted toasts only
  /// in its own View capture, so the toast is absent from Flutter UI captures.
  static void showToast(String text, {bool isLong = false}) => _impl.showToast(text, isLong: isLong);

  /// Dart capture counters (timings, outcomes) for diagnostics and benchmarks.
  static RetrecCaptureStats get captureStats => _impl.captureStats;

  /// Native bridge counters for diagnostics and benchmarks.
  static Future<Map<String, Object?>> debugStats() => _impl.debugStats();
}
