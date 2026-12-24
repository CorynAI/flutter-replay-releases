import 'dart:collection';

import 'package:flutter/rendering.dart';

import '../retrec_hide.dart';
import 'retrec_hide_store_impl.dart';

/// Process-scope in-RAM store for attached `RenderRetrecHide` registries and detached hidden layers.
///
/// Holds no logic; delegates directly to [RetrecHideStoreImpl].
abstract final class RetrecHideStore {
  static final RetrecHideStoreImpl _impl = RetrecHideStoreImpl();

  static int get hiddenHideRemovals => _impl.hiddenHideRemovals;
  static set hiddenHideRemovals(int value) => _impl.hiddenHideRemovals = value;

  static int get hideMaskRevision => _impl.hideMaskRevision;

  static UnmodifiableSetView<RenderRetrecHide> get attachedCaptureHides => _impl.attachedCaptureHides;

  static Set<RenderRetrecHide> attachedHidesSnapshot() => _impl.attachedHidesSnapshot();

  static bool get hasDetachedHiddenLayers => _impl.hasDetachedHiddenLayers;

  static void bumpMaskRevision() => _impl.bumpMaskRevision();

  static void recordHiddenHideRemoval() => _impl.recordHiddenHideRemoval();

  static void attachHide(
    RenderRetrecHide hide,
    WeakReference<ContainerLayer>? detachedEntry, {
    required bool masksCapture,
  }) => _impl.attachHide(hide, detachedEntry, masksCapture: masksCapture);

  static WeakReference<ContainerLayer>? detachHide(
    RenderRetrecHide hide, {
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
