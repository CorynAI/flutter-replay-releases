import 'package:flutter/widgets.dart';

import '../../../core/uitree/retrec_overlay_theater_utils.dart';
import '../../retrec_ignore_ux_issues.dart';
import '../../retrec_ux_issue.dart';

/// For one press, the elements showing the content of an `OverlayPortal` that its hit-test paths reach. The widgets
/// holding the portal are off that content's render path, so neither a walk pruned to the path reaches the content
/// through them nor does the render path apply their [RetrecIgnoreUxIssues]. They are the content's element ancestors.
///
/// Each content is searched for at most once per press, below the Overlay entry holding its portal, and the searches
/// of every inspection share [maxTreeNodes] elements. A policy ignoring a tap issue is searched after
/// the rest, so a content outside it is found without walking it. A content not found, as when the budget ends, is not
/// entered, so the walks judge it as they would without this lookup, and leaves its owners unknown.
final class RetrecUxPortalContent {
  RetrecUxPortalContent({required this.maxTreeNodes}) : _budget = maxTreeNodes;

  static const Set<RetrecUxIssue> tapIssues = <RetrecUxIssue>{
    RetrecUxIssue.deadTap,
    RetrecUxIssue.disabledTap,
    RetrecUxIssue.rageTap,
  };

  final int maxTreeNodes;

  /// The element showing each content searched for, `null` if not found.
  final Map<RenderObject, Element?> _found = Map<RenderObject, Element?>.identity();
  int _budget;

  /// The open tap issues, those a mounted [RetrecIgnoreUxIssues] ignores and [applied] lacks, that the policies holding
  /// the portals showing [portals] ignore. A content no inspection searched for is reached along [hitPath] from [root].
  /// A content not found leaves the press ambiguous: every open issue then applies, so uncertainty never overrides an
  /// opt-out.
  Set<RetrecUxIssue> ownersIgnored(
    Element root,
    Set<RenderObject> portals,
    Set<RenderObject> hitPath,
    Set<RetrecUxIssue> applied,
  ) {
    final open = <RetrecUxIssue>{
      for (final issue in tapIssues)
        if (isUxIssueIgnoredInTree(issue) && !applied.contains(issue)) issue,
    };
    if (open.isEmpty) return open;
    if (!portals.every(_found.containsKey)) {
      var visited = 0;
      void walk(Element element) {
        if (visited >= maxTreeNodes) return;
        final node = element.renderObject;
        if (node == null || !hitPath.contains(node)) return;
        visited++;
        element.visitChildren(walk);
        if (element is RenderObjectElement) visit(element, portals, walk);
      }

      walk(root);
    }
    final added = <RetrecUxIssue>{};
    for (final content in portals) {
      final shown = _found[content];
      if (shown == null) return open;
      // Up to the element of the theater adopting the content, no deeper than the search went to find it.
      final adopterNode = content.parent;
      shown.visitAncestorElements((ancestor) {
        if (ancestor is RenderObjectElement && identical(ancestor.renderObject, adopterNode)) return false;
        final widget = ancestor.widget;
        if (widget is RetrecIgnoreUxIssues) added.addAll(mountedIgnoredUxIssues(ancestor).where(open.contains));
        return true;
      });
      if (added.length == open.length) break;
    }
    return added;
  }

  /// Walks, with [walk], the element showing each content in [portals] that [adopter]'s render object paints and
  /// hit-tests outside its child list.
  void visit(RenderObjectElement adopter, Iterable<RenderObject> portals, void Function(Element) walk) {
    final adopterNode = adopter.renderObject;
    for (final content in portals) {
      if (!identical(content.parent, adopterNode)) continue;
      final shown = _found.containsKey(content) ? _found[content] : (_found[content] = _search(adopter, content));
      if (shown != null) walk(shown);
    }
  }

  /// Searches below the child of [adopter] that holds the portal showing [content]: the Overlay entry its theater lists
  /// last before [content] among the children in its child list. Below every child if it lists none.
  Element? _search(RenderObjectElement adopter, RenderObject content) {
    RenderObject? holder;
    var isListed = false;
    adopter.renderObject.visitChildren((child) {
      if (isListed) return;
      if (identical(child, content)) {
        isListed = true;
      } else if (!RetrecOverlayTheaterUtils.isAdoptedOutsideChildList(child)) {
        holder = child;
      }
    });
    if (!isListed) holder = null;

    final stack = <Element>[];
    if (holder == null) {
      _push(stack, adopter);
    } else {
      adopter.visitChildren((child) {
        if (identical(child.renderObject, holder)) stack.add(child);
      });
    }
    List<Element>? deferred;
    while (_budget > 0) {
      if (stack.isEmpty) {
        if (deferred == null || deferred.isEmpty) return null;
        _push(stack, deferred.removeLast());
        continue;
      }
      final element = stack.removeLast();
      _budget--;
      if (element is RenderObjectElement && identical(element.renderObject, content)) return element;
      final widget = element.widget;
      if (widget is RetrecIgnoreUxIssues && mountedIgnoredUxIssues(element).any(tapIssues.contains)) {
        (deferred ??= <Element>[]).add(element);
      } else {
        _push(stack, element);
      }
    }
    return null;
  }

  /// Pushes [element]'s children in order, to be taken last first: an OverlayPortal lists the content it shows after
  /// the child it holds in place. Each take spends the budget, so only the last children and the top of [stack] that
  /// it can still take are kept, and a wide element retains no more than that.
  void _push(List<Element> stack, Element element) {
    var skip = -_budget;
    element.visitChildren((_) => skip++);
    element.visitChildren((child) {
      if (skip-- <= 0) stack.add(child);
    });
    if (stack.length > _budget) stack.removeRange(0, stack.length - _budget);
  }
}
