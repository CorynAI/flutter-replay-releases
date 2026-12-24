import 'package:flutter/rendering.dart';

/// Read-only privacy boundary contract exposed to slices outside `capture/` (such as `ux/`), avoiding direct
/// cross-slice imports into `capture/` internals.
abstract interface class RetrecPrivacyBoundaryQuery {
  int get maskRevision;

  bool get hasActiveHide;

  bool isHiddenBoundary(RenderObject node);
}
