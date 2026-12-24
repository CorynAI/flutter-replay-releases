import 'ux/retrec_ux_issue.dart';

/// When the Log Viewer indicator is shown (needs the native `io.retrec.replay.api:log-viewer` artifact).
/// Mirrors the Android `RetrecLogViewerIndicatorVisibility`.
enum RetrecLogViewerIndicatorVisibility {
  /// Always visible.
  visibleAlways('VISIBLE_ALWAYS'),

  /// Visible when any SDK configuration error was encountered (orange or red).
  visibleIfAnyErrors('VISIBLE_IF_ANY_ERRORS'),

  /// Visible only for errors that cancel recording (red).
  visibleIfRecordingCriticalErrors('VISIBLE_IF_RECORDING_CRITICAL_ERRORS'),

  /// Never visible.
  gone('GONE');

  const RetrecLogViewerIndicatorVisibility(this.nativeName);

  /// Name of the Android enum constant.
  final String nativeName;
}

/// SDK configuration passed to `Retrec.init`. Mirrors the Android `RetrecConfiguration.Builder`.
///
/// The first `init` call in a process wins, including the native `RetrecFlutter.init` from `Application.onCreate` (the
/// Android SDK's `Retrec.init` is rejected in an app that contains this plugin).
final class RetrecConfiguration {
  const RetrecConfiguration({
    this.networkBaseUrl,
    this.isUploadOnMeteredNetworkAllowed,
    this.isPreEraseEnabled,
    this.logViewerIndicatorVisibility,
    this.logViewerIndicatorPaddingTop,
    this.logViewerIndicatorPaddingRight,
  });

  /// Base API URL for self-hosted deployments. Leave `null` for the Retrec cloud.
  final String? networkBaseUrl;

  /// Whether recordings may upload on metered networks. `null` keeps the SDK default.
  final bool? isUploadOnMeteredNetworkAllowed;

  /// Whether the sessions, recordings, UI captures, crash and duration data and diagnostics stored by earlier app runs
  /// are erased at initialisation. Recording does not wait for it and keeps what it records; nothing is uploaded until
  /// the erasure has finished, which a completed `Retrec.init` does not mean. This erasure keeps the user ID, cached
  /// feature flags and the last invalid API key. If it fails, recording and uploading stay stopped. An erasure cut
  /// short is repeated at the next start whatever this says, and one left by `Retrec.eraseAllData` keeps its wider
  /// scope, which also deletes the user ID. `null` keeps the SDK default (`false`).
  final bool? isPreEraseEnabled;

  final RetrecLogViewerIndicatorVisibility? logViewerIndicatorVisibility;

  /// Extra top padding of the Log Viewer indicator, in dp.
  final int? logViewerIndicatorPaddingTop;

  /// Extra right padding of the Log Viewer indicator, in dp.
  final int? logViewerIndicatorPaddingRight;

  Map<String, Object?> toMap() => <String, Object?>{
    'networkBaseUrl': networkBaseUrl,
    'isUploadOnMeteredNetworkAllowed': isUploadOnMeteredNetworkAllowed,
    'isPreEraseEnabled': isPreEraseEnabled,
    'logViewerIndicatorVisibility': logViewerIndicatorVisibility?.nativeName,
    'logViewerIndicatorPaddingTop': logViewerIndicatorPaddingTop,
    'logViewerIndicatorPaddingRight': logViewerIndicatorPaddingRight,
  };
}

/// Recording configuration passed to `Retrec.startRecording`. Mirrors the Android `RetrecRecordingConfiguration`.
final class RetrecRecordingConfiguration {
  const RetrecRecordingConfiguration({
    this.uiCapturingEnabled = false,
    this.enableTouchRecording = false,
    this.memoryLeakCodePackages = const <String>{},
    this.ignoredUxIssues = const <RetrecRecordingUxIssue>[],
  });

  /// Whether UI captures (visuals) are recorded. Defaults to false: hide private content with `RetrecHide` before
  /// enabling it. Content inside `RetrecHide` is left out of the visuals, and the backend can only lower this.
  final bool uiCapturingEnabled;

  /// Enables touch recording for this session. Defaults to false. Android records touches only while it allows UI
  /// captures: with [uiCapturingEnabled] `false`, while the backend turns UI captures off, or while a registered screen
  /// disables UI captures, no touch is recorded even when this is `true`. Active screens can only restrict it. A
  /// covered `RetrecNavigatorObserver` route without UI captures that is still drawn (a back gesture) stops touches once
  /// the Android SDK has applied its block. `RetrecHide` never stops touch recording.
  final bool enableTouchRecording;

  /// Kept for compatibility with the Android `RetrecRecordingConfiguration`. The Android SDK tracks memory leaks only in
  /// native Android apps, so in a Flutter app this has no effect.
  final Set<String> memoryLeakCodePackages;

  /// UX issue types that are not reported for the whole recording. Defaults to none; duplicates count once.
  /// `Retrec.startRecording` copies the collection when it is called, so later changes to it have no effect.
  ///
  /// Only the UX issue reports are suppressed: requests, touches, UI captures, states, custom events and privacy
  /// controls are recorded and applied as before. Scopes combine with OR: a type ignored here stays ignored for every
  /// screen, request and element, and no narrower setting re-enables it (for example `RetrecIgnoreApiError(false)` or a
  /// `RetrecScreenRecordingConfiguration` without it). A screen can additionally ignore any type while it is in front.
  /// As with the other settings, the first recording request of the process wins: the ignores of a later
  /// `Retrec.startRecording` are not applied.
  ///
  /// Only the Android SDK applies this setting, to every UX issue, including those detected in Dart (`LongSpinner`,
  /// `StateLostOnRotation`, `DeadTap`, `DisabledTap` and `RageTap`): Dart hands them to it whatever the recording
  /// ignores. An Android SDK that does not know this setting reports them all. The default (none) sends the same
  /// configuration as before.
  final Iterable<RetrecRecordingUxIssue> ignoredUxIssues;

  /// [ignoredUxIssues] is sent only when it is not empty, as a list of event IDs.
  Map<String, Object?> toMap() {
    final ignored = retrecUxEventIds(ignoredUxIssues);
    return <String, Object?>{
      'uiCapturingEnabled': uiCapturingEnabled,
      'enableTouchRecording': enableTouchRecording,
      'memoryLeakCodePackages': memoryLeakCodePackages.toList(),
      if (ignored.isNotEmpty) 'ignoredUxIssues': ignored,
    };
  }
}

/// Permissions while a screen is active, ANDed with session configuration and every other active screen.
/// Defaults inherit session permissions. These flags cannot enable a feature disabled by startRecording.
///
/// Touches need UI captures: a registered screen with `enableUiCapturesRecording: false` turns touches off too,
/// whatever its `enableTouchRecording`. `enableUiCapturesRecording: false` blocks UI captures in Dart from the
/// registration; Android blocks touch recording once it accepted a registration with either flag `false`. Both `true`
/// restricts nothing. A covered observer route that is not registered and disables UI captures stops UI captures from
/// the frame in which it is drawn, and touches once the Android SDK has applied that block; its own touch
/// flag is not applied then.
///
/// [ignoredUxIssues] adds UX issue types that are not reported while the screen is in front; it only ever adds to
/// what the recording ignores.
final class RetrecScreenRecordingConfiguration {
  const RetrecScreenRecordingConfiguration({
    this.enableTouchRecording = true,
    this.enableUiCapturesRecording = true,
    this.ignoredUxIssues = const <RetrecRecordingUxIssue>[],
  });

  final bool enableTouchRecording;
  final bool enableUiCapturesRecording;

  /// UX issue types that are not reported while this screen is in front; any of the 15 types, or
  /// [RetrecRecordingUxIssue.all]. Defaults to none; duplicates count once. The collection is copied when the screen is
  /// registered, so later changes to it have no effect.
  ///
  /// Only the UX issue reports are suppressed, never what is recorded (capture permissions, requests, custom events
  /// and replays are unaffected). Scopes combine with OR: a type is not reported when the recording
  /// (`RetrecRecordingConfiguration.ignoredUxIssues`), this screen, or the element or request it is about ignores it;
  /// leaving a type out here, or `RetrecIgnoreApiError(false)` on a request, does not re-enable it. The Android SDK
  /// applies this setting to every UX issue; an Android SDK that does not know a type reports it. Dart also applies it
  /// to the issues it detects (`LongSpinner`, `StateLostOnRotation`, `DeadTap`, `DisabledTap` and `RageTap`): it does
  /// not hand them over while this screen is in front, and does not start judging a spinner or a form's rotation on
  /// it. A `RageTap` is also not reported when the screen in front at its taps ignored it.
  final Iterable<RetrecRecordingUxIssue> ignoredUxIssues;

  /// [ignoredUxIssues] is sent only when it is not empty, as a list of event IDs.
  Map<String, Object> toMap() {
    final ignored = retrecUxEventIds(ignoredUxIssues);
    return <String, Object>{
      'enableTouchRecording': enableTouchRecording,
      'enableUiCapturesRecording': enableUiCapturesRecording,
      if (ignored.isNotEmpty) 'ignoredUxIssues': ignored,
    };
  }
}
