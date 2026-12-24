import 'package:cupertino_ui/cupertino_ui.dart' as cupertino_ui show CupertinoTextField;
// Legacy compatibility: the stock magnifiers of apps that still use the libraries bundled with Flutter (deprecated in
// favour of `material_ui` and `cupertino_ui`, whose types and configurations are distinct) are recognized too.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' as flutter_cupertino show CupertinoTextField;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter_material show SearchAnchor, SearchController, TextMagnifier;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material_ui show SearchAnchor, SearchController, TextMagnifier;

import 'retrec_hide.dart';
import 'retrec_mask_history.dart';
import 'retrec_root.dart';

/// The masks of a frame: each hidden layer with its mask rectangle in the layer's coordinates. [wide] are the layers
/// whose mask covers more than what the app hides.
class RetrecHiddenLayers {
  final Map<Layer, Rect> masks = <Layer, Rect>{};
  final Set<Layer> wide = <Layer>{};
  // The boundary of each wide mask but the root's, which a pending capture follows when it moves.
  Map<ContainerLayer, RenderObject>? wideBoundaries;
  // Includes unpainted followers whose portals can still paint independently.
  late final maskedFollowers = <RenderFollowerLayer>{};

  /// Whether an attached hide's content can be in the picture of a custom parent that painted it itself instead of with
  /// `PaintingContext.paintChild` ([CaptureMask.masksParentPicture]). No mask covers such a copy, so the masker rejects
  /// the frame before it draws anything, whatever else is masked, and a capture pending meanwhile is discarded.
  bool isHidePaintedDirectly = false;

  /// The layers painted by the [RenderFollowerLayer]s that the walk found and checked. While anything is private, the
  /// masker rejects any other follower layer (one a custom render object pushed itself): the walk cannot tell whether
  /// it follows a private leader, nor what its subtree shows elsewhere, also inside a hidden unlinked follower or a
  /// [wide] mask other than the root's. A root below one is masked whole, and a frame that holds one where the masker
  /// would reject it while a capture is pending discards it ([resolvePendingPolicy]). Null once the walk found nothing
  /// private. The first time, the old layer of a stock follower ([isStaleFollower]) discards the frame instead.
  Set<FollowerLayer>? trackedFollowers = <FollowerLayer>{};

  /// The attached followers of the exact type [RenderFollowerLayer] that have no painted layer, by link. Null while
  /// nothing is private.
  Map<LayerLink, List<RenderFollowerLayer>>? unpaintedFollowers;

  /// Whether [layer], outside [trackedFollowers], can be the old layer of a stock follower: a `GlobalKey` move of a
  /// repaint boundary above a follower detaches the follower, which drops its layer, while Flutter keeps compositing
  /// the boundary's layer with the old follower layer in it until the boundary repaints. True for a layer of the exact
  /// type [FollowerLayer] whose link an unpainted follower has ([unpaintedFollowers]) not yet asked to repaint.
  bool isStaleFollower(FollowerLayer layer) {
    if (layer.runtimeType != FollowerLayer) return false;
    final followers = unpaintedFollowers?[layer.link];
    return followers != null && followers.any((follower) => _isRepaintRequested[follower] == null);
  }

  /// Asks each unpainted follower of [layer]'s link to repaint, which replaces or removes the layers of its repaint
  /// boundary, once until the walk sees it painted ([isStaleFollower]): a layer that stays, also a new one that a
  /// custom render object pushes in each paint, is rejected like any other. The discard asks for the frame: its privacy
  /// retry, or the next due capture, whose frame repaints the follower before the capture.
  void repaintStaleFollower(FollowerLayer layer) {
    for (final follower in unpaintedFollowers![layer.link]!) {
      _isRepaintRequested[follower] = true;
      follower.markNeedsPaint();
    }
  }
}

/// The unpainted followers asked to repaint ([RetrecHiddenLayers.repaintStaleFollower]) until the walk sees them
/// painted.
final Expando<bool> _isRepaintRequested = Expando<bool>();

/// Hidden layers of the last frame below [root], mapped to their mask rectangles in each layer's coordinates: every
/// attached, enabled [RenderRetrecHide] with a painted layer, every active [SnapshotWidget] (page transitions
/// use them) at its nearest enclosing repaint boundary, and each [PlatformViewRenderBox] at its own boundary.
/// The scene keeps public Android views that Flutter paints as a single texture.
///
/// Everything a hidden [RetrecHide] shows in the Overlay through an `OverlayPortal` is masked at its nearest repaint
/// boundary too; the selection handles, toolbar and magnifier of masked text are left out or masked.
RetrecHiddenLayers collectHiddenLayers(RenderRetrecRoot root, {RetrecMaskHistory? history}) {
  final hidden = RetrecHiddenLayers();
  var isAnyHidden = false;
  for (final hide in attachedCaptureHides) {
    if (!hide.masksCapture) continue;
    isAnyHidden = true;
    if (hide.masksParentPicture) hidden.isHidePaintedDirectly = true;
    final layer = hide.captureLayer;
    if (layer != null) hidden.masks[layer] = hide.captureMaskRect;
  }
  final rootLayer = root.captureLayer;
  if (rootLayer != null && _isInHiddenHide(root)) hidden.masks[rootLayer] = root.paintBounds;
  _collectElementMasks(root, hidden, isAnyHidden: isAnyHidden, history: history);
  // A masked hide detached after paint is out of the registry, but its layer stays in the scene until its parent
  // repaints, and the portals and followers of its subtree are no longer found. The whole root is masked, and a
  // capture starting or pending meanwhile is discarded for a fresh one after that repaint.
  if (hasDetachedHiddenLayers) {
    history?.discard();
    if (rootLayer != null && !hidden.masks.containsKey(rootLayer)) {
      hidden.masks[rootLayer] = root.paintBounds;
      hidden.wide.add(rootLayer);
    }
  }
  // A root moved below a masked layer (an `OverlayPortal` child of a hidden hide) is masked whole: the masker starts
  // at the root and never sees that layer. So is a root below a follower layer the masker would reject.
  if (rootLayer != null && !hidden.masks.containsKey(rootLayer)) {
    final tracked = hidden.trackedFollowers;
    for (Layer? ancestor = rootLayer.parent; ancestor != null; ancestor = ancestor.parent) {
      final isUntracked = tracked != null && ancestor is FollowerLayer && !tracked.contains(ancestor);
      if (!isUntracked && !hidden.masks.containsKey(ancestor)) continue;
      hidden.masks[rootLayer] = root.paintBounds;
      if (isUntracked || hidden.wide.contains(ancestor)) hidden.wide.add(rootLayer);
      break;
    }
  }
  if (history != null) {
    for (final layer in hidden.wide) {
      history.watchProtected(layer);
    }
  }
  return hidden;
}

/// The policy of a frame produced while a capture is pending, for [RetrecMaskHistory.checkDerivedPolicy]. The element
/// walk registers what [history] compares, but never sees a follower layer that a custom render object pushed itself.
/// Such a layer can start following a private leader without any change of a hide or of the geometry, so while
/// anything is private, one that the masker would reject now discards the capture, also if a later frame removes it
/// again. The capture's own scene already checked its first frame, and a discarded history checks no further frame.
/// The old layer of a stock follower ([RetrecHiddenLayers.isStaleFollower]) discards it too, and its follower is asked
/// to repaint, so the retry finds a layer it checks. So does a hide painted directly by its parent
/// ([RetrecHiddenLayers.isHidePaintedDirectly]), whatever is masked: the retry is rejected.
/// The same walk, also while nothing is private, collects the platform-view layers that the masker would draw, which
/// no wide mask follows: [history] locates them by view id ([RetrecMaskHistory.locatePlatformViews]).
void resolvePendingPolicy(RenderRetrecRoot root, RetrecMaskHistory history) {
  final hidden = collectHiddenLayers(root, history: history);
  if (hidden.isHidePaintedDirectly) return history.discard();
  final rootLayer = root.captureLayer;
  // A root masked whole shows nothing of its subtree, as in the masker.
  if (rootLayer == null || hidden.masks.containsKey(rootLayer)) return;
  final views = <PlatformViewLayer>[];
  final untracked = firstUntrackedFollower(rootLayer, hidden.masks, hidden.wide, hidden.trackedFollowers, views: views);
  if (untracked != null) {
    if (hidden.isStaleFollower(untracked)) hidden.repaintStaleFollower(untracked);
    history.discard();
  } else {
    history.locatePlatformViews(rootLayer, views);
  }
}

/// The first follower layer outside [tracked] that is [layer] or below it, if any (null while nothing is private: then
/// none is). Only the subtrees of masks that are not [wide] are skipped: explicit hides and known followers, whose
/// portals the walk masks itself. A wide mask can cover a boundary only for what a sibling shows in it, so a follower
/// layer below it is checked. The subtree of a hidden unlinked follower is checked as well: the engine composites none
/// of it. In both, what a follower layer carries can still paint elsewhere (an `OverlayPortal` child in the root
/// Overlay), so the masker rejects it there too. [views] collects the platform-view layers the masker draws: none
/// below a mask or a hidden unlinked follower.
FollowerLayer? firstUntrackedFollower(
  Layer layer,
  Map<Layer, Rect> masks,
  Set<Layer> wide,
  Set<FollowerLayer>? tracked, {
  List<PlatformViewLayer>? views,
}) {
  var drawn = views;
  if (masks.containsKey(layer)) {
    if (tracked == null || !wide.contains(layer)) return null;
    drawn = null;
  }
  if (layer is FollowerLayer) {
    // A subclass is never tracked; the masker rejects it as an unknown layer.
    if (tracked != null && !tracked.contains(layer)) return layer;
    if (layer.link.leader == null && !(layer.showWhenUnlinked ?? false)) {
      if (tracked == null) return null;
      drawn = null;
    }
  }
  if (layer is PlatformViewLayer) drawn?.add(layer);
  if (layer is! ContainerLayer) return null;
  for (Layer? child = layer.firstChild; child != null; child = child.nextSibling) {
    final untracked = firstUntrackedFollower(child, masks, wide, tracked, views: drawn);
    if (untracked != null) return untracked;
  }
  return null;
}

/// A hidden [RetrecHide] around the root masks all of it: the masker starts at the root and never sees ancestor layers.
bool _isInHiddenHide(RenderObject object) {
  for (RenderObject? parent = object.parent; parent != null; parent = parent.parent) {
    if (parent is RenderRetrecHide && parent.masksCapture) return true;
  }
  return false;
}

/// One walk over the whole element tree finds snapshots and content that a hidden [RetrecHide]
/// shows elsewhere. No subtree is skipped: an `OverlayPortal` child is an element descendant of its portal but is
/// painted in the Overlay, outside every mask of the portal's ancestors (a hidden hide, an active snapshot).
///
/// A [SnapshotWidget] that draws its subtree from a cached image leaves an ordinary picture in the layer tree. The image
/// can hold pixels that are hidden or gone by now (content hidden after the image was taken, a forced snapshot,
/// an explicitly hidden widget removed or moved since), so such a snapshot is masked at its nearest enclosing
/// repaint boundary, whatever it shows now (privacy over fidelity: a page transition that uses one is recorded black
/// while it runs). Snapshots are found through their public widget type, which survives obfuscation.
///
/// Below a hidden [RetrecHide], a render object whose render parent is not the render object of its nearest
/// render-object element ancestor was moved out of the hide's layer: an `OverlayPortal` child (tooltips, `MenuAnchor`
/// and `DropdownMenu` menus, `Autocomplete` options, slider value indicators) is a render child of the Overlay. It is
/// masked at its nearest repaint boundary, usually the whole Overlay, while it exists.
///
/// The selection handles and toolbar of masked text are painted in the Overlay by followers of layer links, at
/// positions that reveal the text's length. Their follower layers are left out of the capture (an empty mask): a black
/// box at their position would still reveal it. This covers every [RenderFollowerLayer] (each follower Flutter builds)
/// whose leader layer lies in a masked layer (the handle leaders are painted by the text itself), the toolbar of an
/// `EditableText` below a hidden [RetrecHide], and the toolbar of a [SelectableRegion] that contains or lies below a
/// hidden [RetrecHide], whatever it selects now: its toolbar target is the first leader built below it. What such a
/// toolbar shows through an `OverlayPortal` is masked at its nearest repaint boundary. A follower layer without a
/// [RenderFollowerLayer] is left to the masker ([RetrecHiddenLayers.trackedFollowers]).
///
/// An app can build render objects itself, which no element reaches: render children of a custom render object, beside
/// or instead of those its child elements attach, or below a [RenderRetrecHide] it built. Below a hidden hide or a
/// follower, the walk compares each render object's render children with those its subtree's elements attached, so
/// nothing is walked twice. While the walk found a follower, each other render child is searched through its public
/// render children, and each [RenderLeaderLayer] in it is protected like a target built by an element, also while
/// offstage or unpainted.
///
/// The selection magnifier is no follower, and no single layer contains all of it (its lens is a backdrop filter, its
/// decoration is painted separately), so the enclosing Overlay's repaint boundary is masked. Flutter's own magnifiers
/// are built on a [RawMagnifier], which masks the nearest repaint boundary of its Overlay while an enabled hide or a
/// remembered field or region exists, and until it is gone after that ([_isMagnifierLatched]). Their configurations are
/// [TextMagnifierConfiguration.disabled], `TextMagnifier.adaptiveMagnifierConfiguration` and the one a
/// `CupertinoTextField` uses without its own, each of `material_ui` or `cupertino_ui` and of the library bundled with
/// Flutter (distinct types and instances). Any other configuration can build anything into the root Overlay, so that
/// Overlay's nearest repaint boundary is masked while a field or region with that configuration is hidden.
void _collectElementMasks(
  RenderRetrecRoot root,
  RetrecHiddenLayers hidden, {
  required bool isAnyHidden,
  required RetrecMaskHistory? history,
}) {
  final rootElement = WidgetsBinding.instance.rootElement;
  if (rootElement == null) return;
  final maskedLinks = <LayerLink>{};
  final followers = <(RenderFollowerLayer, FollowerLayer?)>[];
  // Targets below a follower, watched only if that follower can become private.
  final followedTargets = <RenderLeaderLayer>[];
  // Render objects no element built, whether they are hidden, else the followers around them.
  final rawSubtrees = <(RenderObject, bool, List<RenderFollowerLayer>?)>[];
  // Below a hidden hide or a follower: the render objects that elements attached to the render object of their nearest
  // render-object element (a stack, one range per element being walked), and those they attached elsewhere (an
  // `OverlayPortal` child is a render child of the Overlay), in walk order.
  final attachedChildren = <RenderObject>[];
  final movedChildren = <RenderObject>[];
  // Masked hides whose subtree is searched already.
  final walkedHides = Set<RenderRetrecHide>.identity();
  final onMasked = <RenderFollowerLayer, List<VoidCallback>>{};
  final magnifiers = <Element>[];
  // Every Navigator and Hero, in walk order. A copy can still fly after the last hide is gone.
  final canFlyHidden = isAnyHidden || hiddenHideRemovals > 0;
  final navigators = <NavigatorState>[];
  final heroes = <_WalkedHero>[];
  // The current selection links of every field (its RenderEditable) and region (its State), and the masked ones.
  final ownerLinks = <Object, List<LayerLink>>{};
  final maskedOwners = <Object>{};
  // The controllers of hidden search fields and anchors, and the search fields outside every hide.
  final hiddenSearches = Set<TextEditingController>.identity();
  final searchFields = <(RenderEditable, TextEditingController)>[];
  // A hidden anchor whose own controller nothing hidden shows: any search field outside can be its view's.
  var isUnknownSearchHidden = false;
  // The controllers of public anchors, null for one that keeps its own.
  final publicAnchors = Set<TextEditingController?>.identity();
  RenderObject? parentRenderObject;
  final enclosingFollowers = <RenderFollowerLayer>[];
  _Region? region;
  // The `EditableText` key of an enclosing `CupertinoTextField` that uses its own private magnifier configuration.
  Key? cupertinoEditableKey;
  var isInHiddenHide = false;
  var hasHiddenHide = false;
  // A follower's target may be visited later or be offstage. Defer the dependent
  // masks until we know which followers are private, including nested followers.
  void whenMasked(VoidCallback mask, {List<RenderFollowerLayer>? descendants}) {
    for (final follower in enclosingFollowers) {
      (onMasked[follower] ??= []).add(mask);
    }
    if (descendants != null) {
      for (final follower in descendants) {
        (onMasked[follower] ??= []).add(mask);
      }
    }
  }

  void trackOwner(Object owner, bool isMasked, {List<RenderFollowerLayer>? descendants}) {
    if (isMasked) {
      maskedOwners.add(owner);
    } else if (enclosingFollowers.isNotEmpty || descendants != null) {
      whenMasked(() {
        _isRemembered[owner] = true;
        _hadRememberedOwners = true;
        maskedLinks.addAll(ownerLinks[owner]!);
      }, descendants: descendants);
    }
  }

  void maskSelection(
    Element owner,
    TextMagnifierConfiguration magnifier,
    bool isMasked, {
    Key? stockKey,
    List<RenderFollowerLayer>? descendants,
  }) {
    if (!isMasked && enclosingFollowers.isEmpty && descendants == null) return;
    final isStock =
        identical(magnifier, TextMagnifierConfiguration.disabled) ||
        identical(magnifier, material_ui.TextMagnifier.adaptiveMagnifierConfiguration) ||
        identical(magnifier, flutter_material.TextMagnifier.adaptiveMagnifierConfiguration) ||
        (stockKey != null && identical(owner.widget.key, stockKey));
    if (isStock) return;
    // The lookup Flutter inserts magnifiers with, which stops at a LookupBoundary.
    final overlay = Overlay.maybeOf(owner, rootOverlay: true)?.context.findRenderObject();
    if (isMasked) {
      _hideNearestBoundary(overlay, root, hidden);
    } else {
      whenMasked(() => _hideNearestBoundary(overlay, root, hidden), descendants: descendants);
    }
  }

  var childCount = 0;
  void countChild(RenderObject _) => childCount++;

  // Records each render child of [object] that no element of its subtree attached, after that subtree was walked. A
  // render child attached from outside it is searched too: under the context of [object], which is the more private.
  void addRawChildren(RenderObject object, int attachedStart, int movedStart) {
    childCount = 0;
    object.visitChildren(countChild);
    // Usual case: every render child was attached by a child element.
    if (childCount == attachedChildren.length - attachedStart) return;
    final built = Set<RenderObject>.identity()
      ..addAll(attachedChildren.getRange(attachedStart, attachedChildren.length))
      ..addAll(movedChildren.getRange(movedStart, movedChildren.length));
    final isHidden = isInHiddenHide;
    List<RenderFollowerLayer>? enclosing;
    object.visitChildren((child) {
      if (built.contains(child)) return;
      rawSubtrees.add((child, isHidden, isHidden ? null : (enclosing ??= List.of(enclosingFollowers))));
    });
  }

  void visit(Element element) {
    final outerParentRenderObject = parentRenderObject;
    final followerDepth = enclosingFollowers.length;
    final outerRegion = region;
    final outerCupertinoEditableKey = cupertinoEditableKey;
    final wasInHiddenHide = isInHiddenHide;
    final widget = element.widget;
    // A reparented editor or portal may have been public in the pending image.
    // Track the element itself, without retaining or comparing the app's key value.
    if (history != null && (isInHiddenHide || enclosingFollowers.isNotEmpty) && widget.key is GlobalKey) {
      if (isInHiddenHide) {
        history.watchProtected(element);
      } else {
        whenMasked(() => history.watchProtected(element));
      }
    }
    if (widget is RawMagnifier) {
      magnifiers.add(element);
    } else if (widget is Navigator) {
      if (canFlyHidden) navigators.add((element as StatefulElement).state as NavigatorState);
    } else if (widget is Hero) {
      if (canFlyHidden) {
        heroes.add(
          _WalkedHero(
            element,
            widget.tag,
            isHidden: isInHiddenHide,
            followers: isInHiddenHide || enclosingFollowers.isEmpty ? null : List.of(enclosingFollowers),
          ),
        );
      }
    } else if (widget is SelectableRegion) {
      region = _Region(outerRegion)..isMasked = isInHiddenHide;
    } else if (widget is EditableText) {
      maskSelection(element, widget.magnifierConfiguration, isInHiddenHide, stockKey: cupertinoEditableKey);
    } else if (_isStockMagnifierCupertinoField(widget) && element is StatefulElement) {
      final Object state = element.state;
      if (state is TextSelectionGestureDetectorBuilderDelegate) cupertinoEditableKey = state.editableTextKey;
    }
    if (element is RenderObjectElement) {
      final renderObject = element.renderObject;
      final isMoved = !identical(renderObject.parent, parentRenderObject);
      if (isInHiddenHide || enclosingFollowers.isNotEmpty) {
        (isMoved ? movedChildren : attachedChildren).add(renderObject);
      }
      if (isMoved && isInHiddenHide) {
        _hideNearestBoundary(renderObject, root, hidden);
      } else if (isMoved && enclosingFollowers.isNotEmpty) {
        // A nested follower can be unlinked or offstage while its portal paints outside both followers.
        whenMasked(() => _hideNearestBoundary(renderObject, root, hidden));
      }
      if (widget is SnapshotWidget) {
        final isImageDrawn = widget.controller.allowSnapshotting || !_isChildPaintedLive(renderObject);
        if (isImageDrawn) _hideNearestBoundary(renderObject.parent, root, hidden);
      } else if (renderObject is PlatformViewRenderBox) {
        final isPublicTexture = !isInHiddenHide && _isOnlyTexture(renderObject);
        if (!isPublicTexture) _hideNearestBoundary(renderObject, root, hidden);
      } else if (renderObject is RenderEditable) {
        ownerLinks[renderObject] = <LayerLink>[
          renderObject.startHandleLayerLink,
          renderObject.endHandleLayerLink,
          ?_toolbarLink(renderObject),
        ];
        trackOwner(renderObject, isInHiddenHide);
        final delegate = renderObject.textSelectionDelegate;
        final controller = delegate is EditableTextState ? delegate.widget.controller : null;
        if (controller is material_ui.SearchController || controller is flutter_material.SearchController) {
          isInHiddenHide ? hiddenSearches.add(controller!) : searchFields.add((renderObject, controller!));
        }
      } else if (renderObject is RenderFollowerLayer) {
        // Use the same retained layer for link observation and each propagation pass.
        final layer = paintedFollowerLayer(renderObject);
        // Painted again: a later move may leave another old layer, and its repaint is asked for again.
        if (layer != null) _isRepaintRequested[renderObject] = null;
        followers.add((renderObject, layer));
        for (var enclosing = region; enclosing != null; enclosing = enclosing.parent) {
          (enclosing.followers ??= []).add(renderObject);
        }
        enclosingFollowers.add(renderObject);
      } else if (renderObject is RenderLeaderLayer) {
        // An offstage or just relinked target may have no painted leader for its current link.
        // Its followers can still paint independently, including through another portal.
        if (isInHiddenHide) {
          maskedLinks.add(renderObject.link);
          history?.watchHiddenTarget(renderObject);
        } else if (enclosingFollowers.isNotEmpty) {
          whenMasked(() => maskedLinks.add(renderObject.link));
          followedTargets.add(renderObject);
        }
        region?.toolbarLink ??= renderObject.link;
      } else if (renderObject is RenderRetrecHide && renderObject.masksCapture) {
        walkedHides.add(renderObject);
        isInHiddenHide = true;
        hasHiddenHide = true;
        for (var enclosing = region; enclosing != null; enclosing = enclosing.parent) {
          enclosing.isMasked = true;
        }
      }
      parentRenderObject = renderObject;
    }
    final attachedStart = attachedChildren.length;
    final movedStart = movedChildren.length;
    final hiddenSearchCount = hiddenSearches.length;
    final searchFieldCount = searchFields.length;
    element.visitChildren(visit);
    if (widget is material_ui.SearchAnchor || widget is flutter_material.SearchAnchor) {
      final controller = switch (widget) {
        material_ui.SearchAnchor(:final searchController) => searchController,
        flutter_material.SearchAnchor(:final searchController) => searchController,
        _ => null,
      };
      if (isInHiddenHide) {
        if (controller != null) {
          hiddenSearches.add(controller);
          _isHiddenAnchor[controller] = true;
        } else if (hiddenSearches.length == hiddenSearchCount) {
          isUnknownSearchHidden = true;
        }
      } else if (controller != null || searchFields.length == searchFieldCount) {
        publicAnchors.add(controller);
      }
      for (final (_, controller) in searchFields.skip(searchFieldCount)) {
        publicAnchors.add(controller);
      }
      for (final controller in hiddenSearches.skip(hiddenSearchCount)) {
        _isHiddenAnchor[controller] = true;
      }
    }
    if (element is RenderObjectElement) {
      if (isInHiddenHide || enclosingFollowers.isNotEmpty) {
        addRawChildren(element.renderObject, attachedStart, movedStart);
      }
      attachedChildren.length = attachedStart;
    }
    final visitedRegion = region;
    final link = visitedRegion?.toolbarLink;
    if (visitedRegion != null && !identical(visitedRegion, outerRegion) && link != null) {
      final state = (element as StatefulElement).state as SelectableRegionState;
      // The region's handle links are reachable only through this testing getter.
      // ignore: invalid_use_of_visible_for_testing_member
      final overlay = state.selectionOverlay;
      ownerLinks[state] = <LayerLink>[link, ?overlay?.startHandleLayerLink, ?overlay?.endHandleLayerLink];
      trackOwner(state, visitedRegion.isMasked, descendants: visitedRegion.followers);
      maskSelection(
        element,
        (widget as SelectableRegion).magnifierConfiguration,
        visitedRegion.isMasked,
        descendants: visitedRegion.followers,
      );
    }
    parentRenderObject = outerParentRenderObject;
    if (enclosingFollowers.length > followerDepth) enclosingFollowers.removeLast();
    region = outerRegion;
    cupertinoEditableKey = outerCupertinoEditableKey;
    isInHiddenHide = wasInHiddenHide;
  }

  // A leader no element built is protected like a target: offstage or not painted yet, no mask contains a layer of it,
  // while a follower of its link still paints. A hide found here is searched once.
  void visitRaw(RenderObject object, bool isHidden, List<RenderFollowerLayer>? enclosing) {
    var isInHidden = isHidden;
    if (object is RenderRetrecHide && object.masksCapture) {
      walkedHides.add(object);
      isInHidden = true;
    } else if (object is RenderLeaderLayer) {
      if (isHidden) {
        maskedLinks.add(object.link);
        history?.watchHiddenTarget(object);
      } else if (enclosing != null) {
        whenMasked(() => maskedLinks.add(object.link), descendants: enclosing);
        followedTargets.add(object);
      }
    }
    object.visitChildren((child) => visitRaw(child, isInHidden, enclosing));
  }

  rootElement.visitChildren(visit);
  // Without a follower, no link shows anything: render subtrees are searched only once the walk found one.
  if (followers.isNotEmpty) {
    for (final (object, isHidden, enclosing) in rawSubtrees) {
      visitRaw(object, isHidden, enclosing);
    }
    for (final hide in attachedCaptureHides) {
      if (hide.masksCapture && !walkedHides.contains(hide)) visitRaw(hide, true, null);
    }
  }
  if (navigators.isNotEmpty) {
    _hideFlights(
      navigators,
      heroes,
      (overlay) => _hideNearestBoundary(overlay, root, hidden),
      whenMasked: (mask, followers) => whenMasked(mask, descendants: followers),
    );
  }
  // A new root starts from none seen: a removal just before it was created can still show in its first capture.
  final isHideRemoved = hiddenHideRemovals != (_seenHiddenRemovals[root] ?? 0);
  _seenHiddenRemovals[root] = hiddenHideRemovals;
  // The view that a SearchAnchor opens is a route with a search field of its own on the anchor's controller. The app
  // cannot wrap that field, so a hide around the anchor covers it too, and for as long as the field exists: the view can
  // outlive its anchor. A field without a public anchor may be such a view's when its controller was that of a hidden
  // anchor, or right after a hide was removed.
  final wasUnknownSearchHidden = _wasUnknownSearchHidden[root] ?? false;
  var hasOrphan = false;
  for (final (field, controller) in searchFields) {
    if (isUnknownSearchHidden || hiddenSearches.contains(controller)) _isHiddenSearch[field] = true;
    final isOrphan =
        !publicAnchors.contains(controller) &&
        (wasUnknownSearchHidden ||
            (_isHiddenAnchor[controller] ?? false) ||
            (isHideRemoved && !publicAnchors.contains(null)));
    hasOrphan = hasOrphan || isOrphan;
    if (!isOrphan && !(_isHiddenSearch[field] ?? false)) continue;
    maskedOwners.add(field);
    _hideNearestBoundary(field, root, hidden);
  }
  _wasUnknownSearchHidden[root] = isUnknownSearchHidden || (wasUnknownSearchHidden && hasOrphan);
  // Links are read now: an owner's handles may exist only after it was remembered.
  final rememberedOwners = <Object>[
    for (final owner in ownerLinks.keys)
      if (isHideRemoved || maskedOwners.contains(owner) || (_isRemembered[owner] ?? false)) owner,
  ];
  for (final owner in rememberedOwners) {
    _isRemembered[owner] = true;
    maskedLinks.addAll(ownerLinks[owner]!);
  }
  // Kept until no RawMagnifier is left: Flutter's magnifier outlives its owner while it animates out.
  _isMagnifierLatched =
      (_isMagnifierLatched || isHideRemoved || isAnyHidden || _hadRememberedOwners || rememberedOwners.isNotEmpty) &&
      magnifiers.isNotEmpty;
  _hadRememberedOwners = rememberedOwners.isNotEmpty;
  if (_isMagnifierLatched) {
    for (final magnifier in magnifiers) {
      final overlay = magnifier.findAncestorStateOfType<OverlayState>()?.context.findRenderObject();
      _hideNearestBoundary(overlay ?? magnifier.findRenderObject(), root, hidden);
    }
  }
  // With nothing private, no follower can be masked, whatever pushed its layer, and a link change cannot expose
  // anything in a pending image. A hide that is enabled or attached later changes the mask revision instead.
  final isAnyPrivate =
      isAnyHidden || hasHiddenHide || _isMagnifierLatched || maskedLinks.isNotEmpty || hidden.masks.isNotEmpty;
  if (!isAnyPrivate) {
    hidden.trackedFollowers = null;
    return;
  }
  hidden.trackedFollowers = {for (final (_, layer) in followers) ?layer};
  for (final (follower, layer) in followers) {
    if (layer != null || !follower.attached || follower.runtimeType != RenderFollowerLayer) continue;
    ((hidden.unpaintedFollowers ??= <LayerLink, List<RenderFollowerLayer>>{})[follower.link] ??=
            <RenderFollowerLayer>[])
        .add(follower);
  }
  if (history != null) {
    for (final (follower, layer) in followers) {
      history.watchFollower(follower, layer);
    }
    for (final target in followedTargets) {
      history.watchHiddenTarget(target);
    }
  }
  if (followers.isNotEmpty) {
    _hideFollowers(followers, maskedLinks, onMasked, hidden);
    if (history != null && hidden.maskedFollowers.isNotEmpty) {
      for (final (follower, layer) in followers) {
        if (!hidden.maskedFollowers.contains(follower)) continue;
        history.watchProtected(follower);
        if (layer != null) history.omitFollower(layer);
      }
    }
  }
}

/// A [Hero] flies from one page to another in the Navigator's Overlay, outside every hide around it. The developer may
/// not know of it: a `FloatingActionButton`, a `SnackBar`, a `MaterialBanner` and the Cupertino navigation bars build
/// one themselves. The flying copy is built from either page's Hero (a custom shuttle can show both), so while one flies
/// that may come from a Hero below a hidden hide or a private follower, the repaint boundary of the outermost
/// Navigator's Overlay is masked. A hide inside the Hero, with none around it, flies along and masks only itself.
///
/// The copies in the Overlay tell whether anything flies: a Hero can keep its placeholder long after its flight, and a
/// copy can outlive both Heroes (their pages were removed or covered at once) and even its animation. A copy that no pair
/// of public Heroes explains may therefore be private.
void _hideFlights(
  List<NavigatorState> navigators,
  List<_WalkedHero> heroes,
  void Function(RenderObject? overlay) hide, {
  required void Function(VoidCallback mask, List<RenderFollowerLayer> followers) whenMasked,
}) {
  for (final navigator in navigators) {
    final copies = _countFlyingCopies(navigator);
    if (copies == 0) continue;
    final outermost = navigator.context.findRootAncestorStateOfType<NavigatorState>() ?? navigator;
    void mask() => hide(outermost.overlay?.context.findRenderObject());
    // Heroes of nested Navigators fly here too.
    final tagged = <Object, List<_WalkedHero>>{};
    for (final hero in heroes) {
      if (_isBelow(hero.element, navigator)) (tagged[hero.tag] ??= <_WalkedHero>[]).add(hero);
    }
    var publicPairs = 0;
    var isPrivate = false;
    for (final group in tagged.values) {
      final flying = group.where((hero) => !_isAtRest(hero.element)).toList();
      if (flying.isEmpty) continue;
      final shown = flying.where((hero) => _isShownBy(navigator, hero.element)).toList();
      if (group.any((hero) => hero.isHidden)) {
        isPrivate = true;
      } else if (shown.length > 1 && _isOnTopPage(shown.last.element, navigator)) {
        // Heroes of a nested Navigator can fly in its own Overlay. Pages below keep their placeholders, also translucent
        // ones. A flight has one of its Heroes on the top page.
        publicPairs++;
      }
      for (final hero in group) {
        final followers = hero.followers;
        if (followers != null) whenMasked(mask, followers);
      }
    }
    if (isPrivate || copies > publicPairs) mask();
  }
}

/// Whether the page of [hero] is in the scene: the outermost repaint boundary between it and the Overlay of [navigator]
/// has an attached layer. Those below it can be detached while a page transition draws the page from an image.
bool _isPagePainted(Element hero, NavigatorState navigator) {
  final overlay = navigator.overlay?.context.findRenderObject();
  RenderObject? boundary;
  for (var object = hero.findRenderObject(); object != null && !identical(object, overlay); object = object.parent) {
    if (object.isRepaintBoundary) boundary = object;
  }
  // ignore: invalid_use_of_protected_member
  return boundary == null || (boundary.layer?.attached ?? false);
}

bool _isShownBy(NavigatorState navigator, Element hero) =>
    identical(hero.findAncestorStateOfType<NavigatorState>(), navigator) && _isPagePainted(hero, navigator);

/// Whether [hero] is on the current page of [navigator] or on one above it that is leaving.
bool _isOnTopPage(Element hero, NavigatorState navigator) {
  Route<dynamic>? current;
  // Pops nothing: the first route asked for is the current one.
  navigator.popUntil((route) {
    current = route;
    return true;
  });
  final route = current;
  final page = route is ModalRoute<dynamic> ? route.subtreeContext : null;
  final overlay = navigator.overlay?.context;
  if (page == null || overlay == null) return false;
  // The entry of the Overlay that shows [context]: the child of its only element with many children.
  Element? entryOf(BuildContext context) {
    Element? entry;
    var below = context as Element;
    context.visitAncestorElements((ancestor) {
      if (identical(ancestor, overlay)) return false;
      if (ancestor is MultiChildRenderObjectElement) entry = below;
      below = ancestor;
      return true;
    });
    return entry;
  }

  final pageEntry = entryOf(page);
  final heroEntry = entryOf(hero);
  var isPageSeen = false;
  var isOnTop = false;
  void visit(Element element) {
    if (element is! MultiChildRenderObjectElement) return element.visitChildren(visit);
    element.visitChildren((entry) {
      if (identical(entry, pageEntry)) isPageSeen = true;
      if (identical(entry, heroEntry)) isOnTop = isPageSeen;
    });
  }

  overlay.visitChildElements(visit);
  return isOnTop;
}

bool _isBelow(Element element, NavigatorState navigator) {
  var isBelow = false;
  element.visitAncestorElements((ancestor) => !(isBelow = identical(ancestor, navigator.context)));
  return isBelow;
}

/// Whether a [Hero] shows its child in place. Anything but the widgets it builds then counts as a flight, also what a
/// `placeholderBuilder` returns.
bool _isAtRest(Element hero) {
  Element? child;
  hero.visitChildren((element) => child = element);
  final box = child?.widget;
  if (box is! SizedBox || box.width != null || box.height != null) return false;
  final content = box.child;
  return content is Offstage && !content.offstage;
}

/// The entries in the Overlay of [navigator] built like a Hero's flying copy: an [AnimatedBuilder] that places it, then
/// [Positioned], [IgnorePointer] and [FadeTransition]. An app's entry of the same shape only masks more.
int _countFlyingCopies(NavigatorState navigator) {
  var copies = 0;
  void visitEntry(Element element) {
    if (element.widget is! AnimatedBuilder) {
      // Each entry wraps what it shows in a few widgets of one child; a page's own content starts far below them.
      if (element is! RenderObjectElement) element.visitChildren(visitEntry);
      return;
    }
    element.visitChildren((placed) {
      final positioned = placed.widget;
      final ignoring = positioned is Positioned ? positioned.child : null;
      if (ignoring is IgnorePointer && ignoring.child is FadeTransition) copies++;
    });
  }

  void visitOverlay(Element element) {
    if (element is MultiChildRenderObjectElement) {
      element.visitChildren(visitEntry);
    } else {
      element.visitChildren(visitOverlay);
    }
  }

  navigator.overlay?.context.visitChildElements(visitOverlay);
  return copies;
}

/// A [Hero] found by the walk: whether a hidden hide is around it, else the followers around it, if any.
class _WalkedHero {
  _WalkedHero(this.element, this.tag, {required this.isHidden, required this.followers});

  final Element element;
  final Object tag;
  final bool isHidden;
  final List<RenderFollowerLayer>? followers;
}

/// Flutter keeps a selection across the frames that disable or remove its hide, and a field can be moved out of a hide
/// with its selection, so the toolbar, handles and magnifier can show the old selection at any later time. A field (its
/// [RenderEditable]) or region (its [SelectableRegionState]) seen masked is therefore remembered for as long as it
/// exists, whatever capture root it is in later: its current toolbar and handle links are left out of every capture and
/// Flutter's own magnifiers ([RawMagnifier]) are masked, also after `hide` is switched off (privacy over fidelity). A
/// custom magnifier configuration is masked only while its field or region is hidden. After an enabled hide was removed
/// or disabled, all fields and regions present at the next capture are remembered the same way.
final Expando<bool> _isRemembered = Expando<bool>();

/// The search fields (each its [RenderEditable]) of views whose `SearchAnchor` was seen hidden.
final Expando<bool> _isHiddenSearch = Expando<bool>();

/// Whether the last capture of a root saw a hidden `SearchAnchor` whose controller nothing shows, or a field that can
/// still be of the view it opened.
final Expando<bool> _wasUnknownSearchHidden = Expando<bool>();

/// The controllers of the `SearchAnchor`s seen hidden.
final Expando<bool> _isHiddenAnchor = Expando<bool>();

/// [hiddenHideRemovals] seen by the last capture of each root.
final Expando<int> _seenHiddenRemovals = Expando<int>();

/// A [RawMagnifier] (Flutter's own magnifiers) masked while an enabled hide or a remembered owner existed, in this
/// capture or the one before, stays masked until a capture finds none: it animates out after its owner is gone. Like
/// the magnifier and its Overlay, this does not depend on the capture root.
bool _isMagnifierLatched = false;
bool _hadRememberedOwners = false;

/// A [SelectableRegion] being walked: its toolbar link and whether its selection UI is masked.
class _Region {
  _Region(this.parent);

  final _Region? parent;
  LayerLink? toolbarLink;
  List<RenderFollowerLayer>? followers;
  bool isMasked = false;
}

/// Gives an empty mask to every follower of [maskedLinks] or of a leader inside a masked layer, and masks what such a
/// follower shows through an `OverlayPortal` at its nearest repaint boundary. Repeated until nothing changes, because
/// each mask can contain further leaders.
void _hideFollowers(
  List<(RenderFollowerLayer, FollowerLayer?)> followers,
  Set<LayerLink> maskedLinks,
  Map<RenderFollowerLayer, List<VoidCallback>> onMasked,
  RetrecHiddenLayers hidden,
) {
  bool isMasked(LayerLink link) => maskedLinks.contains(link) || _isInMaskedLayer(link.leader, hidden);

  var isChanged = true;
  while (isChanged) {
    isChanged = false;
    for (final (follower, layer) in followers) {
      if (hidden.maskedFollowers.contains(follower)) continue;
      // The render object can already have its next link while the retained layer still shows the previous one.
      if (isMasked(follower.link) || (layer != null && !identical(layer.link, follower.link) && isMasked(layer.link))) {
        hidden.maskedFollowers.add(follower);
        if (layer != null) hidden.masks[layer] = Rect.zero;
        // Child targets, portals and selection UI can paint outside the follower.
        // Each follower propagates its masks once, even for cyclic links.
        final dependents = onMasked[follower];
        if (dependents != null) {
          for (final mask in dependents) {
            mask();
          }
        }
        isChanged = true;
      }
    }
  }
}

/// Whether [layer] (a leader) lies in a masked layer or below a follower layer the walk did not track. A custom
/// render object pushed such a follower: it can follow a private leader and carry every leader inside it along, also
/// outside the capture root, where the masker never rejects it. Tracking is null while nothing is private.
bool _isInMaskedLayer(Layer? layer, RetrecHiddenLayers hidden) {
  final tracked = hidden.trackedFollowers;
  for (Layer? current = layer; current != null; current = current.parent) {
    if (hidden.masks.containsKey(current)) return true;
    if (tracked != null && current is FollowerLayer && !tracked.contains(current)) return true;
  }
  return false;
}

/// The toolbar link of [editable]'s `EditableText`: the nearest leader above it.
LayerLink? _toolbarLink(RenderEditable editable) {
  for (RenderObject? parent = editable.parent; parent != null; parent = parent.parent) {
    if (parent is RenderLeaderLayer) return parent.link;
  }
  return null;
}

/// Whether [widget] is a `CupertinoTextField` of `cupertino_ui` or of the library bundled with Flutter (distinct types)
/// without a magnifier configuration of its own: its `EditableText` then gets its library's private stock one.
bool _isStockMagnifierCupertinoField(Widget widget) =>
    (widget is cupertino_ui.CupertinoTextField && widget.magnifierConfiguration == null) ||
    (widget is flutter_cupertino.CupertinoTextField && widget.magnifierConfiguration == null);

/// Whether [view] is a [RenderAndroidView] whose composited layer holds nothing but one [TextureLayer], directly or in
/// the clip it adds while the texture is larger than the view. A view that fell back to hybrid composition is replaced
/// by a render object with a [PlatformViewLayer], and a view without a texture paints nothing.
bool _isOnlyTexture(PlatformViewRenderBox view) {
  if (view is! RenderAndroidView || !view.isRepaintBoundary) return false;
  // ignore: invalid_use_of_protected_member
  final layer = view.layer;
  if (layer == null || !layer.attached) return false;
  var child = _onlyChild(layer);
  if (child != null && child.runtimeType == ClipRectLayer) child = _onlyChild(child as ClipRectLayer);
  return child != null && child.runtimeType == TextureLayer;
}

Layer? _onlyChild(ContainerLayer layer) {
  final child = layer.firstChild;
  return identical(child, layer.lastChild) ? child : null;
}

/// Masks the nearest repaint-boundary layer from [start] upwards (nothing before its first paint). A wide boundary
/// whose layer is detached (a covered route the Overlay does not paint) is in no scene, so it is not registered and
/// does not make the frame private. The layer decides, not the render object: a removed render object's layer can
/// still be composited. Once that layer is attached again, a pending capture sees a new wide mask and is discarded.
void _hideNearestBoundary(RenderObject? start, RenderRetrecRoot root, RetrecHiddenLayers hidden) {
  RenderObject? current = start;
  while (current != null && !current.isRepaintBoundary) {
    current = current.parent;
  }
  final boundary = current ?? root;
  // ignore: invalid_use_of_protected_member
  final layer = identical(boundary, root) ? root.captureLayer : boundary.layer;
  if (layer == null) return;
  final isHiddenByApp = (boundary is RenderRetrecHide && boundary.masksCapture) || _isInHiddenHide(boundary);
  if (!isHiddenByApp && !layer.attached && !identical(boundary, root)) return;
  hidden.masks[layer] = boundaryMaskRect(boundary);
  if (isHiddenByApp) return;
  hidden.wide.add(layer);
  if (!identical(boundary, root)) (hidden.wideBoundaries ??= <ContainerLayer, RenderObject>{})[layer] = boundary;
}

/// Whether [snapshot] provably painted its child live in the last frame, judged from the layer tree rather than from
/// its controller, which the app may switch off after the frame was painted and before the capture: at least one of the
/// child's outermost repaint boundaries has an attached layer. While a snapshot draws its image, its child is not
/// painted into the tree, so those layers are detached. Anything else (no boundary, only detached or never painted
/// ones) is uncertain, because the cached image may hold a child that was replaced since, and the snapshot is masked.
bool _isChildPaintedLive(RenderObject snapshot) {
  var isAnyAttached = false;
  void visit(RenderObject object) {
    if (isAnyAttached) return;
    if (!object.isRepaintBoundary) {
      object.visitChildren(visit);
      return;
    }
    // ignore: invalid_use_of_protected_member
    if (object.layer?.attached ?? false) isAnyAttached = true;
  }

  snapshot.visitChildren(visit);
  return isAnyAttached;
}
