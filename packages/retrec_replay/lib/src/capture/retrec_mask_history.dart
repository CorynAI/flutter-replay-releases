import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'retrec_hide.dart';
import 'retrec_root.dart';
import 'service/rgba/retrec_rgba_mask_painter_service.dart';

/// Whether [layer] is an [AnnotatedRegionLayer] that composites [child] elsewhere. Stock annotations leave children
/// in place for every value type. A subclass must report its placement through [ContainerLayer.applyTransform].
/// A non-identity transform makes the scene unsupported and invalidates a pending capture on this path.
bool isTransformingAnnotation(ContainerLayer layer, Layer child) {
  if (layer is! AnnotatedRegionLayer) return false;
  final probe = (_annotationProbe ?? Matrix4.identity())..setIdentity();
  _annotationProbe = null;
  try {
    layer.applyTransform(child, probe);
    return !probe.isIdentity();
  } finally {
    _annotationProbe = probe;
  }
}

// The slot stays empty during applyTransform so a reentrant call cannot reset the outer call's matrix.
Matrix4? _annotationProbe = Matrix4.identity();

/// One pending capture. The first scene already omits hidden content, including overflow and effects.
/// Only a change of position or clip of a known mask can be repaired on the returned pixels. A new policy can
/// affect content outside its rectangle (portals, followers, filters), so it invalidates the whole attempt.
final class RetrecMaskHistory {
  final int _policyAtStart = hideMaskRevision;
  late final _positions = <_MaskPosition>[];
  late final _union = <Rect>{};
  Size? _rootSize;
  Offset? _rootOrigin;
  bool _invalid = false;
  // Set by [discard]. Kept apart from [_invalid], which each check recomputes.
  bool _isDiscarded = false;
  bool _requiresStationaryMasks = false;
  int _positionRevision = 0;
  // What decides the shape that [_inRoot] last bounded, if its bounds alone do not.
  List<Object?>? _shape;
  // Whether a filter or projection on the path that [_inRoot] last followed can put the mask beyond its bounds.
  bool _isUnbounded = false;
  // Whether a hide or wide mask reached the image through an own layer whose effect is unknown ([_transformed]). Such
  // a layer can draw differently on any frame without a change this history reads ([checkDerivedPolicy]).
  bool _hasOpaquePlacement = false;

  List<_FollowerWatch>? _followers;
  List<(RenderLeaderLayer, LayerLink)>? _targets;
  Set<Object>? _protected;
  List<_WideMask>? _wide;
  Set<FollowerLayer>? _omitted;
  Map<Layer, Rect>? _sceneMasks;
  Map<int, _PlatformView>? _views;

  /// The root's layer for a watch registered after the first sample, which recorded nothing without an attached hide.
  /// Null if the root is not painted or its geometry is not finite.
  OffsetLayer? _watchedRoot(RenderRetrecRoot root, Offset? origin) {
    final layer = root.captureLayer;
    if (layer == null || !layer.attached || !root.hasSize) return null;
    if (_rootSize == null) {
      origin ??= root.localToGlobal(Offset.zero);
      if (!origin.isFinite || !root.size.isFinite) return null;
      _rootSize = root.size;
      _rootOrigin = origin;
    }
    return layer;
  }

  /// A wide mask (the boundary of an Overlay that shows a hidden portal, of a platform view, snapshot or magnifier)
  /// moves with its boundary, not with a hide. Its first position comes from the capture's own walk, in the frame of
  /// the first sample. Later walks only compare identities ([watchProtected]), so a new wide mask invalidates instead.
  void watchWideMasks(RenderRetrecRoot root, Map<ContainerLayer, RenderObject>? boundaries, {Offset? origin}) {
    if (boundaries == null || invalid) return;
    _invalid = true;
    final layer = _watchedRoot(root, origin);
    if (layer == null) return;
    final wide = [for (final MapEntry(:key, :value) in boundaries.entries) _WideMask(key, value)];
    if (_positions.length + wide.length > _maxEntries || !_sampleWide(wide, layer, isFirst: true)) return;
    _wide = wide;
    _invalid = false;
  }

  /// The [PlatformViewLayer]s that the capture's scene drew black ([layers]) and no wide mask follows: a render object
  /// other than a [PlatformViewRenderBox] pushed them. Each paint replaces such a layer, so a view is followed by its
  /// id: frames produced meanwhile locate it again ([locatePlatformViews]). Two layers of one id are ambiguous.
  void watchPlatformViews(RenderRetrecRoot root, List<PlatformViewLayer> layers, {Offset? origin}) {
    if (layers.isEmpty || invalid) return;
    _invalid = true;
    final rootLayer = _watchedRoot(root, origin);
    if (rootLayer == null || _positions.length + (_wide?.length ?? 0) + layers.length > _maxEntries) return;
    final views = <int, _PlatformView>{};
    for (final layer in layers) {
      final view = _PlatformView();
      if (!identical(views.putIfAbsent(layer.viewId, () => view), view)) return;
      if (!_placeView(view, layer, rootLayer, isFirst: true)) return;
    }
    _views = views;
    _invalid = false;
  }

  /// Places each watched view in a frame produced meanwhile. [layers] are the platform-view layers that its scene
  /// would draw (`resolvePendingPolicy`). A view the capture did not draw, a second layer of one id or a placement
  /// that cannot be repaired discards the attempt: what it covered while the capture waited is unknown. A view no
  /// longer drawn has no position. Layers change only in a frame, so samples after a wait need not locate them: they
  /// only place each view's layer found last again ([_sampleViews]).
  void locatePlatformViews(OffsetLayer root, List<PlatformViewLayer> layers) {
    final views = _views;
    if (views == null) {
      if (layers.isNotEmpty) discard();
      return;
    }
    final found = <int>{};
    for (final layer in layers) {
      final view = views[layer.viewId];
      // The masker rejects a subclass, whose drawing is unknown.
      if (view == null || layer.runtimeType != PlatformViewLayer || !found.add(layer.viewId)) return discard();
      if (!_placeView(view, layer, root, isFirst: false)) return discard();
    }
    for (final MapEntry(:key, :value) in views.entries) {
      if (found.contains(key)) continue;
      value.layer = null;
      if (!_place(value, null, isFirst: false)) return discard();
    }
  }

  /// [PlatformViewLayer.rect] is in the coordinates of the layer's parent, like the mask of a boundary with no offset.
  bool _placeView(_PlatformView view, PlatformViewLayer layer, OffsetLayer root, {required bool isFirst}) {
    view.layer = layer;
    final rect = _inRoot(layer, root, layer.rect, isFirst: isFirst);
    return (rect == null || rect.isFinite) && _place(view, rect, isFirst: isFirst);
  }

  /// Like an explicit or wide mask, a view moves between frames when an ancestor of its layer does (a post-frame offset
  /// or transform). Only the layer found last is placed again, walking up from it, without searching the tree. A
  /// detached one was replaced or removed: by a frame, whose [locatePlatformViews] places the view right after this
  /// sample, or by app code, while the engine keeps showing the placement already recorded until a frame does. An
  /// unknown ancestor discards and a placement that is not finite invalidates, as for any other mask.
  bool _sampleViews(Map<int, _PlatformView> views, OffsetLayer root) {
    for (final view in views.values) {
      final layer = view.layer;
      if (layer != null && layer.attached && !_placeView(view, layer, root, isFirst: false)) return false;
    }
    return true;
  }

  /// Identities only. A GlobalKey can move an existing element across a privacy boundary
  /// without changing the boundary's flag, position or size. Its old pixels may be anywhere.
  void watchProtected(Object object) => (_protected ??= Set<Object>.identity()).add(object);

  /// Re-resolve on intervening frames, also when nothing was masked at the start: a platform view or snapshot
  /// becomes a mask without a hide. Between frames, sample() checks the policy revision, geometry and individual links.
  /// An own layer of unknown type (the custom boundary of a wide mask, or a layer that a hide's subclass composites
  /// in) can change how it draws on any frame without changing its layout. Once a sample placed such a layer on the
  /// image ([_hasOpaquePlacement]), discard on that frame. Outside this root, below an omitted follower or below a
  /// layer the capture's scene masked, it puts nothing on the image.
  /// Between frames, [_sampleWide] and [sample] also detect changes to such a layer's offset, bounds and placement.
  void checkDerivedPolicy(void Function() resolve) {
    final previous = _protected;
    if (invalid) return;
    if (_hasOpaquePlacement) {
      discard();
      return;
    }
    _invalid = true;
    // Refresh the watches too. A newly mounted offstage target can be relinked
    // after this frame, before the next asynchronous completion.
    _followers?.clear();
    _targets?.clear();
    _protected = null;
    resolve();
    final current = _protected;
    _invalid = previous == null
        ? current != null
        : current == null || current.length != previous.length || !current.containsAll(previous);
  }

  // Links can move content in or out of a mask without changing the hide widget itself.
  void watchFollower(RenderFollowerLayer follower, FollowerLayer? layer) {
    (_followers ??= []).add(_FollowerWatch(follower, layer));
  }

  void watchHiddenTarget(RenderLeaderLayer target) {
    (_targets ??= []).add((target, target.link));
  }

  /// A follower layer left out of the capture puts nothing on the image, so a mask inside it has no position there: a
  /// black box would show the geometry the omission hides, and a filter there moves no captured pixel. The capture's
  /// walk registers omissions before the first sample. Ending the omission changes the policy or a watched link.
  /// The same holds below any other layer the capture's scene masked ([_isSceneMask]).
  void omitFollower(FollowerLayer layer) => (_omitted ??= Set<FollowerLayer>.identity()).add(layer);

  /// A frame produced meanwhile showed what the capture's scene would have rejected. Unlike a watched change, this
  /// stays invalid when a later frame no longer shows it.
  void discard() => _isDiscarded = true;

  bool get invalid =>
      _invalid || _isDiscarded || hideMaskRevision != _policyAtStart || (moved && _requiresStationaryMasks);

  /// A backdrop filter in the scene may have copied what a mask covers only after it moves to
  /// where no recorded position reaches. Any movement then invalidates the attempt. A filter or projection on a mask's
  /// own path only moves that mask's pixels, so it stops only that mask from moving (see [_place]).
  void requireStationaryMasks() => _requiresStationaryMasks = true;

  /// Latch changes on intervening frames and at each asynchronous boundary, including a relink
  /// that has reached a render object but has not yet been painted.
  bool checkLinks() {
    if (invalid) return false;
    final followers = _followers;
    if (followers == null) return true;
    _invalid = true;
    for (final follower in followers) {
      if (!follower.isUnchanged(_omitted)) return false;
    }
    final targets = _targets;
    if (targets != null) {
      for (final (target, link) in targets) {
        if (!target.attached || !identical(target.link, link)) return false;
      }
    }
    _invalid = false;
    return true;
  }

  bool get moved => _positionRevision != 0;

  // Match the native union history bound. A partial history must never authorize a frame.
  static const _maxEntries = 16384;

  /// Sample each composited frame, even when the mask eventually returns to the starting position.
  /// Only registered boundaries are needed for geometry.
  void sample(RenderRetrecRoot root, {Offset? origin, Map<Layer, Rect>? sceneMasks}) {
    _sceneMasks ??= sceneMasks;
    _pathSnapshots?.clear();
    _pathComparisons?.clear();
    final wide = _wide;
    if (!checkLinks() || (attachedCaptureHides.isEmpty && wide == null && _views == null)) return;
    _invalid = true;
    final layer = root.captureLayer;
    if (layer == null || !layer.attached || !root.hasSize) return;
    final first = _rootSize == null;
    origin ??= root.localToGlobal(Offset.zero);
    if (!origin.isFinite || !root.size.isFinite) return;
    if (first) {
      _rootSize = root.size;
      _rootOrigin = origin;
      // Attaching, detaching or enabling a hide invalidates the policy. Until then this list is complete.
      for (final hide in attachedCaptureHides) {
        if (!hide.masksCapture) continue;
        if (_positions.length >= _maxEntries) return;
        _positions.add(_MaskPosition(hide));
      }
    } else if (_rootSize != root.size || _rootOrigin != origin) {
      return;
    }
    for (final position in _positions) {
      final hide = position.hide;
      final boundary = hide.captureLayer;
      Rect? rect;
      if (!hide.masksCapture) return;
      if (boundary != null && boundary.attached) {
        // A subclass can composite the hide in a layer of another type (updateCompositedLayer). Like an unknown wide
        // boundary, its addToScene can draw the hide elsewhere without changing anything this walk reads. Track its
        // whole placement, so any change (also of attachment) discards, and _transformed marks one that reaches the
        // image, so the next frame discards ([checkDerivedPolicy]). A stock OffsetLayer costs one comparison.
        final type = boundary.runtimeType;
        final isOpaque = type != OffsetLayer && !_boundaryLayers.contains(type);
        rect = _inRoot(boundary, layer, hide.captureMaskRect, isFirst: first, isOpaque: isOpaque);
        if (rect != null && !rect.isFinite) return;
      }
      if (!_place(position, rect, isFirst: first)) return;
    }
    if (wide != null && !_sampleWide(wide, layer)) return;
    final views = _views;
    if (views != null && !_sampleViews(views, layer)) return;
    _invalid = false;
  }

  /// A wide mask has no rectangle outside this root. An attached layer whose boundary is gone cannot be placed.
  /// An unknown boundary can move pixels beyond its bounds, even into view from outside a clip. Keep the whole
  /// placement so any change invalidates the image.
  bool _sampleWide(List<_WideMask> wide, OffsetLayer root, {bool isFirst = false}) {
    for (final mask in wide) {
      Rect? rect;
      final layer = mask.layer;
      if (layer.attached) {
        if (!mask.boundary.attached) return false;
        final isOpaque = !_boundaryLayers.contains(layer.runtimeType);
        rect = _inRoot(layer, root, boundaryMaskRect(mask.boundary), isFirst: isFirst, isOpaque: isOpaque);
        if (rect != null && !rect.isFinite) return false;
      }
      if (!_place(mask, rect, isFirst: isFirst)) return false;
    }
    return true;
  }

  /// A turn, skew or clip can change the shape within the same bounds, so a change of shape is a move too.
  /// Under a filter or projection the bounds need not cover the mask's pixels. Such a mask that stays where it was
  /// needs no repair. A move into, within or out of such a path cannot be repaired and discards the attempt.
  /// Other masks keep their own repair.
  bool _place(_Placement mask, Rect? rect, {required bool isFirst}) {
    final shape = rect == null ? null : _shape;
    final isUnbounded = rect != null && _isUnbounded;
    final previous = mask.rect;
    final wasUnbounded = mask.isUnbounded;
    final isSame = previous == rect && wasUnbounded == isUnbounded && _isSameShape(mask.shape, shape);
    mask
      ..rect = rect
      ..shape = shape
      ..isUnbounded = isUnbounded;
    return isSame || isFirst || _move(previous, rect, isCovered: !wasUnbounded && !isUnbounded);
  }

  /// Compare path snapshots by area. An equivalent repaint should still allow an unchanged-frame skip.
  bool _isSameShape(List<Object?>? a, List<Object?>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x != y && !(x is ui.Path && y is ui.Path && _isSamePath(x, y))) return false;
    }
    return true;
  }

  // A custom render layer can reuse a mutable Path and change its area without changing its bounds.
  // Share one copy per path per sample. Masks under the same nested or shared clips repeat the same pairs of copies,
  // so compare each pair once per sample. Copies are never mutated, so a pair's result cannot change.
  Map<ui.Path, ui.Path>? _pathSnapshots;
  Map<(ui.Path, ui.Path), bool>? _pathComparisons;

  bool _isSamePath(ui.Path a, ui.Path b) => (_pathComparisons ??= {})[(a, b)] ??= _hasSameArea(a, b);

  static bool _hasSameArea(ui.Path a, ui.Path b) {
    if (a.getBounds() != b.getBounds()) return false;
    try {
      return ui.Path.combine(ui.PathOperation.xor, a, b).getBounds().isEmpty;
    } on StateError {
      return false;
    }
  }

  /// Records a change of position after the first sample; false if the rectangles do not cover it ([isCovered]) or
  /// once the history exceeds its bound.
  bool _move(Rect? previous, Rect? rect, {required bool isCovered}) {
    _positionRevision++;
    if (!isCovered) return false;
    // Scrolling usually moves overlapping masks along one axis. Their union is a single rectangle.
    if (previous != null &&
        rect != null &&
        previous.overlaps(rect) &&
        ((previous.top == rect.top && previous.bottom == rect.bottom) ||
            (previous.left == rect.left && previous.right == rect.right))) {
      _union.add(previous.expandToInclude(rect));
    } else {
      if (previous != null) _union.add(previous);
      if (rect != null) _union.add(rect);
    }
    return _positions.length + (_wide?.length ?? 0) + (_views?.length ?? 0) + _union.length <= _maxEntries;
  }

  // Match the containers replayed by RetrecSceneMasker. An annotation's runtime type includes its value type,
  // so check its placement separately in _knownAncestor.
  static const _knownAncestors = <Type>{
    ContainerLayer,
    TransformLayer,
    LeaderLayer,
    FollowerLayer,
    OpacityLayer,
    ClipRRectLayer,
    ClipRSuperellipseLayer,
    ClipPathLayer,
    ColorFilterLayer,
    ImageFilterLayer,
    BackdropFilterLayer,
    ShaderMaskLayer,
  };

  static bool _knownAncestor(ContainerLayer layer, Layer child) {
    final type = layer.runtimeType;
    return type == OffsetLayer ||
        type == ClipRectLayer ||
        _knownAncestors.contains(type) ||
        (layer is AnnotatedRegionLayer && !isTransformingAnnotation(layer, child));
  }

  // Own layers of repaint boundaries, wide masks and hides alike, whose placement _inRoot can track using public fields.
  static const _boundaryLayers = <Type>{OffsetLayer, OpacityLayer, TransformLayer, ImageFilterLayer};

  /// Whether the capture's scene replaced [layer] by its mask (`sceneMasks` of the first sample). The masker never
  /// adds such a layer's subtree, overflow included, so nothing below it reaches the image: a mask there has no
  /// position, like one below an omitted follower. A black box would show geometry that the outer mask hides, and a
  /// filter or projection there moves no captured pixel. Every later frame omits that subtree too while this history
  /// is valid: unmasking it changes the policy (a hide), the protected layers (a wide mask) or a watched link (a
  /// follower). The outer mask's own placement is sampled on its own path (a hide or a wide boundary), or covers the
  /// whole image (the root). The placed layer itself never counts.
  bool _isSceneMask(Layer layer) => _sceneMasks?.containsKey(layer) ?? false;

  /// Whether nothing below [parent] reaches the image: the capture's scene masked it ([_isSceneMask]) or it is an
  /// omitted follower ([_isOmitted]). Reads only this history and public fields of stock layers, so no app code runs.
  bool _omitsBelow(ContainerLayer parent) =>
      _isSceneMask(parent) || (parent.runtimeType == FollowerLayer && _isOmitted(parent as FollowerLayer));

  /// Whether the ancestors of [layer] reach [root] with none of them omitting what is below ([_omitsBelow]).
  bool _reachesImage(Layer layer, OffsetLayer root) {
    for (var current = layer; !identical(current, root);) {
      final parent = current.parent;
      if (parent == null || _omitsBelow(parent)) return false;
      current = parent;
    }
    return true;
  }

  /// Layer coordinates include composited offsets and follower transforms. The capture starts at
  /// the root's children, so the root's own offset must be excluded. The result is a rectangle covering
  /// the part of the mask that the clips between it and the root let through, or null if they let
  /// nothing through or a layer on the way was masked in the capture's scene ([_isSceneMask]). [_shape] holds
  /// what decides the exact part within it. Under a filter or projection, also the layer's own, the rectangle need
  /// not cover ([_isUnbounded]), so any move of that mask discards the attempt. [isOpaque] marks the layer's own
  /// effect as unknown, which counts as such a filter. A [PlatformViewLayer] has no offset: [rect] is its own, in its
  /// parent's coordinates.
  Rect? _inRoot(Layer layer, OffsetLayer root, Rect rect, {required bool isFirst, bool isOpaque = false}) {
    _shape = null;
    _isUnbounded = false;
    // An unknown custom boundary may paint overflow even from an empty rect, so keep tracking its offset.
    if ((layer is! OffsetLayer && layer is! PlatformViewLayer) || (rect.isEmpty && !isOpaque)) return null;
    // A boundary's own transform or filter (ImageFiltered is itself a repaint boundary) applies to its mask as well.
    if (isOpaque || layer is TransformLayer || layer is ImageFilterLayer) {
      return _transformed(layer, root, rect, isFirst: isFirst, isOpaque: isOpaque);
    }
    // Ordinary repaint boundaries and clips require only translations. Allocate a matrix only for transformed or
    // filtered paths.
    final own = _ownOffset(layer);
    var dx = own.dx;
    var dy = own.dy;
    // The bounds of the clips so far, in the current ancestor's coordinates.
    var clipLeft = double.negativeInfinity;
    var clipTop = double.negativeInfinity;
    var clipRight = double.infinity;
    var clipBottom = double.infinity;
    // Clips that are not rectangles, each followed by its offset to the next one or to the root. That places them in
    // the root independently of the layers below them.
    List<Object?>? shape;
    var shiftX = 0.0;
    var shiftY = 0.0;
    // Whether the rest of the path is known to reach the image ([_reachesImage]).
    var reachesImage = false;
    Layer child = layer;
    for (var parent = layer.parent; parent != null; child = parent, parent = parent.parent) {
      // Also a masked root, which the scene draws as one black rectangle over the whole image.
      if (_isSceneMask(parent)) return null;
      if (identical(parent, root)) {
        final visible = Rect.fromLTRB(
          math.max(rect.left + dx, clipLeft),
          math.max(rect.top + dy, clipTop),
          math.min(rect.right + dx, clipRight),
          math.min(rect.bottom + dy, clipBottom),
        );
        if (visible.isEmpty && visible.isFinite) return null;
        _shape = shape?..add(Offset(shiftX, shiftY));
        return visible;
      }
      // A custom annotation's applyTransform is app code, which the masker never runs below a masked layer or an
      // omitted follower. Like [_transformed], check the rest of the path first: there the mask has no position, and
      // an annotation that throws must not fail the capture. Otherwise the walk and its geometry stay as they are.
      if (!reachesImage && parent is AnnotatedRegionLayer) {
        if (!_reachesImage(parent, root)) return null;
        reachesImage = true;
      }
      if (parent is TransformLayer ||
          parent is FollowerLayer ||
          parent is ImageFilterLayer ||
          !_knownAncestor(parent, child)) {
        return _transformed(layer, root, rect, isFirst: isFirst);
      }
      final Offset offset;
      if (parent is OffsetLayer) {
        offset = parent.offset;
      } else if (parent is LeaderLayer) {
        offset = parent.offset;
      } else {
        final clip = _clipBounds(parent);
        if (clip == null) continue;
        clipLeft = math.max(clipLeft, clip.left);
        clipTop = math.max(clipTop, clip.top);
        clipRight = math.min(clipRight, clip.right);
        clipBottom = math.min(clipBottom, clip.bottom);
        final exact = _clipShape(parent);
        if (exact == null) continue;
        final behavior = _clipBehavior(parent);
        shape = shape == null
            ? <Object?>[exact, behavior]
            : (shape
                ..add(Offset(shiftX, shiftY))
                ..add(exact)
                ..add(behavior));
        shiftX = 0;
        shiftY = 0;
        continue;
      }
      dx += offset.dx;
      dy += offset.dy;
      clipLeft += offset.dx;
      clipTop += offset.dy;
      clipRight += offset.dx;
      clipBottom += offset.dy;
      shiftX += offset.dx;
      shiftY += offset.dy;
    }
    return null;
  }

  /// The bounds of a clip layer's clip. A clip layer without a clip is left out, which only widens the result.
  static Rect? _clipBounds(Layer layer) => switch (layer) {
    ClipRectLayer(:final clipRect) => clipRect,
    ClipRRectLayer(:final clipRRect) => clipRRect?.outerRect,
    ClipRSuperellipseLayer(:final clipRSuperellipse) => clipRSuperellipse?.outerRect,
    ClipPathLayer(:final clipPath) => clipPath?.getBounds(),
    _ => null,
  };

  /// What else decides the clip within its bounds. Anti-aliasing changes the pixels along an edge that falls within
  /// a pixel, so only a hard-edged rectangle is whole in its bounds.
  Object? _clipShape(Layer layer) => switch (layer) {
    ClipRectLayer(:final clipRect, :final clipBehavior) => clipBehavior == Clip.hardEdge ? null : clipRect,
    ClipRRectLayer(:final clipRRect) => clipRRect,
    ClipRSuperellipseLayer(:final clipRSuperellipse) => clipRSuperellipse,
    ClipPathLayer(clipPath: final path?) => (_pathSnapshots ??= Map.identity()).putIfAbsent(
      path,
      () => ui.Path.from(path),
    ),
    _ => null,
  };

  static Clip? _clipBehavior(Layer layer) => switch (layer) {
    ClipRectLayer(:final clipBehavior) ||
    ClipRRectLayer(:final clipBehavior) ||
    ClipRSuperellipseLayer(:final clipBehavior) ||
    ClipPathLayer(:final clipBehavior) => clipBehavior,
    _ => null,
  };

  static bool _isAxisAligned(Float64List m) => m[1] == 0 && m[4] == 0 && m[3] == 0 && m[7] == 0 && m[15] == 1;

  static Offset _ownOffset(Layer layer) => layer is OffsetLayer ? layer.offset : Offset.zero;

  Rect? _transformed(Layer layer, OffsetLayer root, Rect rect, {required bool isFirst, bool isOpaque = false}) {
    final path = <Layer>[layer];
    while (!identical(path.last, root)) {
      final parent = path.last.parent;
      // Below a layer the scene masked (also the root) or an omitted follower, nothing reaches the image.
      if (parent == null || _omitsBelow(parent)) return null;
      path.add(parent);
    }
    final transform = Matrix4.identity();
    List<Object?>? shape;
    // The bounds of the clips so far, in the root's coordinates.
    Rect? clips;
    // Only a rectangle that stays one is whole in its bounds. Those bounds count only where [clips] does not apply.
    List<Rect>? rectClips;
    var isFiltered = false;
    var isProjective = false;
    for (var i = path.length - 2; i > 0; i--) {
      final parent = path[i] as ContainerLayer;
      // Only a path reaching this root outside omitted followers and masked layers needs coverage. The initial scene
      // reports unsupported layers itself. On later samples even a temporary unknown placement invalidates the image.
      // An unknown layer above a masked one on this path moves that mask too: its own path discards ([_isSceneMask]).
      if (!_knownAncestor(parent, path[i - 1])) {
        if (!isFirst) discard();
        return null;
      }
      if (parent is TransformLayer) {
        // applyTransform can still use the matrix cached by the previous addToScene.
        // Use the same current offset and matrix as RetrecSceneMasker.
        final matrix = parent.transform;
        if (matrix == null) throw StateError('TransformLayer without transform');
        transform
          ..translateByDouble(parent.offset.dx, parent.offset.dy, 0, 1)
          ..multiply(matrix);
      } else {
        final clip = _clipBounds(parent);
        if (clip != null) {
          // The projected bounds of a clip that crosses the camera plane need not cover what it lets through.
          final s = transform.storage;
          if (s[3] != 0 || s[7] != 0 || s[15] != 1) isProjective = true;
          final inRoot = MatrixUtils.transformRect(transform, clip);
          clips = clips == null ? inRoot : clips.intersect(inRoot);
          final exact = _clipShape(parent) ?? (_isAxisAligned(transform.storage) ? null : clip);
          if (exact != null) {
            (shape ??= [])
              ..add(exact)
              ..add(_clipBehavior(parent))
              ..add(transform.clone());
          } else {
            (rectClips ??= []).add(inRoot);
          }
        }
        parent.applyTransform(path[i - 1], transform);
        // A filter can move pixels without changing any layer geometry (Transform.filterQuality turns
        // with a matrix filter). Any change of a filter or of where it applies is a move.
        if (parent is ImageFilterLayer) {
          isFiltered = true;
          (shape ??= [])
            ..add(parent.imageFilter)
            ..add(transform.clone());
        }
      }
    }
    // The masker draws a masked layer without its own effect, but what it hides was on screen with that effect.
    final own = _ownOffset(layer);
    var local = rect.shift(own);
    if (layer is TransformLayer) {
      final matrix = layer.transform;
      if (matrix == null) throw StateError('TransformLayer without transform');
      transform
        ..translateByDouble(layer.offset.dx, layer.offset.dy, 0, 1)
        ..multiply(matrix);
      local = rect;
    } else if (layer is ImageFilterLayer) {
      transform.translateByDouble(layer.offset.dx, layer.offset.dy, 0, 1);
      local = rect;
      isFiltered = true;
      (shape ??= [])
        ..add(layer.imageFilter)
        ..add(transform.clone());
    } else if (isOpaque) {
      transform.translateByDouble(own.dx, own.dy, 0, 1);
      local = rect;
    }
    // Keep the local offset and bounds. An ancestor can cancel a change in the combined matrix while a custom
    // boundary still draws its children elsewhere. The early returns above left out a path outside this root, through
    // an omitted follower or through a masked layer, so this one can reach the image: the next frame
    // discards ([checkDerivedPolicy]).
    if (isOpaque) {
      isFiltered = true;
      _hasOpaquePlacement = true;
      (shape ??= []).addAll([own, rect, transform.clone()]);
    }
    // A projective transform can cross the camera plane. A filter may move pixels outside the
    // projected rectangle. The original layer omission still works, but a bitmap repair of this mask is unsafe.
    final m = transform.storage;
    if (m[3] != 0 || m[7] != 0 || m[15] != 1) isProjective = true;
    // Bounds are the whole shape only while both edges stay on the axes. Otherwise compare the homogeneous
    // origin and edge vectors from which MatrixUtils.transformRect derives the bounds.
    if (isProjective || m[1] != 0 || m[4] != 0) {
      final Rect(:left, :top, :width, :height) = local;
      (shape ??= []).add((
        m[0] * left + m[4] * top + m[12],
        m[1] * left + m[5] * top + m[13],
        m[3] * left + m[7] * top + m[15],
        m[0] * width,
        m[1] * width,
        m[3] * width,
        m[4] * height,
        m[5] * height,
        m[7] * height,
      ));
    }
    final bounds = MatrixUtils.transformRect(transform, local);
    // A filter or projection can bring what the clips exclude back into the image. Keep the whole placement and every
    // clip, so that any change of them is a move, which discards the attempt.
    if (isFiltered || isProjective) {
      if (rectClips != null) (shape ??= []).addAll(rectClips);
      _shape = shape;
      _isUnbounded = true;
      return bounds;
    }
    _shape = shape;
    if (clips == null) return bounds;
    final visible = bounds.intersect(clips);
    return visible.isEmpty && visible.isFinite ? null : visible;
  }

  /// The unlinked case mirrors `RetrecSceneMasker`; the others are followers the capture's walk masked empty.
  bool _isOmitted(FollowerLayer follower) =>
      (follower.link.leader == null && !(follower.showWhenUnlinked ?? false)) ||
      (_omitted?.contains(follower) ?? false);

  /// Blacken the union on the existing RGBA buffer. Round outwards and allow for the edge of a
  /// partially covered pixel. Keep separate rectangles so a jump doesn't black out the gap.
  bool applyUnion(ByteData pixels, int width, int height, double scale) =>
      RetrecRgbaMaskPainterService.applyUnion(_union, pixels, width, height, scale);
}

/// The layer [follower] last painted, which can still show another link than its render object, or null before its
/// first paint and after a detach. Flutter exposes it only through the protected [RenderObject.layer]: `debugLayer`
/// is unavailable in release builds, where the capture runs.
// ignore: invalid_use_of_protected_member
FollowerLayer? paintedFollowerLayer(RenderFollowerLayer follower) => follower.layer;

// A render object may already have its next link while the retained layer still paints the old one.
final class _FollowerWatch {
  _FollowerWatch(this.follower, this.layer)
    : link = follower.link,
      leader = follower.link.leader,
      paintedLink = layer?.link,
      paintedLeader = layer?.link.leader;

  final RenderFollowerLayer follower;
  final FollowerLayer? layer;
  final LayerLink link;
  final LeaderLayer? leader;
  final LayerLink? paintedLink;
  final LeaderLayer? paintedLeader;

  /// An omitted follower ([RetrecMaskHistory.omitFollower]) must also still paint that layer. Flutter drops the layer
  /// on detach, so a GlobalKey reparent paints a new one with the same link and leader that no walk has omitted yet:
  /// a mask below it would be placed where the image shows nothing. Below a public follower's new layer, a mask only
  /// moves.
  bool isUnchanged(Set<FollowerLayer>? omitted) =>
      follower.attached &&
      identical(follower.link, link) &&
      identical(link.leader, leader) &&
      identical(layer?.link, paintedLink) &&
      identical(paintedLink?.leader, paintedLeader) &&
      (!(omitted?.contains(layer) ?? false) || identical(paintedFollowerLayer(follower), layer));
}

abstract class _Placement {
  Rect? rect;
  List<Object?>? shape;
  bool isUnbounded = false;
}

final class _MaskPosition extends _Placement {
  _MaskPosition(this.hide);
  final RenderRetrecHide hide;
}

final class _WideMask extends _Placement {
  _WideMask(this.layer, this.boundary);
  final ContainerLayer layer;
  final RenderObject boundary;
}

final class _PlatformView extends _Placement {
  /// The layer that last drew this view, or null once a frame no longer draws it.
  PlatformViewLayer? layer;
}
