import '../../configuration.dart';
import '../../ux/retrec_ux_issue.dart';
import '../model/retrec_screen_change_snapshot.dart';
import '../retrec_screen_registration.dart';

/// Testable in-RAM store for registered screens, screen recording policies, and front-screen UX ignore cache.
final class RetrecScreenStoreImpl {
  /// Recording policies of screens whose UI capture block still holds: registered screens, unregistered ones whose
  /// native calls are still pending, and unregistered ones native may still hold after a failed call. Combined with
  /// AND.
  final Map<Object, RetrecScreenRecordingConfiguration> _screenPolicies =
      <Object, RetrecScreenRecordingConfiguration>{};

  /// Registered screens in native's order (newest last), for restoring order when a screen is shown again or updated.
  final Set<RetrecScreenRegistrationImpl> _screens = <RetrecScreenRegistrationImpl>{};

  /// UX issue event IDs ignored by the front-most registered screen (dialogs before pages, matching native).
  Set<String> _frontIgnoredEventIds = const <String>{};

  /// Whether every active screen recording policy allows UI captures.
  bool get allowVisuals => _screenPolicies.values.every((policy) => policy.enableUiCapturesRecording);

  /// Active screen recording policies, for tests.
  int get screenRecordingPolicyCount => _screenPolicies.length;

  /// Name of the newest registered screen, or `null` when none is registered.
  String? get activeScreenName => _screens.isEmpty ? null : _screens.last.name;

  bool isFrontEventIgnored(String eventId) => _frontIgnoredEventIds.contains(eventId);

  /// Updates [policy] for [owner] and returns whether [allowVisuals] changed.
  bool addPolicy(Object owner, RetrecScreenRecordingConfiguration policy) {
    final wasAllowed = allowVisuals;
    _screenPolicies[owner] = policy;
    return allowVisuals != wasAllowed;
  }

  /// Removes [owner]'s policy and returns whether [allowVisuals] changed.
  bool removePolicy(Object owner) {
    final wasAllowed = allowVisuals;
    _screenPolicies.remove(owner);
    return allowVisuals != wasAllowed;
  }

  ({bool visualsChanged, RetrecScreenChangeSnapshot snapshot}) addScreen(RetrecScreenRegistrationImpl registration) {
    final previous = activeScreenName;
    _screens.add(registration);
    final visualsChanged = addPolicy(registration, registration.recordingConfiguration);
    return (visualsChanged: visualsChanged, snapshot: _recomputeFront(previous));
  }

  RetrecScreenChangeSnapshot? raiseScreen(RetrecScreenRegistrationImpl registration) {
    final previous = activeScreenName;
    if (!_screens.remove(registration)) return null;
    _screens.add(registration);
    return _recomputeFront(previous);
  }

  RetrecScreenChangeSnapshot? removeScreen(RetrecScreenRegistrationImpl registration) {
    final previous = activeScreenName;
    if (!_screens.remove(registration)) return null;
    return _recomputeFront(previous);
  }

  /// The screens registered after [registration], in order.
  List<RetrecScreenRegistrationImpl> screensAbove(RetrecScreenRegistrationImpl registration) =>
      _screens.skipWhile((screen) => !identical(screen, registration)).skip(1).toList();

  /// The members of [screens] still registered, in order.
  List<RetrecScreenRegistrationImpl> registeredIn(Set<RetrecScreenRegistrationImpl> screens) =>
      _screens.where(screens.contains).toList();

  void reset() {
    _screenPolicies.clear();
    _screens.clear();
    _frontIgnoredEventIds = const <String>{};
  }

  RetrecScreenChangeSnapshot _recomputeFront(String? previous) {
    final front = _screens.isEmpty
        ? null
        : _screens.lastWhere((screen) => screen.isDialog, orElse: () => _screens.last);
    final frontIgnored = front?.recordingConfiguration.ignoredUxIssues ?? const <RetrecRecordingUxIssue>{};
    _frontIgnoredEventIds = frontIgnored.isEmpty ? const <String>{} : frontIgnored.map(retrecUxEventId).toSet();
    return RetrecScreenChangeSnapshot(
      previousScreenName: previous,
      currentScreenName: activeScreenName,
      frontIgnoredIssues: frontIgnored,
    );
  }
}
