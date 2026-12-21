import '../coryn_ux_issue.dart';
import 'coryn_ux_ignore_store_impl.dart';

/// Process-scope in-RAM store for active `CorynIgnoreUxIssues` counts.
/// Holds no logic; delegates to [CorynUxIgnoreStoreImpl].
abstract final class CorynUxIgnoreStore {
  static final CorynUxIgnoreStoreImpl _impl = CorynUxIgnoreStoreImpl();

  static bool isIgnoredInTree(CorynUxIssue issue) => _impl.isIgnoredInTree(issue);

  static void decrementAll(Iterable<CorynUxIssue> issues) => _impl.decrementAll(issues);

  static void incrementAll(Iterable<CorynUxIssue> issues) => _impl.incrementAll(issues);

  static void reset() => _impl.reset();
}
