import '../../core/servicelocator/coryn_service_locator.dart';
import '../../platform/coryn_platform.dart';
import '../service/coryn_sdk_failure_service.dart';

/// Registers the errors slice's services in [CorynServiceLocator] (mirroring Android's per-slice `*ServiceLocator`
/// pattern).
abstract final class CorynErrorsServiceLocator {
  static void register() {
    CorynServiceLocator.register((scope) {
      scope.single<CorynSdkFailureService>(() {
        final platform = CorynServiceLocator.get<CorynPlatform>();
        return CorynSdkFailureService(
          CorynServiceLocator.get<CorynFailureTransport>(),
          isSupported: () => platform.isSupported,
        );
      });
    });
  }
}
