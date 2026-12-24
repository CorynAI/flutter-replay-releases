import 'package:collection/collection.dart';

/// A recorded state snapshot.
///
/// Instances must be immutable: the SDK keeps returned snapshots and compares them with `==` to detect changes.
/// `==` must agree with [toJson]: two equal states must produce the same JSON, and states with different JSON must
/// not be equal. This is the same contract as the Android `RetrecState`.
abstract interface class RetrecState {
  /// JSON-encodable value (`Map`, `List`, `String`, `num`, `bool` or `null`) describing this state.
  ///
  /// For a provider's state it is called when the state is written into a batch sent to native (a newer sample replaces
  /// a value still waiting for its batch), and for an event's state once per `Retrec.addEvent` while recording has not
  /// stopped. A provider's state JSON may have at most 204,800 characters and 64 nesting levels: a longer one is
  /// recorded as a failure of its provider and, if it is the first failure of an id registered without a break, handed
  /// to `FlutterError.reportError` (Flutter's default handler prints nothing in release builds; an app's
  /// `FlutterError.onError` still receives it), a deeper one is sent and the Android SDK records it as a failure of its
  /// provider. For an event's state, a `toJson` that throws (or a value `jsonEncode` rejects) is handed to
  /// `FlutterError.reportError` every time and the event is sent without a state; a state whose JSON exceeds the
  /// Android SDK's size or nesting limit makes Android drop the whole event.
  Object? toJson();
}

/// Supplies the current value of a state.
///
/// While a session records, [getState] runs on the UI isolate at most every 100 ms while the app is visible (every
/// second while it is in the background), so it must be cheap and synchronous. Return the same instance while nothing
/// changed: `identical` is checked before `==`.
abstract interface class RetrecStateProvider<S extends RetrecState> {
  /// Current state, or `null` when the state is unavailable. Returning `null` ends the state on the timeline.
  ///
  /// Only read: [getState], and `toJson` and `==` of the returned states, must not register, replace or remove Retrec
  /// providers (`Retrec.provideState`, `Retrec.removeState`, `RetrecStateScope` changes), directly or indirectly.
  S? getState();

  /// Called once after the provider was removed or replaced under every id it was registered with.
  void onProviderRemove();
}

/// A [RetrecStateProvider] backed by a callback.
final class RetrecCallbackStateProvider<S extends RetrecState> implements RetrecStateProvider<S> {
  RetrecCallbackStateProvider(this._getState, {this._onProviderRemove});

  final S? Function() _getState;
  final void Function()? _onProviderRemove;

  @override
  S? getState() => _getState();

  @override
  void onProviderRemove() => _onProviderRemove?.call();
}

/// A [RetrecState] holding a JSON-encodable value.
///
/// Equality compares the value deeply, which costs more than comparing purpose-built immutable classes. Prefer your
/// own immutable states with a cheap `==` for states read every tick.
final class RetrecJsonState implements RetrecState {
  /// [value] must not be modified after it is passed here.
  const RetrecJsonState(this.value);

  final Object? value;

  static const DeepCollectionEquality _equality = DeepCollectionEquality();

  @override
  Object? toJson() => value;

  @override
  bool operator ==(Object other) => other is RetrecJsonState && _equality.equals(value, other.value);

  @override
  int get hashCode => _equality.hash(value);

  @override
  String toString() => 'RetrecJsonState($value)';
}
