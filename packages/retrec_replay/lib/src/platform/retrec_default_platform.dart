import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'method_channel_retrec_platform.dart';
import 'noop_retrec_platform.dart';
import 'retrec_platform.dart';

/// Resolves whether the current isolate supports native Retrec recording without instantiating [RetrecRuntime] or
/// mutating [RetrecServiceLocator].
///
/// Only the root (UI) isolate on Android records: other isolates have no UI and cannot receive native callbacks.
abstract final class RetrecDefaultPlatform {
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android && ServicesBinding.rootIsolateToken != null;

  static RetrecPlatform create() => isSupported ? MethodChannelRetrecPlatform() : const NoopRetrecPlatform();
}
