import 'package:flutter/rendering.dart';

import '../../../core/uitree/retrec_privacy_boundary_query.dart';
import '../../retrec_hide.dart';

/// Capture-slice implementation of [RetrecPrivacyBoundaryQuery] backed by `RenderRetrecHide` state.
final class RetrecHidePrivacyBoundaryQuery implements RetrecPrivacyBoundaryQuery {
  const RetrecHidePrivacyBoundaryQuery();

  @override
  int get maskRevision => hideMaskRevision;

  @override
  bool get hasActiveHide => attachedCaptureHides.any((hide) => hide.masksCapture);

  @override
  bool isHiddenBoundary(RenderObject node) => node is RenderRetrecHide && node.masksCapture;
}
