import 'retrec_service_locator_component.dart';

/// Backing implementation of `RetrecServiceLocatorRegisterScope`.
final class RetrecServiceLocatorRegisterScopeImpl {
  RetrecServiceLocatorRegisterScopeImpl(this._components, this._resolve);

  final Map<(Type, String?), RetrecServiceLocatorComponent<Object>> _components;
  final T Function<T extends Object>({String? key}) _resolve;

  void single<T extends Object>(T Function() factory, {String? key}) {
    final fullKey = (T, key);
    if (!_components.containsKey(fullKey)) {
      _components[fullKey] = RetrecServiceLocatorSingle<T>(factory);
    }
  }

  void singleValue<T extends Object>(T value, {String? key}) {
    final fullKey = (T, key);
    if (!_components.containsKey(fullKey)) {
      _components[fullKey] = RetrecServiceLocatorSingleValue<T>(value);
    }
  }

  void factory<T extends Object>(T Function() factory, {String? key}) {
    final fullKey = (T, key);
    if (!_components.containsKey(fullKey)) {
      _components[fullKey] = RetrecServiceLocatorFactory<T>(factory);
    }
  }

  T get<T extends Object>({String? key}) => _resolve<T>(key: key);
}
