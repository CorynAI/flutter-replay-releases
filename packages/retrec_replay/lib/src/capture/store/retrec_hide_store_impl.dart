import 'dart:collection';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../retrec_hide.dart';

/// Testable in-RAM store backing `RetrecHideStore`: tracks attached `RenderRetrecHide` boundaries,
/// mask policy revision, hide removals, and detached layers still composited until parent repaint.
final class RetrecHideStoreImpl {
  /// How many times an enabled hide was detached or disabled; selection UI can still show its old content for a frame.
  int hiddenHideRemovals = 0;

  // A flag can change twice between samples. A final snapshot of the flags would miss that interval.
  int _hideMaskRevision = 0;

  final Set<RenderRetrecHide> _attachedHides = <RenderRetrecHide>{};
  late final UnmodifiableSetView<RenderRetrecHide> attachedCaptureHides = UnmodifiableSetView<RenderRetrecHide>(
    _attachedHides,
  );

  // The layers of masked hides detached while composited. Such a layer stays in the scene until its parent repaints,
  // which a removal after paint (a persistent frame callback) leaves to the next frame. Held weakly, only while
  // attached. Each hide keeps its own handle for constant-time removal on reattachment.
  final Set<WeakReference<ContainerLayer>> _detachedHiddenLayers = <WeakReference<ContainerLayer>>{};

  bool _detachedCleanupScheduled = false;

  // A masked hide that its parent painted itself, detached since: what it painted stays in that parent's picture, which
  // no layer identifies, until the parent repaints. Dropping a child makes the parent repaint in the next paint, which
  // comes before any later capture, so this lasts until the post-frame callbacks.
  bool _hasDetachedDirectPaint = false;

  int get hideMaskRevision => _hideMaskRevision;

  Set<RenderRetrecHide> attachedHidesSnapshot() => Set<RenderRetrecHide>.of(_attachedHides);

  void bumpMaskRevision() => _hideMaskRevision++;

  void recordHiddenHideRemoval() => hiddenHideRemovals++;

  /// A detached hide can still have a composited layer or pixels in its parent's picture. The registry no longer
  /// identifies its pixels or followers.
  bool get hasDetachedHiddenLayers {
    _pruneDetachedHiddenLayers();
    return _detachedHiddenLayers.isNotEmpty || _hasDetachedDirectPaint;
  }

  void attachHide(RenderRetrecHide hide, WeakReference<ContainerLayer>? detachedEntry, {required bool masksCapture}) {
    _attachedHides.add(hide);
    // Back in the registry, which covers a retained layer for as long as it holds what a masked paint left.
    if (detachedEntry != null) _detachedHiddenLayers.remove(detachedEntry);
    if (masksCapture) _hideMaskRevision++;
  }

  WeakReference<ContainerLayer>? detachHide(
    RenderRetrecHide hide, {
    required bool masksCapture,
    required ContainerLayer? captureLayer,
    required bool masksParentPicture,
    required bool wasHideEnabled,
  }) {
    WeakReference<ContainerLayer>? retainedEntry;
    if (masksCapture) {
      _hideMaskRevision++;
      final isLayerRetained = captureLayer != null && captureLayer.attached;
      if (isLayerRetained) {
        retainedEntry = WeakReference<ContainerLayer>(captureLayer);
        _detachedHiddenLayers.add(retainedEntry);
      }
      // What it painted directly stays in its parent's picture.
      if (masksParentPicture) _hasDetachedDirectPaint = true;
      // Prune all removals together after the frame has repainted their parents.
      if ((isLayerRetained || masksParentPicture) && !_detachedCleanupScheduled) {
        _detachedCleanupScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback(_cleanUpDetachedHiddenLayers);
      }
    }
    _attachedHides.remove(hide);
    if (wasHideEnabled) hiddenHideRemovals++;
    return retainedEntry;
  }

  void _pruneDetachedHiddenLayers() => _detachedHiddenLayers.removeWhere((entry) => entry.target?.attached != true);

  // Owned by the store, so the pending callback retains no hide. Layers still attached stay until their parent actually
  // repaints.
  void _cleanUpDetachedHiddenLayers(Duration _) {
    _detachedCleanupScheduled = false;
    _hasDetachedDirectPaint = false;
    _pruneDetachedHiddenLayers();
  }
}
