import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../internal/retrec_runtime.dart';
import 'retrec_state.dart';

/// Provides a state while this widget is mounted, also while a route above covers it; the Android
/// `RetrecStateProviderRoot` provides only from resume to pause.
///
/// Scopes that give one id the same provider share its registration, which ends when the last of them leaves. A scope
/// with another provider replaces the registration; the scopes it replaced then leave without removing it.
class RetrecStateScope extends StatefulWidget {
  const RetrecStateScope({super.key, required this.stateId, required this.provider, required this.child});

  final String stateId;
  final RetrecStateProvider<RetrecState> provider;
  final Widget child;

  @override
  State<RetrecStateScope> createState() => _RetrecStateScopeState();
}

class _RetrecStateScopeState extends State<RetrecStateScope> {
  @override
  void initState() {
    super.initState();
    _provide();
  }

  @override
  void didUpdateWidget(RetrecStateScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isSame = oldWidget.stateId == widget.stateId && identical(oldWidget.provider, widget.provider);
    if (isSame) return;
    // The new id first: a provider kept under a new id is then never without a registration, so it is not disposed.
    _provide();
    if (oldWidget.stateId != widget.stateId) _release(oldWidget.stateId);
  }

  @override
  void dispose() {
    _release(widget.stateId);
    super.dispose();
  }

  void _provide() {
    final runtime = RetrecRuntime.instance;
    if (!runtime.platform.isSupported) return;
    runtime.attachInBackground();
    runtime.sampler.provide(widget.stateId, widget.provider, owner: this);
  }

  void _release(String stateId) => RetrecRuntime.instance.sampler.release(stateId, this);

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A provider reading a [ValueListenable] and mapping its value to a [RetrecState].
///
/// [toState] runs only when the value changes (by identity), so the sampler compares the cached state cheaply.
final class RetrecValueListenableStateProvider<T> implements RetrecStateProvider<RetrecState> {
  RetrecValueListenableStateProvider(this.listenable, this.toState);

  final ValueListenable<T> listenable;
  final RetrecState? Function(T value) toState;
  Object? _lastValue = _none;
  RetrecState? _lastState;

  // Not const: a canonical `const Object()` would equal an app's initial value.
  static final Object _none = Object();

  /// A throwing [toState] caches nothing, so the next read (after the sampler's failure backoff) maps the value again.
  @override
  RetrecState? getState() {
    final value = listenable.value;
    if (identical(value, _lastValue)) return _lastState;
    final state = toState(value);
    _lastValue = value;
    _lastState = state;
    return state;
  }

  @override
  void onProviderRemove() {}
}
