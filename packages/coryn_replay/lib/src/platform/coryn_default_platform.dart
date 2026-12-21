import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'coryn_platform.dart';
import 'method_channel_coryn_platform.dart';
import 'noop_coryn_platform.dart';

/// Resolves whether the current isolate supports native Coryn recording without instantiating [CorynRuntime] or
/// mutating [CorynServiceLocator].
///
/// Only the root (UI) isolate on Android records: other isolates have no UI and cannot receive native callbacks.
abstract final class CorynDefaultPlatform {
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android && ServicesBinding.rootIsolateToken != null;

  static CorynPlatform create() => isSupported ? MethodChannelCorynPlatform() : const NoopCorynPlatform();
}
