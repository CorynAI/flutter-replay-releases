import '../retrec_ux_issue.dart';
import 'retrec_ux_ignore_store_impl.dart';

/// Process-scope in-RAM store for active `RetrecIgnoreUxIssues` counts.
/// Holds no logic; delegates to [RetrecUxIgnoreStoreImpl].
abstract final class RetrecUxIgnoreStore {
  static final RetrecUxIgnoreStoreImpl _impl = RetrecUxIgnoreStoreImpl();

  static bool isIgnoredInTree(RetrecUxIssue issue) => _impl.isIgnoredInTree(issue);

  static void decrementAll(Iterable<RetrecUxIssue> issues) => _impl.decrementAll(issues);

  static void incrementAll(Iterable<RetrecUxIssue> issues) => _impl.incrementAll(issues);

  static void reset() => _impl.reset();
}
