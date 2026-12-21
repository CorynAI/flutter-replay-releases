import '../../ux/coryn_ux_issue.dart';

/// Snapshot emitted when the registered screen stack changes.
final class CorynScreenChangeSnapshot {
  const CorynScreenChangeSnapshot({
    required this.previousScreenName,
    required this.currentScreenName,
    required this.frontIgnoredIssues,
  });

  final String? previousScreenName;
  final String? currentScreenName;
  final Iterable<CorynRecordingUxIssue> frontIgnoredIssues;
}
