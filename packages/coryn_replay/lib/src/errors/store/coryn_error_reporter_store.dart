import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'coryn_error_reporter_store_impl.dart';

/// Process-scope in-RAM store for `CorynErrorReporter` state. Holds no logic; delegates to [CorynErrorReporterStoreImpl].
abstract final class CorynErrorReporterStore {
  static final CorynErrorReporterStoreImpl _impl = CorynErrorReporterStoreImpl();

  static Duration Function() get now => _impl.now;
  static set now(Duration Function() value) => _impl.now = value;

  static bool get isInstalled => _impl.isInstalled;
  static set isInstalled(bool value) => _impl.isInstalled = value;

  static FlutterExceptionHandler? get previousFlutterHandler => _impl.previousFlutterHandler;
  static set previousFlutterHandler(FlutterExceptionHandler? value) => _impl.previousFlutterHandler = value;

  static ui.ErrorCallback? get previousDispatcherHandler => _impl.previousDispatcherHandler;
  static set previousDispatcherHandler(ui.ErrorCallback? value) => _impl.previousDispatcherHandler = value;

  static FlutterExceptionHandler? get flutterHandler => _impl.flutterHandler;
  static set flutterHandler(FlutterExceptionHandler? value) => _impl.flutterHandler = value;

  static ui.ErrorCallback? get dispatcherHandler => _impl.dispatcherHandler;
  static set dispatcherHandler(ui.ErrorCallback? value) => _impl.dispatcherHandler = value;

  static bool takeWindowBudget() => _impl.takeWindowBudget();

  static void reset() => _impl.reset();
}
