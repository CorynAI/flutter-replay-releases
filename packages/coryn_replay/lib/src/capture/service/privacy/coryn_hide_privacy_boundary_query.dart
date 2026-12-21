import 'package:flutter/rendering.dart';

import '../../../core/uitree/coryn_privacy_boundary_query.dart';
import '../../coryn_hide.dart';

/// Capture-slice implementation of [CorynPrivacyBoundaryQuery] backed by `RenderCorynHide` state.
final class CorynHidePrivacyBoundaryQuery implements CorynPrivacyBoundaryQuery {
  const CorynHidePrivacyBoundaryQuery();

  @override
  int get maskRevision => hideMaskRevision;

  @override
  bool get hasActiveHide => attachedCaptureHides.any((hide) => hide.masksCapture);

  @override
  bool isHiddenBoundary(RenderObject node) => node is RenderCorynHide && node.masksCapture;
}
