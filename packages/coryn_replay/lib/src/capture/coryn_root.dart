import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../internal/coryn_runtime.dart';

/// Captures its subtree for Coryn session replay. Wrap the whole app: `runApp(CorynRoot(child: MyApp()))`.
///
/// Only content inside `CorynRoot` is recorded; the rest of the screen is black in captures. Dialogs and routes of a
/// `MaterialApp` inside it are included. On platforms without the native SDK it only adds a repaint boundary.
class CorynRoot extends SingleChildRenderObjectWidget {
  const CorynRoot({super.key, required Widget super.child});

  @override
  RenderCorynRoot createRenderObject(BuildContext context) {
    CorynRuntime.instance.attachInBackground();
    return RenderCorynRoot(flutterView: View.of(context), rootElement: context as Element);
  }

  @override
  void updateRenderObject(BuildContext context, RenderCorynRoot renderObject) {
    renderObject
      ..flutterView = View.of(context)
      ..rootElement = context as Element;
  }
}

/// Render object of [CorynRoot]: a repaint boundary whose layer the capture rebuilds.
class RenderCorynRoot extends RenderProxyBox {
  RenderCorynRoot({required this._flutterView, this._rootElement});

  ui.FlutterView get flutterView => _flutterView;
  ui.FlutterView _flutterView;
  set flutterView(ui.FlutterView value) {
    if (identical(_flutterView, value)) return;
    _flutterView = value;
    markNeedsPaint();
  }

  Element? _rootElement;
  set rootElement(Element? value) {
    _rootElement = value;
    if (attached && value != null && identical(CorynRuntime.instance.capture.root, this)) {
      CorynRuntime.instance.ux.attachRoot(value, this);
    }
  }

  @override
  bool get isRepaintBoundary => true;

  /// The layer of the last composited frame, or `null` before the first paint.
  OffsetLayer? get captureLayer => layer as OffsetLayer?;

  bool _isRoutingPointers = false;

  void _handlePointerEvent(PointerEvent event) {
    final ux = CorynRuntime.instance.ux;
    if (event is PointerDownEvent) {
      ux.handlePointerDown(event);
    } else if (event is PointerMoveEvent) {
      ux.handlePointerMove(event);
    } else if (event is PointerUpEvent) {
      ux.handlePointerUp(event);
    } else if (event is PointerCancelEvent) {
      ux.handlePointerCancel(event);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    final capture = CorynRuntime.instance.capture;
    capture.attachRoot(this);
    if (!identical(capture.root, this) || !CorynRuntime.instance.platform.isSupported) return;
    _isRoutingPointers = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
    final element = _rootElement;
    if (element != null) {
      CorynRuntime.instance.ux.attachRoot(element, this);
    }
  }

  @override
  void detach() {
    if (_isRoutingPointers) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointerEvent);
      _isRoutingPointers = false;
    }
    CorynRuntime.instance.ux.detachRoot(this);
    CorynRuntime.instance.capture.detachRoot(this);
    super.detach();
  }
}
