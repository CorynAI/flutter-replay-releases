import 'dart:async';

import '../configuration.dart';
import '../internal/coryn_runtime.dart';
import '../ux/coryn_ux_issue.dart';
import 'coryn_screen_arguments.dart';

/// A screen registered with `Coryn.registerScreen`. Call [unregister] when the screen goes away. Init must come
/// first: `Coryn.init`, or `CorynFlutter.init` in `Application.onCreate`.
abstract final class CorynScreenRegistration {
  const CorynScreenRegistration._();

  String get name;
  CorynScreenRecordingConfiguration get recordingConfiguration;

  /// Whether the screen is a dialog or a bottom sheet shown above another screen.
  bool get isDialog;

  bool get isUnregistered;

  /// Whether [acknowledged] has completed. It stays `true` after [unregister]: it does not tell whether the screen's
  /// restriction is in force now.
  bool get isAcknowledged;

  /// Completes once: when Dart receives native's success reply to a send of the screen while it is still registered,
  /// or, where there is no native side to register with (an unsupported platform, an engine without the plugin, a
  /// failed attach), once that is known. On Android with the plugin attached it means the plugin accepted the
  /// registration and handed it to the SDK; it does not prove that a recorder applied it (after a final stop nothing
  /// is). It never completes when the screen is unregistered before that reply is processed, or when the call fails.
  Future<void> get acknowledged;

  /// Ends the screen. Safe to call more than once.
  void unregister();
}

/// The SDK's side of a [CorynScreenRegistration]: sending and release bookkeeping. Not exported.
final class CorynScreenRegistrationImpl extends CorynScreenRegistration {
  CorynScreenRegistrationImpl._(this.name, this.isDialog, this._arguments, this._runtime, this.recordingConfiguration)
    : super._();

  /// Registers [name] (no-op on unsupported platforms). [configuration] is copied now, so the registration and every
  /// send of it (also a re-send above a newer screen) use what it held at this call.
  static CorynScreenRegistrationImpl register(
    CorynRuntime runtime,
    String name,
    bool isDialog,
    CorynScreenArguments? arguments,
    CorynScreenRecordingConfiguration configuration, {
    Set<CorynScreenRegistrationImpl> above = const <CorynScreenRegistrationImpl>{},
  }) {
    final recordingConfiguration = _snapshot(configuration);
    final values = arguments == null ? null : corynScreenArgumentValues(arguments);
    if (!runtime.platform.isSupported) {
      return CorynScreenRegistrationImpl._(name, isDialog, values, null, recordingConfiguration)
        .._acknowledgement.complete();
    }
    final registration = CorynScreenRegistrationImpl._(name, isDialog, values, runtime, recordingConfiguration);
    runtime.addScreen(registration);
    final raised = <CorynScreenRegistrationImpl>[
      for (final screen in runtime.registeredIn(above))
        if (screen._isLive) screen,
    ];
    raised.forEach(runtime.raiseScreen);
    registration._track(registration._registerFirst(runtime, raised));
    return registration;
  }

  /// An empty [CorynScreenRecordingConfiguration.ignoredUxIssues] keeps the shared empty constant.
  static CorynScreenRecordingConfiguration _snapshot(CorynScreenRecordingConfiguration configuration) {
    final ignored = configuration.ignoredUxIssues.toSet();
    return CorynScreenRecordingConfiguration(
      enableTouchRecording: configuration.enableTouchRecording,
      enableUiCapturesRecording: configuration.enableUiCapturesRecording,
      ignoredUxIssues: ignored.isEmpty
          ? const <CorynRecordingUxIssue>{}
          : Set<CorynRecordingUxIssue>.unmodifiable(ignored),
    );
  }

  @override
  final String name;
  @override
  final CorynScreenRecordingConfiguration recordingConfiguration;
  @override
  final bool isDialog;
  final Map<String, Object>? _arguments;
  final CorynRuntime? _runtime;

  /// Whether [arguments] hold what this screen was registered with, whatever was put into its bundle since.
  bool isRegisteredWith(CorynScreenArguments? arguments) => corynScreenArgumentsHold(arguments, _arguments);

  /// Handle of the newest call native accepted, while registered.
  int? _nativeHandle;

  /// Calls not yet answered (and their cleanup); [unregister] waits for them before lifting the screen's restriction.
  final Set<Future<void>> _calls = <Future<void>>{};
  bool _isUnregistered = false;

  /// A registration or teardown failed, so native may still hold this screen under a handle that cannot be released:
  /// its UI capture block stays after [unregister], under [_uncertainScreens].
  bool _isNativeStateUnknown = false;

  /// One owner for the blocks of every unregistered screen native may still hold, so the runtime keeps none of them.
  static final Object _uncertainScreens = Object();

  /// Native ignores a handle it no longer holds and never hands one out twice, so a teardown that failed is sent again.
  static const List<Duration> releaseRetryDelays = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 10),
  ];

  @override
  bool get isUnregistered => _isUnregistered;

  final Completer<void> _acknowledgement = Completer<void>();

  @override
  bool get isAcknowledged => _acknowledgement.isCompleted;

  @override
  Future<void> get acknowledged => _acknowledgement.future;

  bool _isSuperseded = false;

  /// The owner shows a newer screen in its place and this one is no longer visible: it is not sent again.
  void supersede() => _isSuperseded = true;

  bool get _isLive => !_isUnregistered && !_isSuperseded;

  void _track(Future<void> call) {
    _calls.add(call);
    call.whenComplete(() => _calls.remove(call)).ignore();
  }

  /// Without a native side (no plugin in this engine, or an attach failure that `Coryn.init` reports) nothing waits.
  /// One unregistered or superseded meanwhile is not sent. [raised] are sent again right after it, the live ones each
  /// with a new handle that replaces the old one once accepted, so native keeps them above it without a gap.
  Future<void> _registerFirst(CorynRuntime runtime, List<CorynScreenRegistrationImpl> raised) async {
    try {
      if (!await runtime.ensureAttached()) {
        _acknowledgement.complete();
        return;
      }
    } catch (_) {
      _acknowledgement.complete();
      return;
    }
    if (!_isLive) return;
    final call = _send(runtime);
    for (final screen in raised) {
      if (screen._isLive) screen._track(screen._send(runtime));
    }
    await call;
  }

  /// Answers arrive in send order, so an accepted call is the newest one native accepted: it replaces an older handle
  /// (not native's current screen once the newer one is registered). A failed call is not sent again: native may
  /// already hold the screen under a handle Dart never learns.
  Future<void> _send(CorynRuntime runtime) async {
    final int handle;
    try {
      handle = await runtime.platform.registerScreen(
        name,
        isDialog,
        _arguments,
        recordingConfiguration: recordingConfiguration,
      );
    } catch (error, stack) {
      _isNativeStateUnknown = true;
      runtime.reportFailure('call registerScreen', error, stack);
      return;
    }
    if (_isUnregistered) {
      await _release(runtime, handle);
      return;
    }
    final replaced = _nativeHandle;
    _nativeHandle = handle;
    if (!_acknowledgement.isCompleted) _acknowledgement.complete();
    if (replaced != null) await _release(runtime, replaced);
  }

  Future<void> _release(CorynRuntime runtime, int handle) async {
    for (var attempt = 0; ; attempt++) {
      try {
        await runtime.platform.unregisterScreen(handle);
        return;
      } catch (error, stack) {
        if (attempt == releaseRetryDelays.length) {
          _isNativeStateUnknown = true;
          runtime.reportFailure('call unregisterScreen', error, stack);
          return;
        }
      }
      await Future<void>.delayed(releaseRetryDelays[attempt]);
    }
  }

  @override
  void unregister() {
    if (_isUnregistered) return;
    _isUnregistered = true;
    final runtime = _runtime;
    if (runtime == null) return;
    runtime.removeScreen(this);
    unawaited(_unregister(runtime));
  }

  /// Calls still unanswered unregister the handle they get. The removal waits for attach like a first registration, so
  /// native gets it after a screen registered earlier in the same turn.
  Future<void> _unregister(CorynRuntime runtime) async {
    await runtime.ensureAttached().catchError((_) => false);
    final handle = _nativeHandle;
    _nativeHandle = null;
    if (handle != null) await _release(runtime, handle);
    await Future.wait(List<Future<void>>.of(_calls));
    _releasePolicy(runtime);
  }

  /// The shared block is added first, so UI captures never resume in between.
  void _releasePolicy(CorynRuntime runtime) {
    if (_isNativeStateUnknown && !recordingConfiguration.enableUiCapturesRecording) {
      runtime.addScreenRecordingPolicy(
        _uncertainScreens,
        const CorynScreenRecordingConfiguration(enableTouchRecording: false, enableUiCapturesRecording: false),
      );
    }
    runtime.removeScreenRecordingPolicy(this);
  }
}
