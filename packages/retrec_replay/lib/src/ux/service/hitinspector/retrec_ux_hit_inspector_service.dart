import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show DoubleTapGestureRecognizer, GestureRecognizer, HitTestTarget, TapGestureRecognizer;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../core/uitree/retrec_overlay_theater_utils.dart';
import '../../retrec_ignore_ux_issues.dart';
import '../../retrec_ux_issue.dart';
import '../../retrec_ux_tap_detector.dart';
import 'retrec_ux_portal_content.dart';

/// Internal service inspecting hit-test paths, gesture detectors, portal owners, and disabled-semantics fallbacks.
final class RetrecUxHitInspectorService {
  const RetrecUxHitInspectorService({required this.maxTreeNodes});

  final int maxTreeNodes;

  /// Inspects hit-test paths at [globalPosition], skipping entries already inspected on an accepted path.
  /// Returns `null` if [globalPosition] lies outside the attached `RetrecRoot` bounds, an ancestor hides the root, or
  /// an Overlay above the root does not draw it or gives the press to something drawn above it.
  /// Whatever [dispatchedHits], Flutter's hit test of the same press, did not reach does not count: a moving list takes
  /// the press itself to stop and only then lets presses through to its rows.
  RetrecUxTapInspection? inspectTapAt({
    required Offset globalPosition,
    required PointerDeviceKind deviceKind,
    required Element? rootElement,
    required RenderBox? rootRenderBox,
    required int visualRevision,
    required int screenRevision,
    required bool isRageTapIgnoredByScreen,
    HitTestResult? dispatchedHits,
  }) {
    if (rootRenderBox == null || rootElement == null || !rootRenderBox.attached || !rootRenderBox.hasSize) return null;
    final local = RetrecOverlayTheaterUtils.tryGlobalToLocal(rootRenderBox, globalPosition);
    if (local == null || !rootRenderBox.paintBounds.contains(local)) return null;
    // Hit testing starts at the root, so it would also reach a root whose page is covered or below a dialog.
    if (RetrecOverlayTheaterUtils.isHiddenAbove(rootRenderBox) ||
        RetrecOverlayTheaterUtils.isCoveredAbove(rootElement, rootRenderBox, at: globalPosition)) {
      return null;
    }

    final result = BoxHitTestResult();
    rootRenderBox.hitTest(result, position: local);
    final dispatched = dispatchedHits == null
        ? null
        : (Set<HitTestTarget>.identity()..addAll(dispatchedHits.path.map((entry) => entry.target)));
    var isAnyWithheld = false;

    var isInteractive = false;
    var hasSemanticsOnTap = false;
    var isDisabled = false;
    var hasPointerListenerOnPath = false;
    RenderObject? topHitTarget;
    final inherited = rootPolicy(rootElement).ignored;
    Set<RetrecUxIssue>? ignored = inherited.isEmpty ? null : inherited;
    final visited = Set<RenderObject>.identity();
    Set<RenderObject>? portals;
    // Content an OverlayPortal shows is off the render path of the widgets holding the portal. One lookup per press
    // finds the element showing it, which the hit-path element walks enter and whose ancestors are those widgets. It is
    // created only once an accepted path reaches such content, so a press reaching none allocates nothing for it.
    RetrecUxPortalContent? portalContent;
    // A tappable span comes right before the paragraph or field that shows it.
    var isOnTappableSpan = false;
    var hasTappableSpan = false;

    for (final entry in result.path) {
      final target = entry.target;
      if (dispatched != null && !dispatched.contains(target)) {
        isAnyWithheld = true;
        continue;
      }
      if (target is TextSpan) isOnTappableSpan = _takesTaps(target.recognizer, deviceKind);
      if (target is! RenderObject) continue;
      final showsTappableSpan = isOnTappableSpan;
      isOnTappableSpan = false;
      // An accepted descendant contributed this entire path. A translucent hit can still need
      // an opaque target for the disabled-control fallback, so wait until we have one.
      if (topHitTarget != null && visited.contains(target)) continue;
      if (target is RenderBox && RetrecOverlayTheaterUtils.tryGlobalToLocal(target, globalPosition) == null) continue;
      // Walk from leaf to root for this hit-test entry so we discard all signals (including visited nodes and
      // pointer-listener flags) if any ancestor clipper clips out [globalPosition] or has a singular transform.
      var entryInteractive = false;
      var entrySemanticsOnTap = false;
      var entryDisabled = false;
      var entryHasPointerListener = false;
      var entryClipped = false;
      Set<RetrecUxIssue>? entryIgnored;
      List<RenderObject>? entryPortals;
      final entryNodes = <RenderObject>[];
      RenderObject? current = target;
      RenderObject? previous;
      while (current != null) {
        entryNodes.add(current);
        if (RetrecOverlayTheaterUtils.isClippedOut(current, previous, globalPosition) ||
            RetrecOverlayTheaterUtils.hidesSubtree(current)) {
          entryClipped = true;
          break;
        }
        if (current is RenderRetrecIgnoreUxIssues && current.enabled && current.issues.isNotEmpty) {
          entryIgnored ??= <RetrecUxIssue>{};
          entryIgnored.addAll(current.issues);
        }
        if (current is RenderSemanticsAnnotations) {
          final props = current.properties;
          if (props.enabled == false) {
            if (RetrecOverlayTheaterUtils.tryGlobalToLocal(current, globalPosition) != null &&
                RetrecOverlayTheaterUtils.hasVisibleDescendantRenderObject(current)) {
              entryDisabled = true;
            }
          } else {
            if (props.onTap != null) {
              entrySemanticsOnTap = true;
              entryInteractive = true;
            } else if (props.button == true ||
                props.textField == true ||
                props.toggled != null ||
                props.checked != null ||
                // Also `false`, as on a ListTile or Chip without a callback: it looks tappable.
                props.selected != null) {
              entryInteractive = true;
            }
          }
        } else if (current is RenderPointerListener && !identical(current, rootRenderBox)) {
          entryHasPointerListener = true;
        }
        if (identical(current, rootRenderBox)) break;
        if (RetrecOverlayTheaterUtils.isAdoptedOutsideChildList(current)) {
          (entryPortals ??= <RenderObject>[]).add(current);
        }
        previous = current;
        current = current.parent;
      }
      if (!entryClipped && entryPortals != null) {
        portalContent ??= RetrecUxPortalContent(maxTreeNodes: maxTreeNodes);
      }
      if (!entryClipped && (entryDisabled || entryInteractive || entryHasPointerListener || showsTappableSpan)) {
        final entrySet = Set<RenderObject>.identity()..addAll(entryNodes);
        if (_hasHiddenVisibilityOnPath(rootElement, entrySet, entryPortals, portalContent)) {
          entryClipped = true;
        }
      }
      if (!entryClipped) {
        final isPaintlessTranslucent =
            target is RenderPointerListener ||
            (target is RenderProxyBoxWithHitTestBehavior && target.behavior == HitTestBehavior.translucent);
        if (!isPaintlessTranslucent) {
          topHitTarget ??= target;
        }
        visited.addAll(entryNodes);
        if (entryHasPointerListener) hasPointerListenerOnPath = true;
        if (entryDisabled) isDisabled = true;
        if (entryInteractive) isInteractive = true;
        if (showsTappableSpan) hasTappableSpan = true;
        if (entrySemanticsOnTap) hasSemanticsOnTap = true;
        if (entryIgnored != null) {
          ignored ??= <RetrecUxIssue>{};
          ignored.addAll(entryIgnored);
        }
        if (entryPortals != null) (portals ??= Set<RenderObject>.identity()).addAll(entryPortals);
      }
    }

    if (!isDisabled && hasPointerListenerOnPath) {
      final detectorMatch = _inspectGestureDetectorsOnPath(rootElement, visited, deviceKind, portals, portalContent);
      if (detectorMatch == _GestureDetectorMatch.accepted) {
        isInteractive = true;
      } else if (detectorMatch == _GestureDetectorMatch.rejectedDevice && !hasSemanticsOnTap) {
        isInteractive = false;
      }
    }
    // The span has its own recognizer, whatever the detectors around it accept.
    if (hasTappableSpan) isInteractive = true;

    // The fallback would find the disabled rows of a list that withheld the press from them.
    if (!isDisabled && !isInteractive && !isAnyWithheld) {
      final fallbackIgnored = _findDisabledSemanticsAt(rootElement, rootRenderBox, globalPosition, topHitTarget);
      if (fallbackIgnored != null) {
        isDisabled = true;
        if (fallbackIgnored.isNotEmpty) {
          ignored ??= <RetrecUxIssue>{};
          ignored.addAll(fallbackIgnored);
        }
      }
    }

    if (portals != null && portalContent != null && (isInteractive || isDisabled)) {
      final owners = portalContent.ownersIgnored(rootElement, portals, visited, ignored ?? const <RetrecUxIssue>{});
      if (owners.isNotEmpty) (ignored ??= <RetrecUxIssue>{}).addAll(owners);
    }

    return RetrecUxTapInspection(
      isInteractive: isInteractive && !isDisabled,
      isDisabled: isDisabled,
      ignoredIssues: ignored ?? const <RetrecUxIssue>{},
      visualRevision: visualRevision,
      screenRevision: screenRevision,
      isRageTapIgnoredByScreen: isRageTapIgnoredByScreen,
    );
  }

  /// Whether the [recognizer] of a `TextSpan` handles primary taps of [deviceKind], as `GestureDetector` would.
  static bool _takesTaps(GestureRecognizer? recognizer, PointerDeviceKind deviceKind) {
    final isTap = switch (recognizer) {
      TapGestureRecognizer(:final onTap, :final onTapUp, :final onTapDown) =>
        onTap != null || onTapUp != null || onTapDown != null,
      DoubleTapGestureRecognizer(:final onDoubleTap) => onDoubleTap != null,
      _ => false,
    };
    return isTap && (recognizer!.supportedDevices?.contains(deviceKind) ?? true);
  }

  /// An OverlayPortal may paint the root outside the render subtree of an enclosing policy.
  static ({bool hidden, Set<RetrecUxIssue> ignored}) rootPolicy(
    Element root, {
    bool Function(RenderObject)? hidesField,
  }) {
    var hidden = false;
    Set<RetrecUxIssue>? ignored;
    root.visitAncestorElements((ancestor) {
      if (ancestor is RenderObjectElement) {
        final node = ancestor.renderObject;
        if (!hidden && hidesField != null && hidesField(node)) hidden = true;
        if (node is RenderRetrecIgnoreUxIssues && node.enabled && node.issues.isNotEmpty) {
          (ignored ??= <RetrecUxIssue>{}).addAll(node.issues);
        }
      }
      return true;
    });
    return (hidden: hidden, ignored: ignored ?? const <RetrecUxIssue>{});
  }

  /// O(depth) element walk pruned to [hitPathRenderObjects] to detect `GestureDetector` primary-tap handlers
  /// (including `excludeFromSemantics: true`) matching [deviceKind], while excluding secondary-tap-only detectors,
  /// unsupported input devices, and framework drag listeners. It enters the portal content in [portals] from the
  /// element [portalContent] finds for it, so the widgets holding the portal, which do not paint it, are skipped.
  _GestureDetectorMatch _inspectGestureDetectorsOnPath(
    Element root,
    Set<RenderObject> hitPathRenderObjects,
    PointerDeviceKind deviceKind,
    Set<RenderObject>? portals,
    RetrecUxPortalContent? portalContent,
  ) {
    if (!root.mounted) return _GestureDetectorMatch.none;
    var hasAccepted = false;
    var hasRejectedDevice = false;
    var visitedCount = 0;

    void walk(Element element) {
      if (hasAccepted || visitedCount >= maxTreeNodes) return;
      final ro = element.renderObject;
      if (ro == null || !hitPathRenderObjects.contains(ro)) return;
      visitedCount++;
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      if (widget is SliverOffstage && widget.offstage) return;
      if (widget is Visibility && !widget.visible && widget.maintainSize) return;
      if (widget is SliverVisibility && !widget.visible && widget.maintainSize) return;
      if (element is RenderObjectElement && RetrecOverlayTheaterUtils.isZeroOpacity(element.renderObject)) return;
      if (widget is GestureDetector) {
        final hasPrimaryTap =
            widget.onTap != null || widget.onTapUp != null || widget.onTapDown != null || widget.onDoubleTap != null;
        if (hasPrimaryTap) {
          final allowed = widget.supportedDevices == null || widget.supportedDevices!.contains(deviceKind);
          if (allowed) {
            hasAccepted = true;
            return;
          } else {
            hasRejectedDevice = true;
          }
        }
      }
      element.visitChildren(walk);
      if (portals != null && portalContent != null && element is RenderObjectElement) {
        portalContent.visit(element, portals, walk);
      }
    }

    walk(root);
    if (hasAccepted) return _GestureDetectorMatch.accepted;
    if (hasRejectedDevice) return _GestureDetectorMatch.rejectedDevice;
    return _GestureDetectorMatch.none;
  }

  /// O(depth) check pruned to [hitPathRenderObjects] to reject controls inside `Visibility.maintain(visible: false)`
  /// or `SliverVisibility(visible: false, maintainSize: true)` (which remain hit-testable while suppressing paint).
  /// Like the gesture walk, it enters the portal content in [portals] from the element [portalContent] finds for it:
  /// such a widget around the portal leaves that content painted, one inside the content hides it.
  bool _hasHiddenVisibilityOnPath(
    Element root,
    Set<RenderObject> hitPathRenderObjects,
    List<RenderObject>? portals,
    RetrecUxPortalContent? portalContent,
  ) {
    if (!root.mounted) return false;
    var hidden = false;
    var visitedCount = 0;

    void walk(Element element) {
      if (hidden || visitedCount >= maxTreeNodes) return;
      final ro = element.renderObject;
      if (ro == null || !hitPathRenderObjects.contains(ro)) return;
      visitedCount++;
      final widget = element.widget;
      if ((widget is Visibility && !widget.visible && widget.maintainSize) ||
          (widget is SliverVisibility && !widget.visible && widget.maintainSize)) {
        hidden = true;
        return;
      }
      element.visitChildren(walk);
      if (portals != null && portalContent != null && element is RenderObjectElement) {
        portalContent.visit(element, portals, walk);
      }
    }

    walk(root);
    return hidden;
  }

  /// Transform-, clip-, visibility-, and occlusion-aware fallback for disabled controls wrapped in `IgnorePointer`
  /// (which opt out of hit-testing). Standard Material/Cupertino disabled buttons participate in hit-testing directly
  /// and do not require this fallback. Like the sampler, it skips Overlay entries that an opaque entry covers: a press
  /// that hits nothing drawn above them would otherwise reach their controls. Only a portal in such an entry that
  /// targets the root Overlay paints, in that Overlay, so the entries a nested Overlay covers are walked after every
  /// other branch, top-most first, and only while the root Overlay draws portal content. A control found there counts
  /// only off the covering theaters.
  ///
  /// Like the sampler, it walks below a transparent or offstage owner or a hidden unlinked follower only after every
  /// branch painted in place, within the same budget. A portal there paints above the in-place content, so a disabled
  /// control it shows is found first while the budget lasts. Once a branch was deferred, an in-place match counts only
  /// if the walk reached [topHitTarget] in place: otherwise the target may be in a portal drawn above the match that
  /// the walk missed because the budget ended or a clip around the portal's owner, which does not clip the portal,
  /// pruned it.
  ///
  /// Documented heuristic boundary (Flutter exposes no public compositor/paint-order or non-convex clip query):
  /// custom `FlowDelegate.paintChildren` reordering, opaque overlays wrapped in `IgnorePointer` or `AbsorbPointer`,
  /// `RenderStack`'s private `_hasVisualOverflow`, `Semantics(enabled: false)` placed *outside* a clip or
  /// `Visibility.maintain(visible: false)`, and non-convex `ClipPath` holes are best-effort approximations.
  Set<RetrecUxIssue>? _findDisabledSemanticsAt(
    Element root,
    RenderBox? rootRenderBox,
    Offset globalPosition,
    RenderObject? topHitTarget,
  ) {
    if (!root.mounted) return null;
    var visited = 0;
    var occluded = false;
    var isTopReached = false;
    Set<RetrecUxIssue>? matchedIgnored;
    // Children of nodes that paint nothing in place, top-most first, with the arguments the walk would have passed
    // them, and the entries nested Overlays cover, walked after them.
    final deferred = <_FallbackBranch>[];
    final coveredBranches = <_FallbackBranch>[];
    late final theaterAboveRoot = RetrecOverlayTheaterUtils.outermostTheaterAbove(root);

    bool walk(
      Element element,
      Set<RetrecUxIssue> inheritedIgnored, {
      bool isTheater = false,
      RenderObject? outer,
      List<RenderObject> covers = const <RenderObject>[],
    }) {
      if (occluded || visited >= maxTreeNodes) return false;
      visited++;
      final widget = element.widget;
      // An offstage owner is not pruned: like a transparent one, it is deferred below by its render object.
      if (widget is Visibility && !widget.visible && widget.maintainSize) return false;
      if (widget is SliverVisibility && !widget.visible && widget.maintainSize) return false;

      var ignored = inheritedIgnored;
      if (widget is RetrecIgnoreUxIssues) {
        final issues = mountedIgnoredUxIssues(element);
        if (issues.isNotEmpty) ignored = <RetrecUxIssue>{...inheritedIgnored, ...issues};
      }

      RenderObject? ownRenderObject;
      if (element is RenderObjectElement) {
        ownRenderObject = element.renderObject;
        if (identical(ownRenderObject, topHitTarget)) isTopReached = true;
        final renderChild = ownRenderObject is RenderObjectWithChildMixin ? ownRenderObject.child : null;
        if (RetrecOverlayTheaterUtils.isClippedOut(ownRenderObject, renderChild, globalPosition)) return false;
        if (ownRenderObject is RenderSemanticsAnnotations && ownRenderObject.properties.enabled == false) {
          final local = RetrecOverlayTheaterUtils.tryGlobalToLocal(ownRenderObject, globalPosition);
          // The element walk only finds candidates; it enters transparent and offstage owners and hidden unlinked
          // followers, whose portals may paint elsewhere, and covered entries. Whether the control is painted is
          // decided on its render path.
          if (local != null &&
              ownRenderObject.paintBounds.contains(local) &&
              !RetrecOverlayTheaterUtils.isHiddenOnRenderPath(ownRenderObject, rootRenderBox) &&
              !RetrecOverlayTheaterUtils.paintsThrough(ownRenderObject, covers, rootRenderBox) &&
              RetrecOverlayTheaterUtils.hasVisibleDescendantElement(element)) {
            matchedIgnored = ignored;
            return true;
          }
        }
      }

      var found = false;
      final ro = element is MultiChildRenderObjectElement ? element.renderObject : null;
      final isIndexedStack = ro is RenderIndexedStack;
      final selectedStackIndex = isIndexedStack ? ro.index : null;
      final drawnEntries = isTheater ? RetrecOverlayTheaterUtils.onstageEntries(element) : null;
      final children = <Element>[];
      final coveredEntries = isTheater ? <Element>[] : null;
      var childIndex = 0;
      element.visitChildren((Element child) {
        if (!isIndexedStack || childIndex == selectedStackIndex) {
          if (drawnEntries?.contains(child) ?? true) {
            children.add(child);
          } else {
            coveredEntries?.add(child);
          }
        }
        childIndex++;
      });
      final isOverlay = widget is Overlay;
      final childOuter = isTheater ? outer ?? ownRenderObject : outer;
      if (coveredEntries != null && coveredEntries.isNotEmpty) {
        final entryCovers = RetrecOverlayTheaterUtils.coversFor(element, theaterAboveRoot ?? outer, covers);
        if (entryCovers != null) {
          for (final entry in coveredEntries.reversed) {
            coveredBranches.add((element: entry, ignored: ignored, outer: childOuter, covers: entryCovers));
          }
        }
      }
      // A transparent or offstage owner or a hidden unlinked follower paints nothing in place, so a large subtree below
      // it must not use up the budget before a visible control painted below it is reached.
      final defersChildren = ownRenderObject != null && RetrecOverlayTheaterUtils.hidesSubtree(ownRenderObject);
      // Traverse children in reverse paint order (top-most first) so overlays occlude controls painted below them.
      for (var i = children.length - 1; i >= 0; i--) {
        if (defersChildren) {
          deferred.add((element: children[i], ignored: ignored, outer: childOuter, covers: covers));
        } else if (walk(children[i], ignored, isTheater: isOverlay, outer: childOuter, covers: covers)) {
          found = true;
          break;
        }
        if (occluded) break;
      }
      if (!found && topHitTarget != null && identical(ownRenderObject, topHitTarget)) {
        occluded = true;
      }
      return found;
    }

    final inPlace = walk(root, const <RetrecUxIssue>{}) ? matchedIgnored : null;
    // Reached in place, the top hit target is in no deferred branch, and an in-place match lies inside it.
    final isTopInPlace = topHitTarget == null || isTopReached;
    // A portal in a deferred branch paints above the in-place content, so its disabled control takes the press. An
    // occlusion so far does not stop this: that target was walked in place and is not reached again. Covered entries
    // come after every other branch.
    occluded = false;
    for (var i = 0, j = 0; !occluded;) {
      final _FallbackBranch branch;
      if (i < deferred.length) {
        branch = deferred[i++];
      } else if (j < coveredBranches.length) {
        branch = coveredBranches[j++];
      } else {
        break;
      }
      if (walk(branch.element, branch.ignored, outer: branch.outer, covers: branch.covers)) return matchedIgnored;
    }
    if (inPlace == null || occluded) return null;
    // Not reached in place or occluding, the top hit target may be in a deferred portal drawn above the match that the
    // budget or a clip around the portal's owner kept from the walk.
    return (deferred.isEmpty && coveredBranches.isEmpty) || isTopInPlace ? inPlace : null;
  }
}

enum _GestureDetectorMatch { none, accepted, rejectedDevice }

/// A branch the disabled-control fallback walks after those it walks in place, as for `_SampleBranch`.
typedef _FallbackBranch = ({
  Element element,
  Set<RetrecUxIssue> ignored,
  RenderObject? outer,
  List<RenderObject> covers,
});
