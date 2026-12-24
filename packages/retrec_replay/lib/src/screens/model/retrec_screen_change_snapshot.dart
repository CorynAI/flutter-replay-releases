import '../../ux/retrec_ux_issue.dart';

/// Snapshot emitted when the registered screen stack changes.
final class RetrecScreenChangeSnapshot {
  const RetrecScreenChangeSnapshot({
    required this.previousScreenName,
    required this.currentScreenName,
    required this.frontIgnoredIssues,
  });

  final String? previousScreenName;
  final String? currentScreenName;
  final Iterable<RetrecRecordingUxIssue> frontIgnoredIssues;
}
