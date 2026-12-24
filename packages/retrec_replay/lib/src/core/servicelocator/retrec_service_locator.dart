import 'package:flutter/foundation.dart';

import 'retrec_service_locator_impl.dart';
import 'retrec_service_locator_register_scope.dart';

/// Thin process-scope owner for SDK dependency resolution, mirroring Android's `RetrecServiceLocator`.
///
/// Holds no logic of its own; all behavior lives in [RetrecServiceLocatorImpl].
abstract final class RetrecServiceLocator {
  static final RetrecServiceLocatorImpl _impl = RetrecServiceLocatorImpl();

  static void register(void Function(RetrecServiceLocatorRegisterScope scope) action) => _impl.register(action);

  static T get<T extends Object>({String? key}) => _impl.get<T>(key: key);

  static T? getOrNull<T extends Object>({String? key}) => _impl.getOrNull<T>(key: key);

  static bool isRegistered<T extends Object>({String? key}) => _impl.isRegistered<T>(key: key);

  @visibleForTesting
  static void overrideValue<T extends Object>(T value, {String? key}) => _impl.overrideValue<T>(value, key: key);

  static void reset() => _impl.reset();
}
