import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Testable in-RAM state backing `RetrecErrorReporterStore`.
final class RetrecErrorReporterStoreImpl {
  bool isInstalled = false;
  FlutterExceptionHandler? previousFlutterHandler;
  ui.ErrorCallback? previousDispatcherHandler;
  FlutterExceptionHandler? flutterHandler;
  ui.ErrorCallback? dispatcherHandler;

  void reset() {
    if (!isInstalled) return;
    if (FlutterError.onError == flutterHandler) FlutterError.onError = previousFlutterHandler;
    final dispatcher = ui.PlatformDispatcher.instance;
    if (dispatcher.onError == dispatcherHandler) dispatcher.onError = previousDispatcherHandler;
    isInstalled = false;
    previousFlutterHandler = null;
    previousDispatcherHandler = null;
    flutterHandler = null;
    dispatcherHandler = null;
  }
}
