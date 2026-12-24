import '../../configuration.dart';
import '../model/retrec_screen_change_snapshot.dart';
import '../retrec_screen_registration.dart';
import 'retrec_screen_store_impl.dart';

/// Process-scope in-RAM store for registered screens and recording policies.
///
/// Holds no logic; delegates directly to [RetrecScreenStoreImpl].
abstract final class RetrecScreenStore {
  static final RetrecScreenStoreImpl _impl = RetrecScreenStoreImpl();

  static bool get allowVisuals => _impl.allowVisuals;

  static int get screenRecordingPolicyCount => _impl.screenRecordingPolicyCount;

  static String? get activeScreenName => _impl.activeScreenName;

  static bool isFrontEventIgnored(String eventId) => _impl.isFrontEventIgnored(eventId);

  static bool addPolicy(Object owner, RetrecScreenRecordingConfiguration policy) => _impl.addPolicy(owner, policy);

  static bool removePolicy(Object owner) => _impl.removePolicy(owner);

  static ({bool visualsChanged, RetrecScreenChangeSnapshot snapshot}) addScreen(
    RetrecScreenRegistrationImpl registration,
  ) => _impl.addScreen(registration);

  static RetrecScreenChangeSnapshot? raiseScreen(RetrecScreenRegistrationImpl registration) =>
      _impl.raiseScreen(registration);

  static RetrecScreenChangeSnapshot? removeScreen(RetrecScreenRegistrationImpl registration) =>
      _impl.removeScreen(registration);

  static List<RetrecScreenRegistrationImpl> screensAbove(RetrecScreenRegistrationImpl registration) =>
      _impl.screensAbove(registration);

  static List<RetrecScreenRegistrationImpl> registeredIn(Set<RetrecScreenRegistrationImpl> screens) =>
      _impl.registeredIn(screens);

  static void reset() => _impl.reset();
}
