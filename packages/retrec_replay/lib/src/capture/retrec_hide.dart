import 'dart:collection';

// Legacy compatibility: ink of apps that still use the Material library bundled with Flutter (deprecated in favour of
// `material_ui`, whose types are distinct) needs a `Material` of that library to stay inside the hide.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter_material show Material, MaterialType, Theme;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material_ui show Material, MaterialType, Theme;

import '../core/servicelocator/retrec_service_locator.dart';
import '../platform/retrec_default_platform.dart';
import '../platform/retrec_platform.dart';
import 'store/retrec_hide_store.dart';

/// Hides [child] from UI captures: it is recorded as a black rectangle covering its bounds plus [padding]. Where
/// `Retrec.isSupported` is false it returns [child] unchanged.
///
/// Hiding is **best effort**. **Always verify** in your own app that the content stays hidden in the captures.
///
/// Masking happens before blur, magnifiers, image filters and shaders are applied, and everything [child] paints is
/// removed, including overflow outside its bounds. Clips apply to the black rectangle like they would to the content.
///
/// What [child] shows in the Overlay through an `OverlayPortal` (tooltips, `MenuAnchor` and `DropdownMenu` menus,
/// `Autocomplete` options) is masked too, at the Overlay's nearest repaint boundary: usually the whole screen is black
/// while it is shown.
///
/// Ink of Material widgets below it (`Ink` decorations, `InkWell` splashes and highlights) is painted inside it, by
/// transparent `Material`s it inserts: the ink is cut at its bounds and painted above what lies between an enclosing
/// `Material` and `RetrecHide`, which could cover it before. Ink uses the nearest `Material` of its own library, and
/// `package:material_ui` and the Material library bundled with Flutter have distinct types, so `RetrecHide` always
/// inserts one of each. A `GlobalKey` move of `RetrecHide` keeps the state of [child]. Each inserted `Material` takes
/// the colour of the enclosing one of its library when `RetrecHide` builds or that library's theme changes, and popups
/// opened from inside take the ambient text style as it was when they opened. Their ink animates by the `TickerMode`
/// at `RetrecHide`: below a disabled one, splashes and highlights stand still and stay registered until it is enabled
/// or they are removed, so put `RetrecHide` above a disabled `TickerMode` around tappable ink. Widgets below that need
/// a `Material` find these, also where none encloses `RetrecHide`. Keep one above it for them: where `Retrec.isSupported`
/// is false, `RetrecHide` inserts none.
///
/// It masks what [child] paints in place, its ink, and Flutter's own selection handles, toolbar and magnifier of text
/// inside it; copies painted elsewhere need their own `RetrecHide` (below). A custom magnifier configuration of such
/// text masks the repaint boundary of its Overlay only while its field or selection area is hidden. A text field or
/// selection area that was hidden keeps its selection handles and toolbar out of captures while it stays mounted, also
/// after `hide` is switched off. While such a field or area exists, and until a magnifier shown for it has disappeared,
/// Flutter's own magnifier masks the repaint boundary of the Overlay it is shown in, usually the whole screen. The same
/// holds for the text fields and selection areas present at the next capture after an enabled hide is removed or
/// disabled.
///
/// Content that is built or painted again elsewhere, or shown in a route or the Overlay, is not hidden by a `RetrecHide`
/// around the original. Where the copy is a widget subtree built again, put `RetrecHide` inside what gets copied or
/// shown, so that each copy builds its own: inside a `Hero` in every route that shows it (and inside any custom
/// `flightShuttleBuilder` or `placeholderBuilder`), inside the removed-item builder of `AnimatedList`,
/// `SliverAnimatedList` and `AnimatedGrid` (or around the whole list), inside each row of a reorderable list (the
/// dragged row is painted in the Overlay), inside `CupertinoContextMenu.child`, and around the content you pass to
/// `showDialog`, `showGeneralDialog`, `showModalBottomSheet`, `showBottomSheet`, menus (`showMenu`, `PopupMenuButton`
/// and `DropdownButton` items) and `Draggable.feedback`, in overlay entries that show the same data and around custom
/// painters that draw it. A `Hero` below a hidden `RetrecHide`, also one that a `FloatingActionButton`, `SnackBar`,
/// `MaterialBanner` or Cupertino navigation bar builds itself, is covered as well, but the whole Navigator is black while
/// it flies. The search field in the view that a `SearchAnchor` below a hidden `RetrecHide` opens is masked too; its
/// suggestions are not.
///
/// An image is no widget subtree, and no `RetrecHide` inside its source reaches it. An effect in app or library code
/// that takes an image of a widget with `toImage` or `toImageSync` (of a `RenderRepaintBoundary`, a layer or a scene)
/// gets what Flutter painted, hidden or not, and keeps it after the source changes. Drawn into a picture (`RawImage`,
/// `Canvas.drawImage`, an image shader), it is captured like any other pixels. Wrap the whole effect in `RetrecHide`, or
/// the widget that draws the image where that is elsewhere, from the build that first draws it and for as long as it
/// shows it. Of the widgets that cache their child as an image, captures recognize only Flutter's own `SnapshotWidget`
/// (used by the default Android and the zoom page transition): unless it is seen painting its child live, it is masked
/// at its nearest enclosing repaint boundary, also without any `RetrecHide`.
///
/// What app code places elsewhere from hidden text is the app's to hide as well: content a custom `contextMenuBuilder`
/// shows outside Flutter's toolbar (through its own follower or overlay entry), a custom magnifier shown while its
/// field or selection area is not hidden (also after `hide` is switched off) or that stays shown after its field or
/// area switched to another configuration, a magnifier built by a reassigned
/// `TextMagnifier.adaptiveMagnifierConfiguration`, ink or painting sent to a `Material` or controller obtained outside
/// `RetrecHide`, a selection registrar passed in from outside, and a selection made and moved out of `RetrecHide` (a
/// `GlobalKey` reparent) between two captures, before any capture saw the field or selection area hidden and with no
/// enabled hide removed or disabled in between. Cover content painted beneath this widget's area with [padding]; hide
/// content painted above it, such as in the Overlay, with its own `RetrecHide`, or use Flutter's own selection UI for
/// hidden text.
///
/// While anything is masked, captures fail if a custom render object paints its own `FollowerLayer` instead of using
/// `CompositedTransformFollower`: the SDK cannot tell whether that layer follows hidden content. A capture still
/// pending when such a layer first paints is discarded, and a `RetrecRoot` below such a layer is recorded black.
///
/// A custom render object must paint this widget with `PaintingContext.paintChild`, as Flutter requires. One that calls
/// its render object's `paint` itself puts the content into its own picture, where no mask reaches it. **To protect
/// private content from leaking into a replay, the SDK then stops UI captures instead of recording frames it cannot
/// mask.** They stay stopped while this widget stays mounted and hidden, also after that render object switches to
/// `paintChild`, because its old picture can still hold a copy, and after hiding is switched off until the render
/// object paints it itself once more. Other recording continues. The SDK reports this once per isolate (debug builds
/// also show it through `FlutterError.reportError`), and an Android SDK that knows the reason records it as the
/// integration error `FlutterHidePaintedDirectly`.
///
/// Enable hiding before or in the same build that first displays private content. The change takes effect when
/// Flutter updates the render object. A later change (for example from a post-frame callback after a frame was
/// submitted while public) cannot recall frames already submitted to the recorder.
///
/// Content whose visibility is animated (`AnimatedSwitcher`, `AnimatedCrossFade`, `PageTransitionSwitcher`,
/// `Visibility`/`Offstage` toggles, `AnimatedOpacity` to 0 followed by removal) must be hidden through a parent that
/// stays mounted, visible and in place for the whole animation. This rule is not about scrolling, keyboard resize or
/// layout changes. An `AnimatedSwitcher` never builds its outgoing child again: a [hide] changed in the same build as
/// the child's key does not reach the outgoing `RetrecHide`, which keeps its old setting. From private to public that
/// keeps the old content masked while it fades out. From public to private it stays unmasked, also if private content
/// appears in it during the fade through a controller or listenable. Tie [hide] to the content it covers: keep it
/// `true` for content that is always private, and let content that can become private while shown listen to a setting
/// of its own inside the switched child. A setting shared with the incoming child would, turned off for the new
/// content, also unmask the old private content during its fade.
///
/// The SDK records no screen text anywhere; this widget only masks captured pixels. Touch recording can be enabled or
/// disabled only per screen, and must also be enabled in the `Retrec.startRecording` configuration: disable it on the
/// entire PIN screen with `RetrecScreen(name: 'PIN', isDialog: false, enableTouchRecording: false, child: pinPad)`.
class RetrecHide extends StatelessWidget {
  const RetrecHide({super.key, this.hide = true, this.padding = EdgeInsets.zero, required this.child});

  /// Whether hiding is enabled.
  final bool hide;

  /// Extra hidden area around [child], in logical pixels.
  final EdgeInsets padding;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isSupported =
        RetrecServiceLocator.getOrNull<RetrecPlatform>()?.isSupported ?? RetrecDefaultPlatform.isSupported;
    if (!isSupported) return child;
    final textStyle = DefaultTextStyle.of(context);
    // Widgets below read the colour of their Material (a TabBar's indicator), so the enclosing one's is passed on. The
    // lookup adds no dependency, so this widget depends on the theme of that library, the usual source of the colour.
    final bundledMaterial = flutter_material.Material.maybeOf(context);
    final packageMaterial = material_ui.Material.maybeOf(context);
    if (bundledMaterial != null) flutter_material.Theme.of(context);
    if (packageMaterial != null) material_ui.Theme.of(context);
    // Ink paints on the nearest Material of its own library. One of each, whatever is above, keeps this subtree's shape
    // the same everywhere, so a GlobalKey move keeps the child's state. The bundled one stays outermost, as before.
    return _RetrecHideBoundary(
      hide: hide,
      padding: padding,
      child: flutter_material.Material(
        type: flutter_material.MaterialType.transparency,
        color: bundledMaterial?.color,
        textStyle: const TextStyle(),
        child: material_ui.Material(
          type: material_ui.MaterialType.transparency,
          color: packageMaterial?.color,
          textStyle: const TextStyle(),
          // Each Material's text style never changes, so it never animates, and the ambient one is restored below them.
          child: DefaultTextStyle(
            style: textStyle.style,
            textAlign: textStyle.textAlign,
            softWrap: textStyle.softWrap,
            overflow: textStyle.overflow,
            maxLines: textStyle.maxLines,
            textWidthBasis: textStyle.textWidthBasis,
            textHeightBehavior: textStyle.textHeightBehavior,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _RetrecHideBoundary extends SingleChildRenderObjectWidget {
  const _RetrecHideBoundary({required this.hide, required this.padding, required Widget super.child});

  final bool hide;
  final EdgeInsets padding;

  @override
  RenderRetrecHide createRenderObject(BuildContext context) {
    return RenderRetrecHide(hide: hide, padding: padding);
  }

  @override
  void updateRenderObject(BuildContext context, RenderRetrecHide renderObject) {
    renderObject
      ..hide = hide
      ..padding = padding;
  }
}

/// How many times an enabled hide was detached or disabled; selection UI can still show its old content for a frame.
/// Not a member of the exported render object, so apps cannot reset it.
int get hiddenHideRemovals => RetrecHideStore.hiddenHideRemovals;
@visibleForTesting
set hiddenHideRemovals(int value) => RetrecHideStore.hiddenHideRemovals = value;

// A flag can change twice between samples. A final snapshot of the flags would miss that interval.
int get hideMaskRevision => RetrecHideStore.hideMaskRevision;

UnmodifiableSetView<RenderRetrecHide> get attachedCaptureHides => RetrecHideStore.attachedCaptureHides;

/// A detached hide can still have a composited layer or pixels in its parent's picture. The registry no longer
/// identifies its pixels or followers.
bool get hasDetachedHiddenLayers => RetrecHideStore.hasDetachedHiddenLayers;

/// Render object of [RetrecHide]. Always a repaint boundary, so everything its subtree paints lives in its own layer,
/// which the capture replaces with a black rectangle.
///
/// Hiding is **best effort**. **Always verify** in your own app that the content stays hidden in the captures.
class RenderRetrecHide extends RenderProxyBox {
  RenderRetrecHide({required this._hide, required this._padding});

  // Keep the protection of the last successful paint until the next one has replaced its pixels.
  Rect? _paintedMask;
  EdgeInsets? _paintedPadding;
  bool _protectPortal = false;
  WeakReference<ContainerLayer>? _detachedLayerEntry;

  // Set right before each paint through `PaintingContext.paintChild`, which gives this boundary its own layer, once
  // that call reaches this class: a subclass can override [updateCompositedLayer] without calling it.
  bool _isCompositing = false;
  bool _isCompositingTracked = false;

  // Whether a parent called [paint] itself, which Flutter forbids without checking it: that paint put a copy of this
  // subtree into the parent's picture, beside or instead of this boundary's own layer. Set whether or not [hide] is
  // on, so a hide enabled later still counts. Sticky: a later paint through paintChild, which may be this boundary
  // repainting alone, does not show that the parent's picture lost the copy.
  bool _isPaintedDirectly = false;

  // Whether the last such paint was hidden, so the parent's picture can hold hidden content. Only another such paint
  // replaces that picture: a paint through paintChild with [hide] off leaves it as it is.
  bool _isDirectCopyHidden = false;

  @override
  OffsetLayer updateCompositedLayer({required covariant OffsetLayer? oldLayer}) {
    _isCompositing = _isCompositingTracked = true;
    return super.updateCompositedLayer(oldLayer: oldLayer);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // A paint through paintChild also starts on this boundary's own layer, emptied. A layer update without a paint
    // empties nothing.
    final layer = this.layer;
    final isDirect = layer == null || layer.firstChild != null || (_isCompositingTracked && !_isCompositing);
    _isCompositing = false;
    if (isDirect) {
      _isPaintedDirectly = true;
      _isDirectCopyHidden = hide;
    }
    final mask = hide ? maskRect : null;
    final nextPadding = hide ? padding : null;
    super.paint(context, offset);
    // A capture can begin between a late policy update and the repaint that retires
    // the old protection. Size changes alone are ordinary movement.
    if (_paintedPadding != null && _paintedPadding != nextPadding) RetrecHideStore.bumpMaskRevision();
    _paintedPadding = nextPadding;
    _paintedMask = mask;
  }

  /// A snapshot of the attached render objects. Changing it cannot remove an active mask.
  static Set<RenderRetrecHide> get attachedHides => RetrecHideStore.attachedHidesSnapshot();

  bool get hide => _hide;
  bool _hide;
  set hide(bool value) {
    if (_hide == value) return;
    if (attached) RetrecHideStore.bumpMaskRevision();
    if (_hide && attached) {
      RetrecHideStore.recordHiddenHideRemoval();
      // An offstage owner can have a visible OverlayPortal with no layer or a detached old one.
      // If the setting changes after paint, keep that overlay private for the remainder of this frame.
      if (captureLayer?.attached != true && !_protectPortal) {
        _protectPortal = true;
        WidgetsBinding.instance.scheduleFrameCallback((_) {
          _protectPortal = false;
          if (attached && !masksCapture) RetrecHideStore.bumpMaskRevision();
        });
      }
    }
    _hide = value;
    markNeedsPaint();
  }

  EdgeInsets get padding => _padding;
  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (_padding == value) return;
    if (attached && masksCapture) RetrecHideStore.bumpMaskRevision();
    _padding = value;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  /// The layer holding everything this subtree painted in the last frame, or `null` before the first paint.
  ContainerLayer? get captureLayer => layer;

  /// Hidden area in this object's layer coordinates.
  Rect get maskRect => padding.inflateRect(paintBounds);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RetrecHideStore.attachHide(this, _detachedLayerEntry, masksCapture: masksCapture);
    _detachedLayerEntry = null;
  }

  @override
  void detach() {
    _detachedLayerEntry = RetrecHideStore.detachHide(
      this,
      masksCapture: masksCapture,
      captureLayer: captureLayer,
      masksParentPicture: masksParentPicture,
      wasHideEnabled: _hide,
    );
    // Dropped by its parent (`dropChild` clears `parent` before it detaches the child), the parent lays out and so
    // repaints without it, and the copy goes with that picture. Detached with an ancestor, it keeps its state: a
    // `GlobalKey` move can bring the ancestor's layer back, the parent's picture in it, without a repaint.
    if (parent == null) _isPaintedDirectly = _isDirectCopyHidden = false;
    super.detach();
  }
}

/// A stricter setting applies immediately. An earlier frame callback can relax the setting after paint,
/// while the retained layer (including its portal children elsewhere) still belongs to the hidden frame. So does a
/// parent's picture that holds a copy painted while hidden, until the parent paints it itself with [hide] off.
extension CaptureMask on RenderRetrecHide {
  bool get masksCapture =>
      hide || _protectPortal || _isDirectCopyHidden || (_paintedMask != null && captureLayer?.attached == true);

  /// Whether a picture of a parent that called `paint` itself instead of `PaintingContext.paintChild` can hold hidden
  /// content of this hide: it is enabled and was painted that way since its parent adopted it, or the last such paint
  /// was enabled. No layer of the hide holds that copy and no mask can cover it, so captures are rejected meanwhile.
  bool get masksParentPicture => _isDirectCopyHidden || (hide && _isPaintedDirectly);

  Rect get captureMaskRect {
    final painted = _paintedMask;
    if (painted == null) return maskRect;
    if (!hide) return painted;
    final current = maskRect;
    return painted == current ? painted : painted.expandToInclude(current);
  }
}

/// The mask of a repaint boundary masked whole for what it holds or shows: a hide's own mask, otherwise its bounds.
Rect boundaryMaskRect(RenderObject boundary) =>
    boundary is RenderRetrecHide ? boundary.captureMaskRect : boundary.paintBounds;
