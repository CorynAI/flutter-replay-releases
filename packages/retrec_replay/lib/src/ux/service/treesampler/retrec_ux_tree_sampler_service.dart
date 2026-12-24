import 'package:cupertino_ui/cupertino_ui.dart' as cupertino_ui show CupertinoActivityIndicator;
// Legacy compatibility: the spinners of apps that still use the libraries bundled with Flutter (deprecated in favour of
// `material_ui` and `cupertino_ui`, whose types are distinct) are recognized too.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' as flutter_cupertino show CupertinoActivityIndicator;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter_material show ProgressIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material_ui show ProgressIndicator;

import '../../../core/uitree/retrec_overlay_theater_utils.dart';
import '../../../core/uitree/retrec_privacy_boundary_query.dart';
import '../../model/retrec_ux_tree_sample_result.dart';
import '../../retrec_ignore_ux_issues.dart';
import '../../retrec_ux_issue.dart';
import '../../retrec_ux_rotation_state_tracker.dart';
import '../hitinspector/retrec_ux_hit_inspector_service.dart';

/// Internal service running the budget-bounded UX element-tree walk (spinners + rotation fields).
final class RetrecUxTreeSamplerService {
  const RetrecUxTreeSamplerService({required this.maxTreeNodes});

  final int maxTreeNodes;

  RetrecUxTreeSampleResult walk({
    required Element root,
    required RenderBox? rootRenderBox,
    required RetrecPrivacyBoundaryQuery privacyQuery,
    required bool collectSpinners,
    required bool collectFields,
    required int initialGeneration,
    required int Function() currentGeneration,
  }) {
    final spinners = <Object>[];
    final ignoredSpinners = Set<Object>.identity();
    final fields = <RetrecUxFieldState>[];
    var visited = 0;

    final maskRevision = privacyQuery.maskRevision;
    // The bounded walk cannot rule out a hidden offstage target. Inspect the hide registry
    // at most once per sample with followers, and never during tap hit testing.
    late final hasActiveHide = privacyQuery.hasActiveHide;
    bool hidesField(RenderObject node) =>
        privacyQuery.isHiddenBoundary(node) || (node is RenderFollowerLayer && hasActiveHide);
    // At most once per sample, and only when a spinner or field paints through the root.
    late final isRootHidden =
        RetrecOverlayTheaterUtils.isHiddenAbove(rootRenderBox) ||
        RetrecOverlayTheaterUtils.isCoveredAbove(root, rootRenderBox);
    bool rootHidden() => isRootHidden;

    // Children of nodes that paint nothing in place, with the arguments the walk would have passed them, and the
    // entries nested Overlays cover, with the in-place content of shown portals in them, walked after them.
    final deferred = <_SampleBranch>[];
    final coveredBranches = <_SampleBranch>[];
    // At most once per sample, and only when an Overlay covers an entry.
    late final theaterAboveRoot = RetrecOverlayTheaterUtils.outermostTheaterAbove(root);

    void visit(
      Element element,
      int fieldOrdinal,
      Set<RetrecUxIssue> inheritedIgnored,
      bool hidden, {
      bool isTheater = false,
      RenderObject? outer,
      List<RenderObject> covers = const <RenderObject>[],
    }) {
      if (visited >= maxTreeNodes ||
          maskRevision != privacyQuery.maskRevision ||
          initialGeneration != currentGeneration()) {
        return;
      }
      visited++;
      final widget = element.widget;
      if (widget is Visibility && !widget.visible && widget.maintainSize) return;
      if (widget is SliverVisibility && !widget.visible && widget.maintainSize) return;

      // No pruning on opacity or offstage: a portal below a transparent or offstage owner can paint in a visible
      // Overlay. Each spinner and field is judged on its own render path before it is tracked or read.
      var ignored = inheritedIgnored;
      if (widget is RetrecIgnoreUxIssues) {
        final issues = mountedIgnoredUxIssues(element);
        if (issues.isNotEmpty) ignored = <RetrecUxIssue>{...inheritedIgnored, ...issues};
      }

      // Never read a hidden field's controller or key, including fields displayed through a portal.
      if (element is RenderObjectElement) {
        hidden = hidden || hidesField(element.renderObject);
      }

      if (collectSpinners &&
          _isSpinning(widget) &&
          RetrecOverlayTheaterUtils.isVisiblyPainted(element, rootRenderBox, rootHidden, covers: covers)) {
        spinners.add(element);
        if (ignored.contains(RetrecUxIssue.longSpinner)) {
          ignoredSpinners.add(element);
        }
      } else if (collectFields &&
          !hidden &&
          !ignored.contains(RetrecUxIssue.stateLostOnRotation) &&
          widget is EditableText &&
          !widget.obscureText &&
          RetrecOverlayTheaterUtils.isVisiblyPainted(element, rootRenderBox, rootHidden, covers: covers)) {
        // A clipper, key or earlier controller getter can run app code during this walk.
        if (maskRevision != privacyQuery.maskRevision || initialGeneration != currentGeneration()) return;
        final key = _fieldKey(widget, fieldOrdinal);
        if (maskRevision == privacyQuery.maskRevision && initialGeneration == currentGeneration()) {
          fields.add(
            RetrecUxFieldState(key: key, length: widget.controller.text.length, isRotationStateIgnored: false),
          );
        }
      }

      var childIndex = 0;
      // A lazy sliver holds only the children near the viewport, so their position among them changes with the scroll
      // offset. Their slot is the item index, which does not.
      final isLazySliver = widget is SliverMultiBoxAdaptorWidget;
      final ro = element is MultiChildRenderObjectElement ? element.renderObject : null;
      final isIndexedStack = ro is RenderIndexedStack;
      final selectedStackIndex = isIndexedStack ? ro.index : null;
      // Covered entries keep their indices, so the field keys of the drawn ones, and of what a portal in a covered one
      // shows, do not change when an entry is covered.
      final drawnEntries = isTheater ? RetrecOverlayTheaterUtils.onstageEntries(element) : null;
      final coveredEntries = isTheater ? <({Element element, int ordinal})>[] : null;
      final isOverlay = widget is Overlay;
      final childOuter = isTheater ? outer ?? element.renderObject : outer;
      // A transparent or offstage owner or a hidden unlinked follower paints nothing in place, so a large subtree below
      // it must not use up the budget before a visible sibling is reached. Its children are walked after every branch
      // painted in place, with the ordinal, ignored issues and privacy state they would have had: a portal below them
      // that paints in a visible Overlay is still found while the budget lasts.
      final defersChildren =
          element is RenderObjectElement && RetrecOverlayTheaterUtils.hidesSubtree(element.renderObject);
      // In a covered entry, only content a portal shows can paint. An element showing such content walks it first, and
      // its other children, which paint in place in the entry, queue behind the covered entries with the same
      // arguments.
      var showsPortal = false;
      if (covers.isNotEmpty && element is RenderObjectElement) {
        element.visitChildren((child) {
          if (!showsPortal && RetrecOverlayTheaterUtils.isShownPortalContent(child)) showsPortal = true;
        });
      }
      element.visitChildren((Element child) {
        if (!isIndexedStack || childIndex == selectedStackIndex) {
          final slot = isLazySliver ? child.slot : null;
          final ordinal = slot is int ? Object.hash(fieldOrdinal, slot) : fieldOrdinal * 31 + childIndex;
          final isDrawn = drawnEntries?.contains(child) ?? true;
          if (!isDrawn) {
            coveredEntries?.add((element: child, ordinal: ordinal));
          } else if (defersChildren) {
            deferred.add((
              element: child,
              ordinal: ordinal,
              ignored: ignored,
              hidden: hidden,
              isTheater: isOverlay,
              outer: childOuter,
              covers: covers,
            ));
          } else if (showsPortal && !RetrecOverlayTheaterUtils.isShownPortalContent(child)) {
            coveredBranches.add((
              element: child,
              ordinal: ordinal,
              ignored: ignored,
              hidden: hidden,
              isTheater: isOverlay,
              outer: childOuter,
              covers: covers,
            ));
          } else {
            visit(child, ordinal, ignored, hidden, isTheater: isOverlay, outer: childOuter, covers: covers);
          }
        }
        childIndex++;
      });
      // A covered entry paints nothing, but a portal in it that targets the root Overlay can. While that can happen,
      // such entries are walked after every other branch, top-most first, and each spinner and field in them is judged
      // off this theater.
      if (coveredEntries != null && coveredEntries.isNotEmpty) {
        final entryCovers = RetrecOverlayTheaterUtils.coversFor(element, theaterAboveRoot ?? outer, covers);
        if (entryCovers != null) {
          for (final entry in coveredEntries.reversed) {
            coveredBranches.add((
              element: entry.element,
              ordinal: entry.ordinal,
              ignored: ignored,
              hidden: hidden,
              isTheater: isOverlay,
              outer: childOuter,
              covers: entryCovers,
            ));
          }
        }
      }
    }

    // An OverlayPortal may paint the root outside the render subtree of an enclosing policy.
    final policy = RetrecUxHitInspectorService.rootPolicy(root, hidesField: hidesField);
    visit(root, 0, policy.ignored, policy.hidden);
    // In the order found, within the same budget. A branch deferred inside a deferred one queues behind the rest.
    // Covered entries come after every other branch, so they take none of the budget those had before.
    for (var i = 0, j = 0; visited < maxTreeNodes;) {
      final _SampleBranch branch;
      if (i < deferred.length) {
        branch = deferred[i++];
      } else if (j < coveredBranches.length) {
        branch = coveredBranches[j++];
      } else {
        break;
      }
      visit(
        branch.element,
        branch.ordinal,
        branch.ignored,
        branch.hidden,
        isTheater: branch.isTheater,
        outer: branch.outer,
        covers: branch.covers,
      );
    }

    return RetrecUxTreeSampleResult(
      maskRevisionChanged: maskRevision != privacyQuery.maskRevision,
      spinners: spinners,
      ignoredSpinners: ignoredSpinners,
      fields: fields,
    );
  }

  /// Only an indeterminate or animating indicator spins; a determinate one shows progress. Each indicator type exists in
  /// `material_ui` or `cupertino_ui` and, distinct, in the library bundled with Flutter.
  static bool _isSpinning(Widget widget) =>
      (widget is material_ui.ProgressIndicator && widget.value == null) ||
      (widget is flutter_material.ProgressIndicator && widget.value == null) ||
      (widget is cupertino_ui.CupertinoActivityIndicator && widget.animating) ||
      (widget is flutter_cupertino.CupertinoActivityIndicator && widget.animating);

  static String _fieldKey(EditableText widget, int ordinal) {
    final key = widget.key;
    // Arbitrary ValueKey values may contain user data or run app code in toString().
    if (key is ValueKey<String> || key is ValueKey<int>) return 'key:${key.hashCode}';
    return 'field:$ordinal';
  }
}

/// A branch the sampler walks after those it walks in place, with the arguments it would have passed it there: [outer]
/// is the outermost theater in the root around it and [covers] the theaters of the covered entries it is in.
typedef _SampleBranch = ({
  Element element,
  int ordinal,
  Set<RetrecUxIssue> ignored,
  bool hidden,
  bool isTheater,
  RenderObject? outer,
  List<RenderObject> covers,
});
