/// Values recorded with a screen, like an Android `Bundle` of screen arguments. They are recorded unredacted, so never
/// put private data. A later `put` does not change a screen already registered with these arguments.
///
/// The Android SDK records the screen's arguments as unreadable, as it does for its own screens, when their JSON form
/// is longer than it accepts (4,096 characters) or holds a double that is not finite (NaN,
/// infinity).
final class RetrecScreenArguments {
  RetrecScreenArguments();

  final Map<String, Object> _values = <String, Object>{};

  void putString(String key, String value) => _values[key] = value;

  void putInt(String key, int value) => _values[key] = value;

  void putDouble(String key, double value) => _values[key] = value;

  void putBoolean(String key, bool value) => _values[key] = value;

  /// NaN equals NaN here, so an equal bundle rebuilt in `build` does not register a `RetrecScreen` again.
  static bool _isSame(Object a, Object? b) {
    if (a is double && b is double) return a == b || (a.isNaN && b.isNaN);
    return a is! double && b is! double && a == b;
  }

  static bool _sameValues(Map<String, Object> a, Map<String, Object> b) {
    return a.length == b.length && a.entries.every((entry) => _isSame(entry.value, b[entry.key]));
  }

  @override
  bool operator ==(Object other) => other is RetrecScreenArguments && _sameValues(_values, other._values);

  @override
  int get hashCode => Object.hashAllUnordered(
    _values.entries.map((entry) {
      final value = entry.value;
      return Object.hash(entry.key, value is double && value.isNaN ? 0 : value);
    }),
  );
}

/// A copy of the values of [arguments], for the SDK; not exported.
Map<String, Object> retrecScreenArgumentValues(RetrecScreenArguments arguments) =>
    Map<String, Object>.of(arguments._values);

/// Whether [arguments] hold [values] (a copy taken by [retrecScreenArgumentValues]), by the bundle's equality; not
/// exported.
bool retrecScreenArgumentsHold(RetrecScreenArguments? arguments, Map<String, Object>? values) {
  if (arguments == null || values == null) return arguments == null && values == null;
  return RetrecScreenArguments._sameValues(arguments._values, values);
}
