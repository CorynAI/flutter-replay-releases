import 'dart:collection';

import 'package:flutter/rendering.dart';

import '../coryn_hide.dart';
import 'coryn_hide_store_impl.dart';

/// Process-scope in-RAM store for attached `RenderCorynHide` registries and detached hidden layers.
///
/// Holds no logic; delegates directly to [CorynHideStoreImpl].
abstract final class CorynHideStore {
  static final CorynHideStoreImpl _impl = CorynHideStoreImpl();

  static int get hiddenHideRemovals => _impl.hiddenHideRemovals;
  static set hiddenHideRemovals(int value) => _impl.hiddenHideRemovals = value;

  static int get hideMaskRevision => _impl.hideMaskRevision;

  static UnmodifiableSetView<RenderCorynHide> get attachedCaptureHides => _impl.attachedCaptureHides;

  static Set<RenderCorynHide> attachedHidesSnapshot() => _impl.attachedHidesSnapshot();

  static bool get hasDetachedHiddenLayers => _impl.hasDetachedHiddenLayers;

  static void bumpMaskRevision() => _impl.bumpMaskRevision();

  static void recordHiddenHideRemoval() => _impl.recordHiddenHideRemoval();

  static void attachHide(
    RenderCorynHide hide,
    WeakReference<ContainerLayer>? detachedEntry, {
    required bool masksCapture,
  }) => _impl.attachHide(hide, detachedEntry, masksCapture: masksCapture);

  static WeakReference<ContainerLayer>? detachHide(
    RenderCorynHide hide, {
    required bool masksCapture,
    required ContainerLayer? captureLayer,
    required bool masksParentPicture,
    required bool wasHideEnabled,
  }) => _impl.detachHide(
    hide,
    masksCapture: masksCapture,
    captureLayer: captureLayer,
    masksParentPicture: masksParentPicture,
    wasHideEnabled: wasHideEnabled,
  );
}
