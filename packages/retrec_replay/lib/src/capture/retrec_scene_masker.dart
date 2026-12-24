import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'retrec_hidden_layers.dart';
import 'retrec_mask_history.dart' show isTransformingAnnotation;

/// Outcome of [RetrecSceneMasker.build].
sealed class RetrecMaskedSceneResult {
  const RetrecMaskedSceneResult();
}

/// A masked image of the root, ready for read-back. The caller owns [image].
final class RetrecMaskedImage extends RetrecMaskedSceneResult {
  const RetrecMaskedImage(
    this.image, {
    required this.hasLiveTextures,
    required this.isOvermasked,
    required this.hasBackdropFilter,
    required this.platformViews,
  });

  final ui.Image image;

  /// Unhidden, unfrozen textures can change without producing a Dart frame. Exclude textures that clips
  /// or image bounds keep offscreen from this polling hint.
  final bool hasLiveTextures;

  /// A mask that covers more than what the app hides put a pixel on the image.
  final bool isOvermasked;

  /// An unhidden backdrop filter can copy public pixels from below it to anywhere within its clip.
  final bool hasBackdropFilter;

  /// The platform-view layers drawn black outside any mask. No wide mask follows them while the capture is pending.
  final List<PlatformViewLayer> platformViews;
}

/// The root has not painted yet; nothing to capture.
final class RetrecMaskedSceneNotPainted extends RetrecMaskedSceneResult {
  const RetrecMaskedSceneNotPainted();
}

/// The reason of the rejection while a custom parent paints a `RetrecHide` itself instead of with
/// `PaintingContext.paintChild` ([RetrecHiddenLayers.isHidePaintedDirectly]).
const String hidePaintedDirectlyRejection = 'RetrecHide painted without PaintingContext.paintChild';

/// The SDK failure reason the capture reports for [hidePaintedDirectlyRejection], once per isolate. The Android SDK
/// records it as its own integration error instead of a Dart failure: keep it equal to
/// `RetrecFlutterMethodHandler.HIDE_PAINTED_DIRECTLY_FAILURE` there.
const String hidePaintedDirectlyFailure = 'capture: $hidePaintedDirectlyRejection';

/// The frame cannot be captured without risking a leak (unsupported layer). This is a capture failure.
final class RetrecMaskedSceneRejected extends RetrecMaskedSceneResult {
  const RetrecMaskedSceneRejected(this.reason);

  final String reason;
}

/// The frame holds [layer], the old layer of a stock follower that a `GlobalKey` move left without it
/// ([RetrecHiddenLayers.isStaleFollower]). No failure: the caller asks that follower to repaint
/// ([RetrecHiddenLayers.repaintStaleFollower]) and discards the frame for a fresh capture.
final class RetrecMaskedSceneStaleFollower extends RetrecMaskedSceneResult {
  const RetrecMaskedSceneStaleFollower(this.layer);

  final FollowerLayer layer;
}

/// Rebuilds the last composited frame below a root layer into a new scene in which every hidden layer is replaced by a
/// black rectangle *before* any effect is applied.
///
/// The walk only reads the framework layer tree, which changes only during a frame; it must run synchronously between
/// frames. Framework pictures are referenced, never disposed; masks are SDK-owned and disposed here.
///
/// A hidden layer's subtree is never added, so no blur, magnifier ([BackdropFilterLayer] with a matrix filter),
/// [ImageFilterLayer] or shader can read or move hidden pixels: they can only see black. Privacy does not depend on
/// geometry: a wrong offset can only misplace a black box.
///
/// Unhidden [TextureLayer]s are sampled at raster time, so their pixels may be newer than the framework frame.
/// [PlatformViewLayer]s stay black: their native subtree cannot be inspected for hidden content.
///
/// Dispatch uses exact layer types and public fields. An unknown type rejects the capture. An [AnnotatedRegionLayer]
/// of any value type is replayed as a plain container. If [isTransformingAnnotation] detects a child transform,
/// the capture is rejected. While
/// anything is private, so does a [FollowerLayer] that no [RenderFollowerLayer] painted: the walk never checked it.
/// That holds inside a hidden unlinked follower and below a wide mask other than the root's too, whose subtrees are
/// otherwise left out unwalked. Above the root, such a layer masks the root whole (`collectHiddenLayers`); in a frame
/// produced while a capture is pending, it discards that capture (`resolvePendingPolicy`). The first time, the old
/// layer of a stock follower makes the scene [RetrecMaskedSceneStaleFollower] instead of rejected.
///
/// While a hide's content can be in the picture of a custom parent that painted it itself
/// ([RetrecHiddenLayers.isHidePaintedDirectly]), no mask can cover it: the frame is rejected with
/// [hidePaintedDirectlyRejection] before anything is drawn, also when the root is masked whole for another reason.
final class RetrecSceneMasker {
  RetrecSceneMasker(RetrecHiddenLayers hidden)
    : _hidden = hidden.masks,
      _wide = hidden.wide,
      _trackedFollowers = hidden.trackedFollowers,
      _isStaleFollower = hidden.isStaleFollower,
      _isHidePaintedDirectly = hidden.isHidePaintedDirectly;

  /// Hidden layers mapped to their mask rectangle in the layer's own coordinates.
  final Map<Layer, Rect> _hidden;
  final Set<Layer> _wide;

  /// The follower layers whose links the walk checked; null if nothing is private.
  final Set<FollowerLayer>? _trackedFollowers;
  final bool Function(FollowerLayer) _isStaleFollower;
  FollowerLayer? _staleFollower;
  final bool _isHidePaintedDirectly;

  // Equal local rectangles (such as repeated form rows) share one immutable picture
  // for this scene. The layer's own transform still positions each mask independently.
  final Map<Rect, ui.Picture> _ownedPictures = <Rect, ui.Picture>{};
  final Map<BackdropKey, int> _backdropIds = <BackdropKey, int>{};
  static final Paint _black = Paint()..color = const Color(0xFF000000);
  // A custom render object pushed a follower layer. Whether it follows a private leader (directly or through a chain),
  // and which portals, targets and fields its subtree holds, is unknown, also while it is unlinked: it can be neither
  // shown nor left out safely.
  static const _untracked = 'FollowerLayer without RenderFollowerLayer';
  static const _transformingAnnotation = 'AnnotatedRegionLayer with a transform';
  String? _rejection;
  bool _hasLiveTextures = false;
  bool _isOvermasked = false;
  bool _hasBackdropFilter = false;
  final List<PlatformViewLayer> _platformViews = <PlatformViewLayer>[];

  /// The part of the image that what is added now can reach, in its coordinates; null below a transform or a filter
  /// that can move pixels.
  Rect? _visible;

  /// Margin for anti-aliased edges, measured as one image pixel in [_visible]'s units.
  double _pixel = 0;

  /// Builds a [width] x [height] image of [rootLayer]'s children at [pixelRatio] physical pixels per logical pixel.
  /// [rootLayer] is the root's own repaint-boundary layer, so its children are in root-local coordinates.
  RetrecMaskedSceneResult build(OffsetLayer? rootLayer, double pixelRatio, int width, int height) {
    if (rootLayer == null || !rootLayer.attached) return const RetrecMaskedSceneNotPainted();
    if (_isHidePaintedDirectly) return const RetrecMaskedSceneRejected(hidePaintedDirectlyRejection);
    try {
      return _buildScene(rootLayer, pixelRatio, width, height);
    } finally {
      _disposeOwned();
    }
  }

  RetrecMaskedSceneResult _buildScene(OffsetLayer rootLayer, double pixelRatio, int width, int height) {
    final builder = ui.SceneBuilder();
    builder.pushTransform(Matrix4.diagonal3Values(pixelRatio, pixelRatio, 1).storage);
    _visible = Offset.zero & Size(width / pixelRatio, height / pixelRatio);
    _pixel = 1 / pixelRatio;
    final rootMask = _hidden[rootLayer];
    if (rootMask != null) {
      _isOvermasked |= _wide.contains(rootLayer) && _isDrawn(rootMask);
      _addBlack(builder, rootMask);
    } else {
      _addChildren(builder, rootLayer);
    }
    final rejection = _rejection;
    if (rejection != null) {
      final stale = _staleFollower;
      return stale == null ? RetrecMaskedSceneRejected(rejection) : RetrecMaskedSceneStaleFollower(stale);
    }
    builder.pop();
    final scene = builder.build();
    try {
      final image = scene.toImageSync(width, height);
      try {
        return RetrecMaskedImage(
          image,
          hasLiveTextures: _hasLiveTextures,
          isOvermasked: _isOvermasked,
          hasBackdropFilter: _hasBackdropFilter,
          platformViews: _platformViews,
        );
      } catch (_) {
        image.dispose();
        rethrow;
      }
    } finally {
      scene.dispose();
    }
  }

  void _disposeOwned() {
    for (final picture in _ownedPictures.values) {
      picture.dispose();
    }
    _ownedPictures.clear();
  }

  void _addChildren(ui.SceneBuilder builder, ContainerLayer container) {
    for (Layer? child = container.firstChild; child != null; child = child.nextSibling) {
      _addLayer(builder, child);
      if (_rejection != null) return;
    }
  }

  /// Stops the walk at a follower layer outside [_trackedFollowers]: the scene is rejected, or the first time for the
  /// old layer of a stock follower, stale.
  void _rejectUntracked(FollowerLayer layer) {
    _rejection = _untracked;
    if (_isStaleFollower(layer)) _staleFollower = layer;
  }

  void _addLayer(ui.SceneBuilder builder, Layer layer) {
    final mask = _hidden[layer];
    if (mask != null) {
      // A wide mask can cover a custom follower layer only for what a sibling shows in its boundary. That follower can
      // still carry a portal into the root Overlay, outside the mask. The root's mask is never added here.
      final tracked = _trackedFollowers;
      final untracked = tracked != null && _wide.contains(layer)
          ? firstUntrackedFollower(layer, _hidden, _wide, tracked)
          : null;
      if (untracked != null) return _rejectUntracked(untracked);
      _addMask(builder, layer, mask);
      return;
    }
    final type = layer.runtimeType;
    if (type == PictureLayer) return _addPicture(builder, layer as PictureLayer);
    if (type == OffsetLayer) return _addOffset(builder, layer as OffsetLayer);
    if (type == TransformLayer) return _addTransform(builder, layer as TransformLayer);
    if (type == OpacityLayer) return _addOpacity(builder, layer as OpacityLayer);
    if (type == ClipRectLayer) return _addClipRect(builder, layer as ClipRectLayer);
    if (type == ClipRRectLayer) return _addClipRRect(builder, layer as ClipRRectLayer);
    if (type == ClipRSuperellipseLayer) return _addClipRSuperellipse(builder, layer as ClipRSuperellipseLayer);
    if (type == ClipPathLayer) return _addClipPath(builder, layer as ClipPathLayer);
    if (type == ColorFilterLayer) return _addColorFilter(builder, layer as ColorFilterLayer);
    if (type == ImageFilterLayer) return _addImageFilter(builder, layer as ImageFilterLayer);
    if (type == ShaderMaskLayer) return _addShaderMask(builder, layer as ShaderMaskLayer);
    if (type == BackdropFilterLayer) return _addBackdropFilter(builder, layer as BackdropFilterLayer);
    if (type == LeaderLayer) return _addLeader(builder, layer as LeaderLayer);
    if (type == FollowerLayer) return _addFollower(builder, layer as FollowerLayer);
    if (type == TextureLayer) return _addTexture(builder, layer as TextureLayer);
    if (type == PlatformViewLayer) return _addPlatformView(builder, layer as PlatformViewLayer);
    if (type == PerformanceOverlayLayer) return;
    if (type == ContainerLayer) return _addChildren(builder, layer as ContainerLayer);
    if (layer is AnnotatedRegionLayer) return _addAnnotation(builder, layer);
    _rejection = 'unsupported layer ${layer.runtimeType}';
  }

  /// Its own addToScene is not replayed, so it must leave each child where it is.
  void _addAnnotation(ui.SceneBuilder builder, ContainerLayer layer) {
    for (Layer? child = layer.firstChild; child != null; child = child.nextSibling) {
      if (isTransformingAnnotation(layer, child)) {
        _rejection = _transformingAnnotation;
        return;
      }
      _addLayer(builder, child);
      if (_rejection != null) return;
    }
  }

  void _addPlatformView(ui.SceneBuilder builder, PlatformViewLayer layer) {
    _platformViews.add(layer);
    _isOvermasked |= _isDrawn(layer.rect);
    _addBlack(builder, layer.rect);
  }

  /// [mask] is in the coordinates in which [layer]'s children paint. Only the layer's placement is replayed, never
  /// its effect: a stock [TransformLayer] places them by its offset and matrix ([_addTransform]). Any other own layer
  /// is placed by its offset alone, also a custom type, whose addToScene is unknown.
  void _addMask(ui.SceneBuilder builder, Layer layer, Rect mask) {
    if (mask.isEmpty) return;
    final isWide = _wide.contains(layer);
    if (layer is! OffsetLayer) {
      _isOvermasked |= isWide && _isDrawn(mask);
      return _addBlack(builder, mask);
    }
    if (layer.runtimeType == TransformLayer) {
      final effective = _effectiveTransform(layer as TransformLayer);
      if (effective == null) return;
      // As below an unhidden transform, a mask that is not merely translated counts as drawn.
      final translation = MatrixUtils.getAsTranslation(effective);
      _isOvermasked |= isWide && (translation == null || _isDrawn(mask.shift(translation)));
      builder.pushTransform(effective.storage);
      _addBlack(builder, mask);
      builder.pop();
      return;
    }
    _isOvermasked |= isWide && _isDrawn(mask.shift(layer.offset));
    builder.pushOffset(layer.offset.dx, layer.offset.dy);
    _addBlack(builder, mask);
    builder.pop();
  }

  /// Whether a black rectangle at [rect] can put a pixel on the image.
  bool _isDrawn(Rect rect) {
    if (rect.isEmpty) return false;
    final visible = _visible;
    if (visible == null) return true;
    return !visible.isEmpty && visible.overlaps(rect);
  }

  /// Keep polling if the texture may reach the image. Include one pixel for edge coverage and normalize flipped
  /// rectangles. A nonfinite edge makes placement uncertain even if [Rect.overlaps] rules out the other axis.
  bool _mayReachImage(Rect rect) {
    final visible = _visible;
    if (visible == null) return true;
    final reach = visible.inflate(_pixel);
    if (!rect.isFinite || !reach.isFinite) return true;
    return reach.overlaps(Rect.fromPoints(rect.topLeft, rect.bottomRight));
  }

  void _addChildrenWithin(ui.SceneBuilder builder, ContainerLayer container, Rect? visible) {
    final outer = _visible;
    _visible = visible;
    _addChildren(builder, container);
    _visible = outer;
  }

  Rect? _visibleBelow(Matrix4 transform) {
    final offset = MatrixUtils.getAsTranslation(transform);
    if (offset == null) return null;
    return _visible?.shift(-offset);
  }

  void _addBlack(ui.SceneBuilder builder, Rect rect) {
    if (rect.isEmpty) return;
    final existing = _ownedPictures[rect];
    if (existing != null) {
      builder.addPicture(Offset.zero, existing);
      return;
    }
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(rect, _black);
    final picture = recorder.endRecording();
    try {
      _ownedPictures[rect] = picture;
    } catch (_) {
      picture.dispose();
      rethrow;
    }
    builder.addPicture(Offset.zero, picture);
  }

  void _addPicture(ui.SceneBuilder builder, PictureLayer layer) {
    final picture = layer.picture;
    if (picture == null) return;
    builder.addPicture(Offset.zero, picture, isComplexHint: layer.isComplexHint, willChangeHint: layer.willChangeHint);
  }

  /// Always add the texture. A Dart frame that scrolls it back into view updates the polling hint.
  /// A backdrop filter copies only drawn pixels, so a texture its clips keep off the image cannot reach it that way.
  void _addTexture(ui.SceneBuilder builder, TextureLayer layer) {
    _hasLiveTextures |= !layer.freeze && _mayReachImage(layer.rect);
    builder.addTexture(
      layer.textureId,
      offset: layer.rect.topLeft,
      width: layer.rect.width,
      height: layer.rect.height,
      freeze: layer.freeze,
      filterQuality: layer.filterQuality,
    );
  }

  void _addOffset(ui.SceneBuilder builder, OffsetLayer layer) {
    builder.pushOffset(layer.offset.dx, layer.offset.dy);
    _addChildrenWithin(builder, layer, _visible?.shift(-layer.offset));
    builder.pop();
  }

  void _addTransform(ui.SceneBuilder builder, TransformLayer layer) {
    final effective = _effectiveTransform(layer);
    if (effective == null) return;
    builder.pushTransform(effective.storage);
    _addChildrenWithin(builder, layer, _visibleBelow(effective));
    builder.pop();
  }

  /// The matrix [TransformLayer.addToScene] pushes: its current offset, then its transform. Without a transform,
  /// where the layer places its children is unknown, so the capture is rejected.
  Matrix4? _effectiveTransform(TransformLayer layer) {
    final transform = layer.transform;
    if (transform == null) {
      _rejection = 'TransformLayer without transform';
      return null;
    }
    final offset = layer.offset;
    return offset == Offset.zero
        ? transform
        : (Matrix4.translationValues(offset.dx, offset.dy, 0)..multiply(transform));
  }

  void _addOpacity(ui.SceneBuilder builder, OpacityLayer layer) {
    if (layer.firstChild == null) return;
    final alpha = layer.alpha;
    if (alpha == null) {
      _rejection = 'OpacityLayer without alpha';
      return;
    }
    if (alpha < 255) {
      builder.pushOpacity(alpha, offset: layer.offset);
    } else {
      builder.pushOffset(layer.offset.dx, layer.offset.dy);
    }
    _addChildrenWithin(builder, layer, _visible?.shift(-layer.offset));
    builder.pop();
  }

  void _addClipRect(ui.SceneBuilder builder, ClipRectLayer layer) {
    final clip = layer.clipRect;
    if (clip == null) {
      _rejection = 'ClipRectLayer without clip';
      return;
    }
    builder.pushClipRect(clip, clipBehavior: layer.clipBehavior);
    _addChildrenWithin(builder, layer, _visible?.intersect(clip));
    builder.pop();
  }

  void _addClipRRect(ui.SceneBuilder builder, ClipRRectLayer layer) {
    final clip = layer.clipRRect;
    if (clip == null) {
      _rejection = 'ClipRRectLayer without clip';
      return;
    }
    builder.pushClipRRect(clip, clipBehavior: layer.clipBehavior);
    _addChildrenWithin(builder, layer, _visible?.intersect(clip.outerRect));
    builder.pop();
  }

  void _addClipRSuperellipse(ui.SceneBuilder builder, ClipRSuperellipseLayer layer) {
    final clip = layer.clipRSuperellipse;
    if (clip == null) {
      _rejection = 'ClipRSuperellipseLayer without clip';
      return;
    }
    builder.pushClipRSuperellipse(clip, clipBehavior: layer.clipBehavior);
    _addChildrenWithin(builder, layer, _visible?.intersect(clip.outerRect));
    builder.pop();
  }

  void _addClipPath(ui.SceneBuilder builder, ClipPathLayer layer) {
    final clip = layer.clipPath;
    if (clip == null) {
      _rejection = 'ClipPathLayer without clip';
      return;
    }
    builder.pushClipPath(clip, clipBehavior: layer.clipBehavior);
    _addChildrenWithin(builder, layer, _visible?.intersect(clip.getBounds()));
    builder.pop();
  }

  void _addColorFilter(ui.SceneBuilder builder, ColorFilterLayer layer) {
    final filter = layer.colorFilter;
    if (filter == null) {
      _rejection = 'ColorFilterLayer without filter';
      return;
    }
    builder.pushColorFilter(filter);
    _addChildren(builder, layer);
    builder.pop();
  }

  void _addImageFilter(ui.SceneBuilder builder, ImageFilterLayer layer) {
    final filter = layer.imageFilter;
    if (filter == null) {
      _rejection = 'ImageFilterLayer without filter';
      return;
    }
    builder.pushImageFilter(filter, offset: layer.offset);
    _addChildrenWithin(builder, layer, null);
    builder.pop();
  }

  void _addShaderMask(ui.SceneBuilder builder, ShaderMaskLayer layer) {
    final shader = layer.shader;
    final maskRect = layer.maskRect;
    final blendMode = layer.blendMode;
    if (shader == null || maskRect == null || blendMode == null) {
      _rejection = 'incomplete ShaderMaskLayer';
      return;
    }
    builder.pushShaderMask(shader, maskRect, blendMode);
    _addChildren(builder, layer);
    builder.pop();
  }

  void _addBackdropFilter(ui.SceneBuilder builder, BackdropFilterLayer layer) {
    final filter = layer.filter;
    if (filter == null) {
      _rejection = 'BackdropFilterLayer without filter';
      return;
    }
    _hasBackdropFilter = true;
    final key = layer.backdropKey;
    final backdropId = key == null ? null : _backdropIds.putIfAbsent(key, () => _backdropIds.length + 1);
    builder.pushBackdropFilter(filter, blendMode: layer.blendMode, backdropId: backdropId);
    _addChildren(builder, layer);
    builder.pop();
  }

  void _addLeader(ui.SceneBuilder builder, LeaderLayer layer) {
    final offset = layer.offset;
    if (offset == Offset.zero) return _addChildren(builder, layer);
    builder.pushTransform(Matrix4.translationValues(offset.dx, offset.dy, 0).storage);
    _addChildrenWithin(builder, layer, _visible?.shift(-offset));
    builder.pop();
  }

  /// Mirrors [FollowerLayer.addToScene]: hidden while unlinked unless [FollowerLayer.showWhenUnlinked]; otherwise the
  /// transform the last frame composed ([FollowerLayer.applyTransform] uses it for hit testing too).
  void _addFollower(ui.SceneBuilder builder, FollowerLayer layer) {
    final tracked = _trackedFollowers;
    if (tracked != null && !tracked.contains(layer)) return _rejectUntracked(layer);
    final isHidden = layer.link.leader == null && !(layer.showWhenUnlinked ?? false);
    if (isHidden) {
      // Its subtree is not composited, but a custom follower layer in it can still carry a portal into the Overlay.
      final untracked = tracked == null ? null : firstUntrackedFollower(layer, _hidden, _wide, tracked);
      if (untracked != null) _rejectUntracked(untracked);
      return;
    }
    final firstChild = layer.firstChild;
    if (firstChild == null) return;
    final transform = Matrix4.identity();
    layer.applyTransform(firstChild, transform);
    builder.pushTransform(transform.storage);
    _addChildrenWithin(builder, layer, _visibleBelow(transform));
    builder.pop();
  }
}
