import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'retrec_error_reporter_store_impl.dart';

/// Process-scope in-RAM store for `RetrecErrorReporter` state. Holds no logic; delegates to [RetrecErrorReporterStoreImpl].
abstract final class RetrecErrorReporterStore {
  static final RetrecErrorReporterStoreImpl _impl = RetrecErrorReporterStoreImpl();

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

  static void reset() => _impl.reset();
}
