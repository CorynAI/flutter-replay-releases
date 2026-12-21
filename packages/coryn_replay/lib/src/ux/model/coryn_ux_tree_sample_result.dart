import '../coryn_ux_rotation_state_tracker.dart';

/// Result of one budget-bounded UX element-tree sample walk.
final class CorynUxTreeSampleResult {
  const CorynUxTreeSampleResult({
    required this.maskRevisionChanged,
    required this.spinners,
    required this.ignoredSpinners,
    required this.fields,
  });

  final bool maskRevisionChanged;
  final List<Object> spinners;
  final Set<Object> ignoredSpinners;
  final List<CorynUxFieldState> fields;
}
