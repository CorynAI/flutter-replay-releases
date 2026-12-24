import '../retrec_ux_issue.dart';

/// Testable in-RAM store counting mounted, enabled `RetrecIgnoreUxIssues` elements per issue type.
final class RetrecUxIgnoreStoreImpl {
  final List<int> _ignoringCounts = List<int>.filled(RetrecUxIssue.values.length, 0);

  bool isIgnoredInTree(RetrecUxIssue issue) => _ignoringCounts[issue.index] > 0;

  void decrementAll(Iterable<RetrecUxIssue> issues) {
    for (final issue in issues) {
      _ignoringCounts[issue.index]--;
    }
  }

  void incrementAll(Iterable<RetrecUxIssue> issues) {
    for (final issue in issues) {
      _ignoringCounts[issue.index]++;
    }
  }

  void reset() => _ignoringCounts.fillRange(0, _ignoringCounts.length, 0);
}
