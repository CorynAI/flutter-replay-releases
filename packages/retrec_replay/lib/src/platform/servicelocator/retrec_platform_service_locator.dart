import '../../core/servicelocator/retrec_service_locator.dart';
import '../retrec_platform.dart';

/// Registers the active [RetrecPlatform] and its narrow per-slice transport ports in [RetrecServiceLocator].
abstract final class RetrecPlatformServiceLocator {
  static void register(RetrecPlatform platform) {
    RetrecServiceLocator.register((scope) {
      scope
        ..singleValue<RetrecPlatform>(platform)
        ..singleValue<RetrecSessionTransport>(platform)
        ..singleValue<RetrecScreenTransport>(platform)
        ..singleValue<RetrecStateTransport>(platform)
        ..singleValue<RetrecCaptureTransport>(platform)
        ..singleValue<RetrecNetworkTransport>(platform)
        ..singleValue<RetrecUxTransport>(platform)
        ..singleValue<RetrecFailureTransport>(platform);
    });
  }
}
