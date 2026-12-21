import 'coryn_service_locator_component.dart';
import 'coryn_service_locator_register_scope.dart';
import 'coryn_service_locator_register_scope_impl.dart';

/// Backing implementation of `CorynServiceLocator`, mirroring Android's `CorynServiceLocatorImpl`.
///
/// Uses `(Type, String?)` record keys so lookups remain safe under Dart `--obfuscate`.
final class CorynServiceLocatorImpl {
  final Map<(Type, String?), CorynServiceLocatorComponent<Object>> _components =
      <(Type, String?), CorynServiceLocatorComponent<Object>>{};

  void register(void Function(CorynServiceLocatorRegisterScope scope) action) {
    final scope = CorynServiceLocatorRegisterScope(CorynServiceLocatorRegisterScopeImpl(_components, get));
    action(scope);
  }

  /// Replaces an existing binding (or creates one) — primarily for tests and runtime re-initialization.
  void overrideValue<T extends Object>(T value, {String? key}) {
    _components[(T, key)] = CorynServiceLocatorSingleValue<T>(value);
  }

  T get<T extends Object>({String? key}) {
    final component = _components[(T, key)];
    if (component == null) {
      throw StateError('No component registered in CorynServiceLocator for $T (key: $key)');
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
