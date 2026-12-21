import '../../capture/servicelocator/coryn_capture_service_locator.dart';
import '../../core/servicelocator/coryn_service_locator.dart';
import '../../errors/servicelocator/coryn_errors_service_locator.dart';
import '../../platform/coryn_platform.dart';
import '../../platform/servicelocator/coryn_platform_service_locator.dart';

/// Single SDK bootstrap entry point that resets and wires all slice `*ServiceLocator` modules in dependency order.
abstract final class CorynSdkServiceLocator {
  static void bootstrap(CorynPlatform platform) {
    CorynServiceLocator.reset();
    CorynPlatformServiceLocator.register(platform);
    CorynCaptureServiceLocator.register();
    CorynErrorsServiceLocator.register();
  }
}
