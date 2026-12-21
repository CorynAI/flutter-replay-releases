import '../../configuration.dart';
import '../../ux/coryn_ux_issue.dart';
import '../coryn_screen_registration.dart';
import '../model/coryn_screen_change_snapshot.dart';

/// Testable in-RAM store for registered screens, screen recording policies, and front-screen UX ignore cache.
final class CorynScreenStoreImpl {
  /// Recording policies of screens whose UI capture block still holds: registered screens, unregistered ones whose
  /// native calls are still pending, and unregistered ones native may still hold after a failed call. Combined with
  /// AND.
  final Map<Object, CorynScreenRecordingConfiguration> _screenPolicies = <Object, CorynScreenRecordingConfiguration>{};

  /// Registered screens in native's order (newest last), for restoring order when a screen is shown again or updated.
  final Set<CorynScreenRegistrationImpl> _screens = <CorynScreenRegistrationImpl>{};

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
  bool addPolicy(Object owner, CorynScreenRecordingConfiguration policy) {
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

  ({bool visualsChanged, CorynScreenChangeSnapshot snapshot}) addScreen(CorynScreenRegistrationImpl registration) {
    final previous = activeScreenName;
    _screens.add(registration);
    final visualsChanged = addPolicy(registration, registration.recordingConfiguration);
    return (visualsChanged: visualsChanged, snapshot: _recomputeFront(previous));
  }

  CorynScreenChangeSnapshot? raiseScreen(CorynScreenRegistrationImpl registration) {
    final previous = activeScreenName;
    if (!_screens.remove(registration)) return null;
    _screens.add(registration);
    return _recomputeFront(previous);
  }

  CorynScreenChangeSnapshot? removeScreen(CorynScreenRegistrationImpl registration) {
    final previous = activeScreenName;
    if (!_screens.remove(registration)) return null;
    return _recomputeFront(previous);
  }

  /// The screens registered after [registration], in order.
  List<CorynScreenRegistrationImpl> screensAbove(CorynScreenRegistrationImpl registration) =>
      _screens.skipWhile((screen) => !identical(screen, registration)).skip(1).toList();

  /// The members of [screens] still registered, in order.
  List<CorynScreenRegistrationImpl> registeredIn(Set<CorynScreenRegistrationImpl> screens) =>
      _screens.where(screens.contains).toList();

  void reset() {
    _screenPolicies.clear();
    _screens.clear();
    _frontIgnoredEventIds = const <String>{};
  }

  CorynScreenChangeSnapshot _recomputeFront(String? previous) {
    final front = _screens.isEmpty
        ? null
        : _screens.lastWhere((screen) => screen.isDialog, orElse: () => _screens.last);
    final frontIgnored = front?.recordingConfiguration.ignoredUxIssues ?? const <CorynRecordingUxIssue>{};
    _frontIgnoredEventIds = frontIgnored.isEmpty ? const <String>{} : frontIgnored.map(corynUxEventId).toSet();
    return CorynScreenChangeSnapshot(
      previousScreenName: previous,
      currentScreenName: activeScreenName,
      frontIgnoredIssues: frontIgnored,
    );
  }
}
