import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'retrec_ux_issue.dart';
import 'store/retrec_ux_ignore_store.dart';

/// Marks [child] and everything inside it to ignore the specified element-level [issues] from Retrec UX issue
/// detection. Mirrors `Retrec.addIgnoredUxIssues` / `Modifier.retrecAddIgnoredUxIssues` on Android.
///
/// Everything inside includes the content an `OverlayPortal` in [child] shows in an Overlay. If a tap on such content
/// cannot be traced to the widgets holding its portal within a bounded search, it is treated as ignored for each tap
/// issue type that any mounted, enabled [RetrecIgnoreUxIssues] ignores, so an opt-out is never overridden.
///
/// Ignoring does not hide anything from UI captures or stop touch recording. Nested [RetrecIgnoreUxIssues] widgets
/// combine by union: an inner widget cannot re-enable a UX issue type that an ancestor ignores.
///
/// Where `Retrec.isSupported` is false this widget renders [child] unchanged.
class RetrecIgnoreUxIssues extends SingleChildRenderObjectWidget {
  const RetrecIgnoreUxIssues({super.key, required this.issues, this.enabled = true, required Widget super.child});

  @override
  SingleChildRenderObjectElement createElement() => _RetrecIgnoreUxIssuesElement(this);

  /// The UX issue types to ignore for [child] and its descendants. Use [RetrecUxIssue.all] to ignore every element-level
  /// UX issue type.
  ///
  /// A copy is taken when Flutter mounts or updates this widget, before [child] builds. Changing the set in place
  /// applies only once Flutter updates this widget with a widget built with it; until then the last copy applies.
  final Set<RetrecUxIssue> issues;

  /// Whether ignoring is active. Defaults to `true`.
  final bool enabled;

  @override
  RenderRetrecIgnoreUxIssues createRenderObject(BuildContext context) {
    return RenderRetrecIgnoreUxIssues(issues: Set<RetrecUxIssue>.unmodifiable(issues), enabled: enabled);
  }

  @override
  void updateRenderObject(BuildContext context, RenderRetrecIgnoreUxIssues renderObject) {
    renderObject
      ..issues = Set<RetrecUxIssue>.unmodifiable(issues)
      ..enabled = enabled;
  }
}

/// Render object of [RetrecIgnoreUxIssues]. Carries the ignored UX issue set without introducing a repaint boundary.
class RenderRetrecIgnoreUxIssues extends RenderProxyBox {
  RenderRetrecIgnoreUxIssues({required this.issues, required this.enabled});

  Set<RetrecUxIssue> issues;
  bool enabled;
}

/// Whether a mounted, enabled [RetrecIgnoreUxIssues] ignores [issue] anywhere. An `OverlayPortal` paints and hit-tests
/// the content it shows in an Overlay, outside the render subtree of the widgets holding the portal, so tap inspection
/// only searches for those widgets while one ignores a tap issue, and applies this when it cannot find them. O(1).
bool isUxIssueIgnoredInTree(RetrecUxIssue issue) => RetrecUxIgnoreStore.isIgnoredInTree(issue);

/// The issues the mounted [RetrecIgnoreUxIssues] of [element] ignores, empty while disabled: the snapshot its render
/// object holds, which the render path reads and the counts match. A client set changed in place applies once Flutter
/// updates [element] with a widget built with it, never before.
Set<RetrecUxIssue> mountedIgnoredUxIssues(Element element) {
  final node = element is RenderObjectElement ? element.renderObject : null;
  return node is RenderRetrecIgnoreUxIssues && node.enabled ? node.issues : const <RetrecUxIssue>{};
}

final class _RetrecIgnoreUxIssuesElement extends SingleChildRenderObjectElement {
  _RetrecIgnoreUxIssuesElement(RetrecIgnoreUxIssues super.widget);

  /// The immutable snapshot this element adds to [RetrecUxIgnoreStore]: the one its render object holds, taken before
  /// the child builds, so the counts match the render path and a client set changed in place cannot unbalance them.
  Set<RetrecUxIssue> _counted = const <RetrecUxIssue>{};

  void _count(Set<RetrecUxIssue> issues) {
    RetrecUxIgnoreStore.decrementAll(_counted);
    _counted = issues;
    RetrecUxIgnoreStore.incrementAll(_counted);
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _count(mountedIgnoredUxIssues(this));
  }

  @override
  void update(RetrecIgnoreUxIssues newWidget) {
    super.update(newWidget);
    _count(mountedIgnoredUxIssues(this));
  }

  @override
  void unmount() {
    _count(const <RetrecUxIssue>{});
    super.unmount();
  }
}

/// Returns the union of all enabled [RetrecIgnoreUxIssues] sets on [target] and its ancestors.
Set<RetrecUxIssue> ignoredUxIssuesForRenderObject(RenderObject? target) {
  Set<RetrecUxIssue>? result;
  RenderObject? current = target;
  while (current != null) {
    if (current is RenderRetrecIgnoreUxIssues && current.enabled && current.issues.isNotEmpty) {
      result ??= <RetrecUxIssue>{};
      result.addAll(current.issues);
    }
    current = current.parent;
  }
  return result ?? const <RetrecUxIssue>{};
}

/// Returns the union of all enabled [RetrecIgnoreUxIssues] sets on [element] and its ancestors.
Set<RetrecUxIssue> ignoredUxIssuesForElement(Element element) {
  final renderObject = element.renderObject;
  if (renderObject != null) return ignoredUxIssuesForRenderObject(renderObject);
  Set<RetrecUxIssue>? result;
  element.visitAncestorElements((Element ancestor) {
    final issues = ancestor.widget is RetrecIgnoreUxIssues ? mountedIgnoredUxIssues(ancestor) : null;
    if (issues != null && issues.isNotEmpty) {
      result ??= <RetrecUxIssue>{};
      result!.addAll(issues);
    }
    return true;
  });
  return result ?? const <RetrecUxIssue>{};
}
