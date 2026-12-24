import '../../capture/servicelocator/retrec_capture_service_locator.dart';
import '../../core/servicelocator/retrec_service_locator.dart';
import '../../errors/servicelocator/retrec_errors_service_locator.dart';
import '../../platform/retrec_platform.dart';
import '../../platform/servicelocator/retrec_platform_service_locator.dart';

/// Single SDK bootstrap entry point that resets and wires all slice `*ServiceLocator` modules in dependency order.
abstract final class RetrecSdkServiceLocator {
  static void bootstrap(RetrecPlatform platform) {
    RetrecServiceLocator.reset();
    RetrecPlatformServiceLocator.register(platform);
    RetrecCaptureServiceLocator.register();
    RetrecErrorsServiceLocator.register();
  }
}
