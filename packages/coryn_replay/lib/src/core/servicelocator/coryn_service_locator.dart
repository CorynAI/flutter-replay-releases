import 'package:flutter/foundation.dart';

import 'coryn_service_locator_impl.dart';
import 'coryn_service_locator_register_scope.dart';

/// Thin process-scope owner for SDK dependency resolution, mirroring Android's `CorynServiceLocator`.
///
/// Holds no logic of its own; all behavior lives in [CorynServiceLocatorImpl].
abstract final class CorynServiceLocator {
  static final CorynServiceLocatorImpl _impl = CorynServiceLocatorImpl();

  static void register(void Function(CorynServiceLocatorRegisterScope scope) action) => _impl.register(action);

  static T get<T extends Object>({String? key}) => _impl.get<T>(key: key);

  static T? getOrNull<T extends Object>({String? key}) => _impl.getOrNull<T>(key: key);

  static bool isRegistered<T extends Object>({String? key}) => _impl.isRegistered<T>(key: key);

  @visibleForTesting
  static void overrideValue<T extends Object>(T value, {String? key}) => _impl.overrideValue<T>(value, key: key);

  static void reset() => _impl.reset();
}
