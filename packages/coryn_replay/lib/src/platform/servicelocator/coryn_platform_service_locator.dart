import '../../core/servicelocator/coryn_service_locator.dart';
import '../coryn_platform.dart';

/// Registers the active [CorynPlatform] and its narrow per-slice transport ports in [CorynServiceLocator].
abstract final class CorynPlatformServiceLocator {
  static void register(CorynPlatform platform) {
    CorynServiceLocator.register((scope) {
      scope
        ..singleValue<CorynPlatform>(platform)
        ..singleValue<CorynSessionTransport>(platform)
        ..singleValue<CorynScreenTransport>(platform)
        ..singleValue<CorynStateTransport>(platform)
        ..singleValue<CorynCaptureTransport>(platform)
        ..singleValue<CorynNetworkTransport>(platform)
        ..singleValue<CorynUxTransport>(platform)
        ..singleValue<CorynFailureTransport>(platform);
    });
  }
}
