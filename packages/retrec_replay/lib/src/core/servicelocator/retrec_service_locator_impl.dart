import 'retrec_service_locator_component.dart';
import 'retrec_service_locator_register_scope.dart';
import 'retrec_service_locator_register_scope_impl.dart';

/// Backing implementation of `RetrecServiceLocator`, mirroring Android's `RetrecServiceLocatorImpl`.
///
/// Uses `(Type, String?)` record keys so lookups remain safe under Dart `--obfuscate`.
final class RetrecServiceLocatorImpl {
  final Map<(Type, String?), RetrecServiceLocatorComponent<Object>> _components =
      <(Type, String?), RetrecServiceLocatorComponent<Object>>{};

  void register(void Function(RetrecServiceLocatorRegisterScope scope) action) {
    final scope = RetrecServiceLocatorRegisterScope(RetrecServiceLocatorRegisterScopeImpl(_components, get));
    action(scope);
  }

  /// Replaces an existing binding (or creates one) — primarily for tests and runtime re-initialization.
  void overrideValue<T extends Object>(T value, {String? key}) {
    _components[(T, key)] = RetrecServiceLocatorSingleValue<T>(value);
  }

  T get<T extends Object>({String? key}) {
    final component = _components[(T, key)];
    if (component == null) {
      throw StateError('No component registered in RetrecServiceLocator for $T (key: $key)');
    }
    return component.value as T;
  }

  T? getOrNull<T extends Object>({String? key}) {
    final component = _components[(T, key)];
    return component?.value as T?;
  }

  bool isRegistered<T extends Object>({String? key}) => _components.containsKey((T, key));

  void reset() => _components.clear();
}
