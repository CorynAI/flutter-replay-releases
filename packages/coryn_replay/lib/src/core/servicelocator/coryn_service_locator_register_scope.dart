import 'coryn_service_locator_register_scope_impl.dart';

/// Registration scope passed to `CorynServiceLocator.register`.
final class CorynServiceLocatorRegisterScope {
  CorynServiceLocatorRegisterScope(this._impl);

  final CorynServiceLocatorRegisterScopeImpl _impl;

  void single<T extends Object>(T Function() factory, {String? key}) => _impl.single<T>(factory, key: key);

  void singleValue<T extends Object>(T value, {String? key}) => _impl.singleValue<T>(value, key: key);

  void factory<T extends Object>(T Function() factory, {String? key}) => _impl.factory<T>(factory, key: key);

  T get<T extends Object>({String? key}) => _impl.get<T>(key: key);
}
