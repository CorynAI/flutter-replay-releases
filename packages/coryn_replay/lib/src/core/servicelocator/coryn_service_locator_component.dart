/// Binding component stored inside `CorynServiceLocatorImpl`.
sealed class CorynServiceLocatorComponent<T extends Object> {
  T get value;
}

/// Holds an already constructed singleton instance.
final class CorynServiceLocatorSingleValue<T extends Object> extends CorynServiceLocatorComponent<T> {
  CorynServiceLocatorSingleValue(this.value);

  @override
  final T value;
}

/// Lazily constructs and caches a single instance on first resolution.
final class CorynServiceLocatorSingle<T extends Object> extends CorynServiceLocatorComponent<T> {
  CorynServiceLocatorSingle(this._factory);

  final T Function() _factory;
  T? _cached;

  @override
  T get value => _cached ??= _factory();
}

/// Constructs a fresh instance on every resolution.
final class CorynServiceLocatorFactory<T extends Object> extends CorynServiceLocatorComponent<T> {
  CorynServiceLocatorFactory(this._factory);

  final T Function() _factory;

  @override
  T get value => _factory();
}
