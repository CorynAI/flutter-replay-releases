import '../../configuration.dart';
import '../coryn_screen_registration.dart';
import '../model/coryn_screen_change_snapshot.dart';
import 'coryn_screen_store_impl.dart';

/// Process-scope in-RAM store for registered screens and recording policies.
///
/// Holds no logic; delegates directly to [CorynScreenStoreImpl].
abstract final class CorynScreenStore {
  static final CorynScreenStoreImpl _impl = CorynScreenStoreImpl();

  static bool get allowVisuals => _impl.allowVisuals;

  static int get screenRecordingPolicyCount => _impl.screenRecordingPolicyCount;

  static String? get activeScreenName => _impl.activeScreenName;

  static bool isFrontEventIgnored(String eventId) => _impl.isFrontEventIgnored(eventId);

  static bool addPolicy(Object owner, CorynScreenRecordingConfiguration policy) => _impl.addPolicy(owner, policy);

  static bool removePolicy(Object owner) => _impl.removePolicy(owner);

  static ({bool visualsChanged, CorynScreenChangeSnapshot snapshot}) addScreen(
    CorynScreenRegistrationImpl registration,
  ) => _impl.addScreen(registration);

  static CorynScreenChangeSnapshot? raiseScreen(CorynScreenRegistrationImpl registration) =>
      _impl.raiseScreen(registration);

  static CorynScreenChangeSnapshot? removeScreen(CorynScreenRegistrationImpl registration) =>
      _impl.removeScreen(registration);

  static List<CorynScreenRegistrationImpl> screensAbove(CorynScreenRegistrationImpl registration) =>
      _impl.screensAbove(registration);

  static List<CorynScreenRegistrationImpl> registeredIn(Set<CorynScreenRegistrationImpl> screens) =>
      _impl.registeredIn(screens);

  static void reset() => _impl.reset();
}
