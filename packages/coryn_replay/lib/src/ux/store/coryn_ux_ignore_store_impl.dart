import '../coryn_ux_issue.dart';

/// Testable in-RAM store counting mounted, enabled `CorynIgnoreUxIssues` elements per issue type.
final class CorynUxIgnoreStoreImpl {
  final List<int> _ignoringCounts = List<int>.filled(CorynUxIssue.values.length, 0);

  bool isIgnoredInTree(CorynUxIssue issue) => _ignoringCounts[issue.index] > 0;

  void decrementAll(Iterable<CorynUxIssue> issues) {
    for (final issue in issues) {
      _ignoringCounts[issue.index]--;
    }
  }

  void incrementAll(Iterable<CorynUxIssue> issues) {
    for (final issue in issues) {
      _ignoringCounts[issue.index]++;
    }
  }

  void reset() => _ignoringCounts.fillRange(0, _ignoringCounts.length, 0);
}
