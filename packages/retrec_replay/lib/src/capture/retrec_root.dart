import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../internal/retrec_runtime.dart';

/// Captures its subtree for Retrec session replay. Wrap the whole app: `runApp(RetrecRoot(child: MyApp()))`.
///
/// Only content inside `RetrecRoot` is recorded; the rest of the screen is black in captures. Dialogs and routes of a
/// `MaterialApp` inside it are included. On platforms without the native SDK it only adds a repaint boundary.
class RetrecRoot extends SingleChildRenderObjectWidget {
  const RetrecRoot({super.key, required Widget super.child});

  @override
  RenderRetrecRoot createRenderObject(BuildContext context) {
    RetrecRuntime.instance.attachInBackground();
    return RenderRetrecRoot(flutterView: View.of(context), rootElement: context as Element);
  }

  @override
  void updateRenderObject(BuildContext context, RenderRetrecRoot renderObject) {
    renderObject
      ..flutterView = View.of(context)
      ..rootElement = context as Element;
  }
}

/// Render object of [RetrecRoot]: a repaint boundary whose layer the capture rebuilds.
class RenderRetrecRoot extends RenderProxyBox {
  RenderRetrecRoot({required this._flutterView, this._rootElement});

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
    if (attached && value != null && identical(RetrecRuntime.instance.capture.root, this)) {
      RetrecRuntime.instance.ux.attachRoot(value, this);
    }
  }

  @override
  bool get isRepaintBoundary => true;

  /// The layer of the last composited frame, or `null` before the first paint.
  OffsetLayer? get captureLayer => layer as OffsetLayer?;

  bool _isRoutingPointers = false;

  /// Flutter's hit test of the event being dispatched, if it reached this root.
  HitTestResult? _hits;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_isRoutingPointers) _hits = result;
    return super.hitTest(result, position: position);
  }

  void _handlePointerEvent(PointerEvent event) {
    final ux = RetrecRuntime.instance.ux;
    try {
      if (event is PointerDownEvent) {
        ux.handlePointerDown(event, hits: _hits);
      } else if (event is PointerMoveEvent) {
        ux.handlePointerMove(event);
      } else if (event is PointerUpEvent) {
        ux.handlePointerUp(event);
      } else if (event is PointerCancelEvent) {
        ux.handlePointerCancel(event);
      }
    } finally {
      // Last: the inspection above runs a hit test of its own, which must not pass for that of the next event.
      _hits = null;
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    final capture = RetrecRuntime.instance.capture;
    capture.attachRoot(this);
    if (!identical(capture.root, this) || !RetrecRuntime.instance.platform.isSupported) return;
    _isRoutingPointers = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
    final element = _rootElement;
    if (element != null) {
      RetrecRuntime.instance.ux.attachRoot(element, this);
    }
  }

  @override
  void detach() {
    if (_isRoutingPointers) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointerEvent);
      _isRoutingPointers = false;
    }
    RetrecRuntime.instance.ux.detachRoot(this);
    RetrecRuntime.instance.capture.detachRoot(this);
    super.detach();
  }
}
