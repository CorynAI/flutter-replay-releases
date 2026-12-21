import '../../core/servicelocator/coryn_service_locator.dart';
import '../../core/uitree/coryn_privacy_boundary_query.dart';
import '../service/privacy/coryn_hide_privacy_boundary_query.dart';

/// Registers the capture slice's cross-slice services in [CorynServiceLocator] (mirroring Android's per-slice
/// `*ServiceLocator` pattern).
abstract final class CorynCaptureServiceLocator {
  static void register() {
    CorynServiceLocator.register((scope) {
      scope.singleValue<CorynPrivacyBoundaryQuery>(const CorynHidePrivacyBoundaryQuery());
    });
  }
}
