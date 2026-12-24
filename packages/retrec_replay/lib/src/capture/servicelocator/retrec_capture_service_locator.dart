import '../../core/servicelocator/retrec_service_locator.dart';
import '../../core/uitree/retrec_privacy_boundary_query.dart';
import '../service/privacy/retrec_hide_privacy_boundary_query.dart';

/// Registers the capture slice's cross-slice services in [RetrecServiceLocator] (mirroring Android's per-slice
/// `*ServiceLocator` pattern).
abstract final class RetrecCaptureServiceLocator {
  static void register() {
    RetrecServiceLocator.register((scope) {
      scope.singleValue<RetrecPrivacyBoundaryQuery>(const RetrecHidePrivacyBoundaryQuery());
    });
  }
}
