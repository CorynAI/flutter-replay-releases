/// Binding component stored inside `RetrecServiceLocatorImpl`.
sealed class RetrecServiceLocatorComponent<T extends Object> {
  T get value;
}

/// Holds an already constructed singleton instance.
final class RetrecServiceLocatorSingleValue<T extends Object> extends RetrecServiceLocatorComponent<T> {
  RetrecServiceLocatorSingleValue(this.value);

  @override
  final T value;
}

/// Lazily constructs and caches a single instance on first resolution.
final class RetrecServiceLocatorSingle<T extends Object> extends RetrecServiceLocatorComponent<T> {
  RetrecServiceLocatorSingle(this._factory);

  final T Function() _factory;
  T? _cached;

  @override
  T get value => _cached ??= _factory();
}

/// Constructs a fresh instance on every resolution.
final class RetrecServiceLocatorFactory<T extends Object> extends RetrecServiceLocatorComponent<T> {
  RetrecServiceLocatorFactory(this._factory);

  final T Function() _factory;

  @override
  T get value => _factory();
}
