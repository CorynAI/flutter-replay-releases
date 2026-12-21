import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Testable in-RAM state backing `CorynErrorReporterStore`.
final class CorynErrorReporterStoreImpl {
  static const int maxEventsPerWindow = 10;
  static const Duration window = Duration(seconds: 1);

  final Stopwatch _clock = Stopwatch()..start();
  late Duration Function() now = _clockElapsed;

  Duration _windowStart = Duration.zero;
  int _windowCount = 0;
  bool isInstalled = false;
  FlutterExceptionHandler? previousFlutterHandler;
  ui.ErrorCallback? previousDispatcherHandler;
  FlutterExceptionHandler? flutterHandler;
  ui.ErrorCallback? dispatcherHandler;

  Duration _clockElapsed() => _clock.elapsed;

  /// Takes one recording from the window's budget; an attempt counts even if its recording fails.
  bool takeWindowBudget() {
    final time = now();
    if (time - _windowStart >= window) {
      _windowStart = time;
      _windowCount = 0;
    }
    if (_windowCount >= maxEventsPerWindow) return false;
    _windowCount++;
    return true;
  }

  void reset() {
    now = _clockElapsed;
    _windowStart = now();
    _windowCount = 0;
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
