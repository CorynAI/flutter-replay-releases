import '../../core/servicelocator/retrec_service_locator.dart';
import '../../platform/retrec_platform.dart';
import '../service/retrec_sdk_failure_service.dart';

/// Registers the errors slice's services in [RetrecServiceLocator] (mirroring Android's per-slice `*ServiceLocator`
/// pattern).
abstract final class RetrecErrorsServiceLocator {
  static void register() {
    RetrecServiceLocator.register((scope) {
      scope.single<RetrecSdkFailureService>(() {
        final platform = RetrecServiceLocator.get<RetrecPlatform>();
        return RetrecSdkFailureService(
          RetrecServiceLocator.get<RetrecFailureTransport>(),
          isSupported: () => platform.isSupported,
        );
      });
    });
  }
}
