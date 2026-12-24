/// A UX issue type that the SDK reports about one element on the screen, and that an app can ignore for a widget
/// subtree with `RetrecIgnoreUxIssues`. Mirrors the Android `RetrecUxIssue`.
///
/// To ignore `ExcessiveApiCalls` on a specific network request, attach [RetrecIgnoreExcessiveApiCalls]
/// (for Dio via `options.extra[retrecIgnoreExcessiveApiCallsKey] = const RetrecIgnoreExcessiveApiCalls(true)` or
/// `options.retrecIgnoreExcessiveApiCalls()`, for `package:http` via `request.retrecIgnoreExcessiveApiCalls()` or
/// the `ignoreExcessiveApiCalls` predicate on `RetrecDioInterceptor` / `RetrecHttpClient`). `ApiError` is ignored per
/// request the same way with [RetrecIgnoreApiError] (`retrecIgnoreApiErrorKey`, `retrecIgnoreApiError()` or the
/// `ignoreApiError` predicate), or with `RetrecApiRequest.ignoreApiErrorEvent` on a request reported by hand.
///
/// Any UX issue type, these included, can also be ignored with [RetrecRecordingUxIssue]: while a screen is in front
/// (`ignoredUxIssues` of `Retrec.registerScreen`, `RetrecScreen` or the `RetrecScreenRecordingConfiguration` of a
/// `RetrecNavigatorObserver`), or for the whole recording (`RetrecRecordingConfiguration.ignoredUxIssues`).
///
/// Scopes combine with OR: a UX issue type ignored for the recording or for a screen in front is ignored there, and no
/// narrower element or request setting (for example `RetrecIgnoreApiError(false)`) re-enables it.
enum RetrecUxIssue {
  /// `LongSpinner` for a progress indicator inside the marked subtree.
  longSpinner,

  /// `DeadTap` for a tap that lands inside the marked subtree. A tap whose `DeadTap` is ignored is also never part of
  /// a `RageTap`.
  deadTap,

  /// `RageTap` for a run of taps of which at least one lands inside the marked subtree. None of the taps of such a run
  /// is reported on its own (no `DeadTap` or `DisabledTap` comes from them), nor do they form a shorter run.
  rageTap,

  /// `DisabledTap` for a tap that lands on a disabled control inside the marked subtree. A tap whose `DisabledTap` is
  /// ignored is also never part of a `RageTap`.
  disabledTap,

  /// `StateLostOnRotation` for an editable text field inside the marked subtree.
  stateLostOnRotation;

  /// Every element-level UX issue type.
  static const Set<RetrecUxIssue> all = <RetrecUxIssue>{
    longSpinner,
    deadTap,
    rageTap,
    disabledTap,
    stateLostOnRotation,
  };
}

/// A UX issue type that an app can ignore for a whole recording (`RetrecRecordingConfiguration.ignoredUxIssues`) or
/// while a screen is in front (`ignoredUxIssues` of `Retrec.registerScreen`, `RetrecScreen` or
/// `RetrecScreenRecordingConfiguration`). Both scopes accept every type.
///
/// Ignoring suppresses only the UX issue report of that type, never what is recorded: requests, touches, UI captures,
/// states, custom events and privacy controls are recorded and applied as before, and app events added with
/// `Retrec.addEvent` are never filtered. Scopes combine with OR: a type is not reported when the recording ignores it,
/// or a screen in front ignores it, or the element or request it is about ignores it ([RetrecUxIssue],
/// [RetrecIgnoreApiError], [RetrecIgnoreExcessiveApiCalls]). No narrower setting re-enables a type that a wider one
/// ignores.
///
/// The screen in front is the latest registered dialog, else the latest screen. The Android SDK applies both scopes to
/// every UX issue; older Android SDK versions may ignore this opt-out and still report the type. Dart also applies the
/// screen scope to the issues it detects (`LongSpinner`, `StateLostOnRotation`, `DeadTap`, `DisabledTap` and
/// `RageTap`) before handing them over; the recording scope is applied by the Android SDK alone.
enum RetrecRecordingUxIssue {
  /// `RageTap`.
  rageTap,

  /// `DeadTap`.
  deadTap,

  /// `ApiError`.
  apiError,

  /// `LongSpinner`.
  longSpinner,

  /// `DisabledTap`.
  disabledTap,

  /// `BackPressThrash`.
  backPressThrash,

  /// `StateLostOnRotation`.
  stateLostOnRotation,

  /// `SlowColdStart`.
  slowColdStart,

  /// `RepeatedColdStart`.
  repeatedColdStart,

  /// `ExcessiveApiCalls`.
  excessiveApiCalls,

  /// `BackendLatency`.
  backendLatency,

  /// `CpuSpike`.
  cpuSpike,

  /// `CpuSpikeOnScreenLaunch`.
  cpuSpikeOnScreenLaunch,

  /// `HeapSpike`.
  heapSpike,

  /// `HeapSpikeOnScreenLaunch`.
  heapSpikeOnScreenLaunch;

  /// Every UX issue type, in declaration order. Kept a const set, so it lists the values by hand; tests keep it equal
  /// to [values].
  static const Set<RetrecRecordingUxIssue> all = <RetrecRecordingUxIssue>{
    rageTap,
    deadTap,
    apiError,
    longSpinner,
    disabledTap,
    backPressThrash,
    stateLostOnRotation,
    slowColdStart,
    repeatedColdStart,
    excessiveApiCalls,
    backendLatency,
    cpuSpike,
    cpuSpikeOnScreenLaunch,
    heapSpike,
    heapSpikeOnScreenLaunch,
  };
}

/// ID of the UX event of [issue], as the native SDK reports it and as `ignoredUxIssues` sends it. A stable wire value,
/// kept apart from the Dart names; the switch is exhaustive, so a new type cannot be added without its ID. Not exported.
String retrecUxEventId(RetrecRecordingUxIssue issue) => switch (issue) {
  RetrecRecordingUxIssue.rageTap => 'RageTap',
  RetrecRecordingUxIssue.deadTap => 'DeadTap',
  RetrecRecordingUxIssue.apiError => 'ApiError',
  RetrecRecordingUxIssue.longSpinner => 'LongSpinner',
  RetrecRecordingUxIssue.disabledTap => 'DisabledTap',
  RetrecRecordingUxIssue.backPressThrash => 'BackPressThrash',
  RetrecRecordingUxIssue.stateLostOnRotation => 'StateLostOnRotation',
  RetrecRecordingUxIssue.slowColdStart => 'SlowColdStart',
  RetrecRecordingUxIssue.repeatedColdStart => 'RepeatedColdStart',
  RetrecRecordingUxIssue.excessiveApiCalls => 'ExcessiveApiCalls',
  RetrecRecordingUxIssue.backendLatency => 'BackendLatency',
  RetrecRecordingUxIssue.cpuSpike => 'CpuSpike',
  RetrecRecordingUxIssue.cpuSpikeOnScreenLaunch => 'CpuSpikeOnScreenLaunch',
  RetrecRecordingUxIssue.heapSpike => 'HeapSpike',
  RetrecRecordingUxIssue.heapSpikeOnScreenLaunch => 'HeapSpikeOnScreenLaunch',
};

/// Event IDs of [issues] in declaration order, each once; empty for none. The single mapping for both the recording
/// and the screen scope. Not exported.
List<String> retrecUxEventIds(Iterable<RetrecRecordingUxIssue> issues) {
  final ignored = issues.toSet();
  return <String>[
    for (final issue in RetrecRecordingUxIssue.values)
      if (ignored.contains(issue)) retrecUxEventId(issue),
  ];
}

/// Controls whether a specific network request is excluded from `ExcessiveApiCalls` UX issue detection. On Android,
/// the comparable setting is `RetrecNetworkUxDetectorConfig` for `RetrecApiUxIssue.EXCESSIVE_API_CALLS`.
///
/// Pass `true` (the default) to exclude the request from `ExcessiveApiCalls` detection, or `false` to keep it
/// included (for example, to override an interceptor-level predicate on a specific request). `false` cannot re-enable
/// `ExcessiveApiCalls` when the recording or a screen in front ignores it ([RetrecRecordingUxIssue.excessiveApiCalls]).
final class RetrecIgnoreExcessiveApiCalls {
  const RetrecIgnoreExcessiveApiCalls([this.ignore = true]);

  /// Whether `ExcessiveApiCalls` detection is ignored for this request.
  final bool ignore;

  @override
  bool operator ==(Object other) => other is RetrecIgnoreExcessiveApiCalls && other.ignore == ignore;

  @override
  int get hashCode => ignore.hashCode;

  @override
  String toString() => 'RetrecIgnoreExcessiveApiCalls(ignore: $ignore)';
}

/// Controls whether a specific network request is excluded from `ApiError` UX issue detection.
///
/// Pass `true` (the default) to exclude the request, or `false` to keep it included (for example, to override an
/// interceptor-level predicate on a specific request). The request is still recorded; the integrations send the
/// resolved flag as `RetrecApiRequest.ignoreApiErrorEvent`; older Android SDK versions may ignore this opt-out and still
/// report `ApiError`. `false` cannot re-enable `ApiError` when the recording
/// or a screen in front ignores it ([RetrecRecordingUxIssue.apiError]).
final class RetrecIgnoreApiError {
  const RetrecIgnoreApiError([this.ignore = true]);

  /// Whether `ApiError` detection is ignored for this request.
  final bool ignore;

  @override
  bool operator ==(Object other) => other is RetrecIgnoreApiError && other.ignore == ignore;

  @override
  int get hashCode => ignore.hashCode;

  @override
  String toString() => 'RetrecIgnoreApiError(ignore: $ignore)';
}
