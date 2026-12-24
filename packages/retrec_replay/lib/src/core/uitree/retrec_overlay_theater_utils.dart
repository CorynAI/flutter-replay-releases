import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Shared Flutter Element/RenderObject/Overlay/Portal/Clip/Geometry traversal primitives.
///
/// Centralizes Flutter's subtle `Overlay` theater, `OverlayPortal`, offstage, opacity, follower, and exact clip
/// geometry rules so vertical slices share one source of truth.
abstract final class RetrecOverlayTheaterUtils {
  /// Maps [globalPosition] back onto [node]'s local `z = 0` plane via the exact 3×3 projective homography inverse
  /// of `node.getTransformTo(null)`. Handles 2D affine transforms, 3D rotations, and 3D perspective matrices accurately,
  /// and returns `null` when the transform is singular (`scale == 0`) or edge-on (90° 3D rotation).
  static Offset? tryGlobalToLocal(RenderBox node, Offset globalPosition) {
    if (!node.hasSize) return null;
    final s = node.getTransformTo(null).storage;
    // Columns {0, 1, 3} and rows {0, 1, 3} map local (u, v, 0, 1) -> homogeneous screen (x, y, w).
    final a = s[0], d = s[1], g = s[3];
    final b = s[4], e = s[5], h = s[7];
    final c = s[12], f = s[13], i = s[15];
    final c00 = e * i - f * h;
    final c01 = c * h - b * i;
    final c02 = b * f - c * e;
    final det = a * c00 + d * c01 + g * c02;
    if (det.abs() < 1e-12) return null;
    final gx = globalPosition.dx;
    final gy = globalPosition.dy;
    final wOut = (d * h - e * g) * gx + (b * g - a * h) * gy + (a * e - b * d);
    if (wOut.abs() < 1e-12) return null;
    final u = (c00 * gx + c01 * gy + c02) / wOut;
    final v = ((f * g - d * i) * gx + (a * i - c * g) * gy + (c * d - a * f)) / wOut;
    if (!u.isFinite || !v.isFinite) return null;
    return Offset(u, v);
  }

  /// Whether [node]'s parent paints and hit-tests it without holding it in its child list, as an Overlay's theater does
  /// with the content an `OverlayPortal` shows. The widgets holding the portal are then off [node]'s render path.
  static bool isAdoptedOutsideChildList(RenderObject node) {
    final parent = node.parent;
    final data = node.parentData;
    return parent is ContainerRenderObjectMixin<RenderObject, ContainerParentDataMixin<RenderObject>> &&
        data is ContainerParentDataMixin<RenderObject> &&
        data.previousSibling == null &&
        data.nextSibling == null &&
        !identical(parent.firstChild, node);
  }

  /// Whether [node] does not paint its child. The opacity render objects skip painting when the alpha rounds to 0,
  /// that is below an opacity of 1/510, not only at exactly 0.
  static bool isZeroOpacity(RenderObject node) {
    if (node is RenderOpacity) return _isTransparent(node.opacity);
    if (node is RenderAnimatedOpacity) return _isTransparent(node.opacity.value);
    if (node is RenderSliverOpacity) return _isTransparent(node.opacity);
    if (node is RenderSliverAnimatedOpacity) return _isTransparent(node.opacity.value);
    return false;
  }

  static bool _isTransparent(double opacity) => Color.getAlphaFromOpacity(opacity) == 0;

  /// A follower that hides while unlinked is neither hit-tested nor added to the scene when its link has no leader.
  /// The monitor runs between frames: a painted follower's layer then has this render object's link and setting,
  /// and `link.leader` is the leader of the last composited frame. An unpainted follower is hidden by an ancestor.
  static bool isHiddenFollower(RenderObject node) =>
      node is RenderFollowerLayer && !node.showWhenUnlinked && node.link.leader == null;

  /// Whether [node] keeps its whole subtree out of the composited frame.
  static bool hidesSubtree(RenderObject node) =>
      isZeroOpacity(node) ||
      (node is RenderOffstage && node.offstage) ||
      (node is RenderSliverOffstage && node.offstage) ||
      isHiddenFollower(node);

  /// Whether [node] or a render ancestor below [until] hides it. The render path decides where content paints, so the
  /// content of a portal whose owner is hidden can still be visible.
  static bool isHiddenOnRenderPath(RenderObject? node, RenderObject? until) {
    for (var current = node; current != null && !identical(current, until); current = current.parent) {
      if (hidesSubtree(current)) return true;
    }
    return false;
  }

  /// Whether an ancestor hides a root that wraps only part of the app. Hit testing and walks start at the root.
  static bool isHiddenAbove(RenderObject? root) => root != null && isHiddenOnRenderPath(root.parent, null);

  /// The entries an Overlay draws. Its only child, the theater, paints the onstage ones: from the top down to the first
  /// opaque entry, as `RetrecNavigatorObserver` decides. A covered route stays mounted with its last layout, so its
  /// render objects alone look visible. Disabled tickers are no sign of it: visible app content can disable them too.
  static Set<Element> onstageEntries(Element theater) {
    final onstage = Set<Element>.identity();
    theater.debugVisitOnstageChildren(onstage.add);
    return onstage;
  }

  /// The theaters to judge the content of an entry that [theater] covers by: [covers] and [theater], or `null` if
  /// nothing there can paint. The entry paints nothing, nor does a portal in it that targets [theater]'s Overlay. Only
  /// one that targets the root Overlay paints, in that Overlay after its entry holding [theater]'s. [rootTheater] is
  /// the root Overlay's theater, `null` if that is [theater]'s own Overlay: the entry is then left out, as it is while
  /// the root Overlay draws no portal content.
  static List<RenderObject>? coversFor(Element theater, RenderObject? rootTheater, List<RenderObject> covers) {
    final box = theater.renderObject;
    if (box == null || rootTheater == null || !drawsPortalContent(rootTheater)) return null;
    return <RenderObject>[...covers, box];
  }

  /// Whether [theater] paints content an `OverlayPortal` shows, which it holds outside its list of entries.
  static bool drawsPortalContent(RenderObject theater) {
    var draws = false;
    theater.visitChildren((child) {
      if (!draws && isAdoptedOutsideChildList(child)) draws = true;
    });
    return draws;
  }

  /// The theater of the outermost Overlay above [root], the root Overlay of everything in it, or `null`.
  static RenderObject? outermostTheaterAbove(Element root) {
    RenderObject? theater;
    var child = root;
    root.visitAncestorElements((ancestor) {
      if (ancestor.widget is Overlay) theater = child.renderObject;
      child = ancestor;
      return true;
    });
    return theater;
  }

  /// Whether [element] provides content an `OverlayPortal` shows, which its Overlay's theater holds outside its list of
  /// entries.
  static bool isShownPortalContent(Element element) =>
      element is RenderObjectElement && isAdoptedOutsideChildList(element.renderObject);

  /// Whether [node] paints through one of [covers], below [until]. Those theaters do not draw the covered entries the
  /// walk found [node] in: the in-place content of such an entry paints through them, and so does content a portal in
  /// it shows in their Overlay. Content a portal shows in the root Overlay does not.
  static bool paintsThrough(RenderObject node, List<RenderObject> covers, RenderObject? until) {
    if (covers.isEmpty) return false;
    for (var current = node.parent; current != null && !identical(current, until); current = current.parent) {
      if (covers.contains(current)) return true;
    }
    return false;
  }

  /// Whether an Overlay above a root that wraps only part of the app leaves the root out: it does not draw the root's
  /// entry, as when a page covers the page that holds the root, or, for a press [at] a position, something it draws
  /// above the root takes the press, as a dialog or its barrier does. Overlays inside the root are left to the walks
  /// and to hit testing from the root.
  static bool isCoveredAbove(Element root, RenderObject? rootBox, {Offset? at}) {
    // Each Overlay above the root, with its theater and the entry that holds the root.
    final overlays = <({Element theater, Element entry})>[];
    Element? grandchild;
    var child = root;
    root.visitAncestorElements((ancestor) {
      final entry = grandchild;
      if (entry != null && ancestor.widget is Overlay) overlays.add((theater: child, entry: entry));
      grandchild = child;
      child = ancestor;
      return true;
    });
    for (final (:theater, :entry) in overlays) {
      // A root in a portal's content paints in the theater of the Overlay the portal targets, right after the entry
      // that holds the portal, and only while that entry is drawn. An Overlay the root does not paint through does not
      // decide.
      final theaterBox = theater.renderObject;
      if (theaterBox == null) continue;
      var drawn = rootBox;
      while (drawn != null && !identical(drawn.parent, theaterBox)) {
        drawn = drawn.parent;
      }
      if (drawn == null) continue;
      if (!onstageEntries(theater).contains(entry)) return true;
      if (at != null && isHitAbove(theaterBox, drawn, at)) return true;
    }
    return false;
  }

  /// Whether a child that [theater] draws above [drawn], an entry or a portal's content, takes a press at
  /// [globalPosition]. The theater hit-tests its drawn children from the top down and stops at the first hit, so a
  /// press taken above never reaches [drawn]. Children before [drawn] are the covered entries and those below it.
  static bool isHitAbove(RenderObject theater, RenderObject drawn, Offset globalPosition) {
    final above = <RenderBox>[];
    var isAbove = false;
    theater.visitChildren((child) {
      if (isAbove && child is RenderBox) above.add(child);
      if (identical(child, drawn)) isAbove = true;
    });
    for (final child in above.reversed) {
      final local = tryGlobalToLocal(child, globalPosition);
      if (local != null && child.hitTest(BoxHitTestResult(), position: local)) return true;
    }
    return false;
  }

  static bool isClippedOut(RenderObject node, RenderObject? child, Offset globalPosition) {
    if (node is! RenderBox) return false;
    if (node is RenderClipRect && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final rect = node.clipper?.getClip(node.size) ?? (Offset.zero & node.size);
      return !rect.contains(local);
    }
    if (node is RenderClipRRect && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final rrect =
          node.clipper?.getClip(node.size) ??
          node.borderRadius.resolve(node.textDirection).toRRect(Offset.zero & node.size);
      return !rrect.contains(local);
    }
    if (node is RenderClipRSuperellipse && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final rse =
          node.clipper?.getClip(node.size) ??
          node.borderRadius.resolve(node.textDirection).toRSuperellipse(Offset.zero & node.size);
      return !rse.contains(local);
    }
    if (node is RenderClipOval && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final rect = node.clipper?.getClip(node.size) ?? (Offset.zero & node.size);
      if (!rect.contains(local)) return true;
      final rx = rect.width / 2.0;
      final ry = rect.height / 2.0;
      if (rx <= 0 || ry <= 0) return true;
      final dx = (local.dx - rect.center.dx) / rx;
      final dy = (local.dy - rect.center.dy) / ry;
      return dx * dx + dy * dy > 1.0;
    }
    if (node is RenderClipPath && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final path = node.clipper?.getClip(node.size);
      return path != null ? !path.contains(local) : !node.paintBounds.contains(local);
    }
    if (node is RenderPhysicalModel && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final rect = Offset.zero & node.size;
      if (node.shape == BoxShape.circle) {
        if (!rect.contains(local)) return true;
        final rx = rect.width / 2.0;
        final ry = rect.height / 2.0;
        if (rx <= 0 || ry <= 0) return true;
        final dx = (local.dx - rect.center.dx) / rx;
        final dy = (local.dy - rect.center.dy) / ry;
        return dx * dx + dy * dy > 1.0;
      }
      final rrect = (node.borderRadius ?? BorderRadius.zero).toRRect(rect);
      return !rrect.contains(local);
    }
    if (node is RenderPhysicalShape && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      final path = node.clipper?.getClip(node.size);
      return path != null ? !path.contains(local) : !node.paintBounds.contains(local);
    }
    if (node is RenderViewportBase && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      return !node.paintBounds.contains(local);
    }
    if (node is RenderAbstractViewport && child != null) {
      final clip = node.describeApproximatePaintClip(child);
      if (clip != null) {
        final local = tryGlobalToLocal(node, globalPosition);
        if (local == null) return true;
        return !clip.contains(local);
      }
    }
    if (node is RenderStack && node.clipBehavior != Clip.none) {
      final local = tryGlobalToLocal(node, globalPosition);
      if (local == null) return true;
      return !node.paintBounds.contains(local);
    }
    return false;
  }

  static Rect? exactClipBoundsFor(RenderObject ancestor, RenderObject child) {
    if (ancestor is RenderClipRect && ancestor.clipBehavior != Clip.none && ancestor.hasSize) {
      return ancestor.clipper?.getClip(ancestor.size) ?? (Offset.zero & ancestor.size);
    }
    if (ancestor is RenderClipRRect && ancestor.clipBehavior != Clip.none && ancestor.hasSize) {
      return ancestor.clipper?.getClip(ancestor.size).outerRect ?? (Offset.zero & ancestor.size);
    }
    if (ancestor is RenderClipRSuperellipse && ancestor.clipBehavior != Clip.none && ancestor.hasSize) {
      return ancestor.clipper?.getClip(ancestor.size).outerRect ?? (Offset.zero & ancestor.size);
    }
    if (ancestor is RenderClipOval && ancestor.clipBehavior != Clip.none && ancestor.hasSize) {
      return ancestor.clipper?.getClip(ancestor.size) ?? (Offset.zero & ancestor.size);
    }
    if (ancestor is RenderClipPath && ancestor.clipBehavior != Clip.none && ancestor.hasSize) {
      return ancestor.clipper?.getClip(ancestor.size).getBounds() ?? (Offset.zero & ancestor.size);
    }
    return ancestor.describeApproximatePaintClip(child);
  }

  static bool isVisiblyPainted(
    Element element,
    RenderBox? rootBox,
    bool Function() isRootHidden, {
    List<RenderObject> covers = const <RenderObject>[],
  }) {
    final ro = element.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
    if (ro.size.width <= 0 || ro.size.height <= 0) return false;
    // The subject's own render path decides, before any clipper runs: content a portal paints elsewhere counts while
    // its owner paints nothing, and in-place content under a transparent or hidden ancestor or in a covered entry does
    // not.
    if (isHiddenOnRenderPath(ro, rootBox) || paintsThrough(ro, covers, rootBox)) return false;
    if (rootBox == null || !rootBox.hasSize) return true;
    // Intersect the element's root-space bounds with rootBox and every ancestor's clip rect (using exact clipper
    // bounds for Clip* widgets and describeApproximatePaintClip for viewports), rejecting NaN/infinite transforms
    // produced by kept-alive offscreen sliver children.
    Rect visible = MatrixUtils.transformRect(ro.getTransformTo(rootBox), ro.paintBounds);
    if (!visible.isFinite) return false;
    visible = visible.intersect(rootBox.paintBounds);
    if (!visible.isFinite || visible.isEmpty) return false;
    RenderObject child = ro;
    RenderObject? ancestor = ro.parent;
    while (ancestor != null) {
      if (ancestor is RenderSliver) {
        final geometry = ancestor.geometry;
        if (geometry == null || geometry.paintExtent <= 0) return false;
        if (ancestor is RenderSliverMultiBoxAdaptor && child is RenderBox && child.hasSize) {
          final childStart = ancestor.childMainAxisPosition(child);
          final childExtent = ancestor.constraints.axis == Axis.vertical ? child.size.height : child.size.width;
          if (childStart + childExtent <= 0.0 || childStart >= geometry.paintExtent) return false;
        }
      }
      final clip = exactClipBoundsFor(ancestor, child);
      if (clip != null) {
        final clipInRoot = MatrixUtils.transformRect(ancestor.getTransformTo(rootBox), clip);
        if (!clipInRoot.isFinite) return false;
        visible = visible.intersect(clipInRoot);
        if (!visible.isFinite || visible.isEmpty) return false;
      }
      if (identical(ancestor, rootBox)) return !isRootHidden();
      child = ancestor;
      ancestor = ancestor.parent;
    }
    return visible.isFinite && !visible.isEmpty;
  }

  /// Returns `false` if every descendant leaf under [node] is hidden by zero opacity, offstage or a hidden unlinked
  /// follower (or if the scan budget is exhausted), so transparent disabled semantics do not emit `DisabledTap`.
  static bool hasVisibleDescendantRenderObject(RenderObject node) {
    var visited = 0;
    bool walk(RenderObject current) {
      if (visited >= 64) return false;
      visited++;
      if (hidesSubtree(current)) return false;
      var hasChild = false;
      var anyVisible = false;
      current.visitChildren((RenderObject child) {
        hasChild = true;
        if (!anyVisible && walk(child)) {
          anyVisible = true;
        }
      });
      return !hasChild || anyVisible;
    }

    return walk(node);
  }

  /// Element-tree visibility check for a `Semantics(enabled: false)` wrapper in the fallback walk, rejecting
  /// descendants hidden by `Offstage`, `SliverOffstage`, `Visibility(visible: false, maintainSize: true)`,
  /// `SliverVisibility`, zero-opacity render objects or hidden unlinked followers.
  static bool hasVisibleDescendantElement(Element rootElement) {
    var visited = 0;
    bool walk(Element element) {
      if (visited >= 64) return false;
      visited++;
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return false;
      if (widget is SliverOffstage && widget.offstage) return false;
      if (widget is Visibility && !widget.visible && widget.maintainSize) return false;
      if (widget is SliverVisibility && !widget.visible && widget.maintainSize) return false;
      if (element is RenderObjectElement && hidesSubtree(element.renderObject)) return false;
      var hasChild = false;
      var anyVisible = false;
      element.visitChildren((Element child) {
        hasChild = true;
        if (!anyVisible && walk(child)) {
          anyVisible = true;
        }
      });
      return !hasChild || anyVisible;
    }

    return walk(rootElement);
  }
}
