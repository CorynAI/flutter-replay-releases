import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'coryn_ux_issue.dart';
import 'store/coryn_ux_ignore_store.dart';

/// Marks [child] and everything inside it to ignore the specified element-level [issues] from Coryn UX issue
/// detection. Mirrors `Coryn.addIgnoredUxIssues` / `Modifier.corynAddIgnoredUxIssues` on Android.
///
/// Everything inside includes the content an `OverlayPortal` in [child] shows in an Overlay. If a tap on such content
/// cannot be traced to the widgets holding its portal within a bounded search, it is treated as ignored for each tap
/// issue type that any mounted, enabled [CorynIgnoreUxIssues] ignores, so an opt-out is never overridden.
///
/// Ignoring does not hide anything from UI captures or stop touch recording. Nested [CorynIgnoreUxIssues] widgets
/// combine by union: an inner widget cannot re-enable a UX issue type that an ancestor ignores.
///
/// Where `Coryn.isSupported` is false this widget renders [child] unchanged.
class CorynIgnoreUxIssues extends SingleChildRenderObjectWidget {
  const CorynIgnoreUxIssues({super.key, required this.issues, this.enabled = true, required Widget super.child});

  @override
  SingleChildRenderObjectElement createElement() => _CorynIgnoreUxIssuesElement(this);

  /// The UX issue types to ignore for [child] and its descendants. Use [CorynUxIssue.all] to ignore every element-level
  /// UX issue type.
  final Set<CorynUxIssue> issues;

  /// Whether ignoring is active. Defaults to `true`.
  final bool enabled;

  @override
  RenderCorynIgnoreUxIssues createRenderObject(BuildContext context) {
    return RenderCorynIgnoreUxIssues(issues: Set<CorynUxIssue>.unmodifiable(issues), enabled: enabled);
  }

  @override
  void updateRenderObject(BuildContext context, RenderCorynIgnoreUxIssues renderObject) {
    renderObject
      ..issues = Set<CorynUxIssue>.unmodifiable(issues)
      ..enabled = enabled;
  }
}

/// Render object of [CorynIgnoreUxIssues]. Carries the ignored UX issue set without introducing a repaint boundary.
class RenderCorynIgnoreUxIssues extends RenderProxyBox {
  RenderCorynIgnoreUxIssues({required this.issues, required this.enabled});

  Set<CorynUxIssue> issues;
  bool enabled;
}

/// Whether a mounted, enabled [CorynIgnoreUxIssues] ignores [issue] anywhere. An `OverlayPortal` paints and hit-tests
/// the content it shows in an Overlay, outside the render subtree of the widgets holding the portal, so tap inspection
/// only searches for those widgets while one ignores a tap issue, and applies this when it cannot find them. O(1).
bool isUxIssueIgnoredInTree(CorynUxIssue issue) => CorynUxIgnoreStore.isIgnoredInTree(issue);

final class _CorynIgnoreUxIssuesElement extends SingleChildRenderObjectElement {
  _CorynIgnoreUxIssuesElement(CorynIgnoreUxIssues super.widget);

  /// The issues this element adds to [CorynUxIgnoreStore], as they were then: a client set changed in place later
  /// cannot unbalance the counts.
  Set<CorynUxIssue> _counted = const <CorynUxIssue>{};

  void _count(CorynIgnoreUxIssues? widget) {
    CorynUxIgnoreStore.decrementAll(_counted);
    _counted = widget != null && widget.enabled ? Set<CorynUxIssue>.of(widget.issues) : const <CorynUxIssue>{};
    CorynUxIgnoreStore.incrementAll(_counted);
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _count(widget as CorynIgnoreUxIssues);
  }

  @override
  void update(CorynIgnoreUxIssues newWidget) {
    super.update(newWidget);
    _count(newWidget);
  }

  @override
  void unmount() {
    _count(null);
    super.unmount();
  }
}

/// Returns the union of all enabled [CorynIgnoreUxIssues] sets on [target] and its ancestors.
Set<CorynUxIssue> ignoredUxIssuesForRenderObject(RenderObject? target) {
  Set<CorynUxIssue>? result;
  RenderObject? current = target;
  while (current != null) {
    if (current is RenderCorynIgnoreUxIssues && current.enabled && current.issues.isNotEmpty) {
      result ??= <CorynUxIssue>{};
      result.addAll(current.issues);
    }
    current = current.parent;
  }
  return result ?? const <CorynUxIssue>{};
}

/// Returns the union of all enabled [CorynIgnoreUxIssues] sets on [element] and its ancestors.
Set<CorynUxIssue> ignoredUxIssuesForElement(Element element) {
  final renderObject = element.renderObject;
  if (renderObject != null) return ignoredUxIssuesForRenderObject(renderObject);
  Set<CorynUxIssue>? result;
  element.visitAncestorElements((Element ancestor) {
    final widget = ancestor.widget;
    if (widget is CorynIgnoreUxIssues && widget.enabled && widget.issues.isNotEmpty) {
      result ??= <CorynUxIssue>{};
      result!.addAll(widget.issues);
    }
    return true;
  });
  return result ?? const <CorynUxIssue>{};
}
