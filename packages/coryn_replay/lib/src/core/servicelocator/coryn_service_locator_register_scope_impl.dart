import 'coryn_service_locator_component.dart';

/// Backing implementation of `CorynServiceLocatorRegisterScope`.
final class CorynServiceLocatorRegisterScopeImpl {
  CorynServiceLocatorRegisterScopeImpl(this._components, this._resolve);

  final Map<(Type, String?), CorynServiceLocatorComponent<Object>> _components;
  final T Function<T extends Object>({String? key}) _resolve;

  void single<T extends Object>(T Function() factory, {String? key}) {
    final fullKey = (T, key);
    if (!_components.containsKey(fullKey)) {
      _components[fullKey] = CorynServiceLocatorSingle<T>(factory);
    }
  }

  void singleValue<T extends Object>(T value, {String? key}) {
    final fullKey = (T, key);
    if (!_components.containsKey(fullKey)) {
      _components[fullKey] = CorynServiceLocatorSingleValue<T>(value);
    }
  }

  void factory<T extends Object>(T Function() factory, {String? key}) {
    final fullKey = (T, key);
    if (!_components.containsKey(fullKey)) {
      _components[fullKey] = CorynServiceLocatorFactory<T>(factory);
    }
  }

  T get<T extends Object>({String? key}) => _resolve<T>(key: key);
}
