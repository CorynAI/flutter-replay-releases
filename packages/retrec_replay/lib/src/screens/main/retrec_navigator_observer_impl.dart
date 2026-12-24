import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../configuration.dart';
import '../../errors/retrec_app_errors.dart';
import '../../internal/retrec_runtime.dart';
import '../retrec_screen_arguments.dart';
import '../retrec_screen_registration.dart';

/// Internal implementation backing [RetrecNavigatorObserver].
final class RetrecNavigatorObserverImpl {
  RetrecNavigatorObserverImpl({
    required this.screenName,
    required this.screenArguments,
    required this.screenRecordingConfiguration,
  });

  final String? Function(Route<dynamic> route) screenName;
  final RetrecScreenArguments? Function(Route<dynamic> route)? screenArguments;
  final RetrecScreenRecordingConfiguration Function(Route<dynamic> route)? screenRecordingConfiguration;

  /// Every route of the navigator, bottom to top.
  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  /// The registered screens, bottom to top: the top-most page and the named popups above it.
  final List<(Route<dynamic>, RetrecScreenRegistrationImpl?)> _screens =
      <(Route<dynamic>, RetrecScreenRegistrationImpl?)>[];

  /// Replaced registrations, unregistered once their route left the screen and native acknowledged every current one.
  final List<(Route<dynamic>, RetrecScreenRegistrationImpl)> _pendingRelease =
      <(Route<dynamic>, RetrecScreenRegistrationImpl)>[];

  /// Popped or removed routes whose exit transition may still show them.
  final Set<Route<dynamic>> _leaving = <Route<dynamic>>{};

  /// Screen routes whose enter transition may still show the routes they replace, with their status listener.
  final Map<TransitionRoute<dynamic>, AnimationStatusListener> _entering =
      <TransitionRoute<dynamic>, AnimationStatusListener>{};

  /// Those of [_entering] that `Navigator.replace` left partway: it gives the new route the animation value of the old
  /// one and never runs its transition, so its end may never come. The routes below can show for as long.
  final Set<Route<dynamic>> _stuck = <Route<dynamic>>{};

  /// For a route whose screen was replaced while the route stayed in the navigator: the screens registered above that
  /// screen at that moment, in order. Weak, so screens unregistered since are not kept.
  final Expando<List<WeakReference<RetrecScreenRegistrationImpl>>> _shownBefore =
      Expando<List<WeakReference<RetrecScreenRegistrationImpl>>>();

  /// Routes not yet asked whether they block UI captures, and those that do, until Flutter disposes them (also after
  /// they left the navigator: a transition may still draw them). Only with a [screenRecordingConfiguration] callback
  /// and while the runtime asks capture guards.
  final Set<Route<dynamic>> _unclassified = <Route<dynamic>>{};
  final Set<Route<dynamic>> _restricted = <Route<dynamic>>{};

  /// Watched routes that left the navigator and are not disposed yet.
  final Set<Route<dynamic>> _departed = <Route<dynamic>>{};

  final Expando<bool> _blocksUiCaptures = Expando<bool>();

  /// Routes whose disposal already ends their watch, so a route watched again gets no second completion listener.
  final Expando<bool> _isForgottenOnCompletion = Expando<bool>();

  /// Routes whose [screenName], [screenRecordingConfiguration] or [screenArguments] threw. A Navigator notification
  /// must not throw: that interrupts the navigation and leaves this observer's lists behind the Navigator's.
  final Expando<bool> _isNameUnknown = Expando<bool>();
  final Expando<bool> _isRecordingUnknown = Expando<bool>();
  final Expando<bool> _isArgumentsUnknown = Expando<bool>();

  /// The recording configuration of a route without a name, read once.
  final Expando<RetrecScreenRecordingConfiguration> _unnamedRecordings = Expando<RetrecScreenRecordingConfiguration>();

  /// The Screen name of a route that restricts recording and has no name, as Android names a destination without one.
  static const String _unknownScreenName = 'Unknown';

  static const RetrecScreenRecordingConfiguration _unknownRecording = RetrecScreenRecordingConfiguration(
    enableTouchRecording: false,
    enableUiCapturesRecording: false,
  );

  bool _isGuardInstalled = false;
  bool _isCheckScheduled = false;
  bool _isRetryScheduled = false;

  /// Routes watched for UI-capture restrictions, for tests.
  int get watchedRouteCount => _unclassified.length + _restricted.length;

  /// A declarative `Navigator.pages` update can add a page below the top one; no [previousRoute] means at the bottom.
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final previousIndex = previousRoute == null ? -1 : _routes.indexOf(previousRoute);
    final isUnknownPrevious = previousRoute != null && previousIndex < 0;
    if (isUnknownPrevious) {
      _routes.add(route);
    } else {
      _routes.insert(previousIndex + 1, route);
    }
    _watch(route);
    _update();
  }

  /// A `Navigator.pages` update can reorder existing routes without pushing or popping them. Flutter keeps the pageless
  /// routes (dialogs, pushed routes) of a page after it, so the new top's page moves to the top with them. When it
  /// reassembles the history, Flutter reverses the pageless routes of the top page: the new top is then the lowest of
  /// them (removals are reported before this callback, so a pop never leaves the top below other routes).
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final topIndex = _routes.indexOf(topRoute);
    if (topIndex < 0) return;
    var start = topIndex;
    while (start > 0 && !_isPage(_routes[start])) {
      start--;
    }
    var end = topIndex + 1;
    while (end < _routes.length && !_isPage(_routes[end])) {
      end++;
    }
    final group = _routes.sublist(start, end);
    _routes.removeRange(start, end);
    final pagelessStart = _isPage(group.first) ? 1 : 0;
    final isReversed = group.length - pagelessStart > 1 && identical(group[pagelessStart], topRoute);
    final pageless = group.sublist(pagelessStart);
    _routes
      ..addAll(group.sublist(0, pagelessStart))
      ..addAll(isReversed ? pageless.reversed : pageless);
    _update();
  }

  static bool _isPage(Route<dynamic> route) => route.settings is Page<Object?>;

  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _depart(route);
    _trackLeaving(route);
    _update();
  }

  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _depart(route);
    _trackLeaving(route);
    _update();
  }

  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) {
      _stopEntering(oldRoute);
      _depart(oldRoute);
    }
    if (newRoute != null) {
      _watch(newRoute);
      if (_isPartway(newRoute)) _stuck.add(newRoute);
    }
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute == null) {
      if (index >= 0) _routes.removeAt(index);
    } else if (index >= 0) {
      _routes[index] = newRoute;
    } else {
      _routes.add(newRoute);
    }
    _update();
  }

  /// Ends the current screen and forgets the routes. Safe to call more than once.
  void dispose() {
    _removeGuard();
    _unclassified.clear();
    _restricted.clear();
    _departed.clear();
    _unregisterFrom(0);
    _routes.clear();
    for (final (_, registration) in _pendingRelease) {
      registration.unregister();
    }
    _pendingRelease.clear();
    _leaving.clear();
    for (final route in List<Route<dynamic>>.of(_entering.keys)) {
      _stopEntering(route);
    }
    _stuck.clear();
  }

  void _trackEntering(Route<dynamic> route) {
    if (route is! TransitionRoute<dynamic>) return;
    final animation = route.animation;
    if (animation == null || _entering.containsKey(route)) return;
    if (animation.isCompleted) return _releaseCovered(route);
    void listener(AnimationStatus status) {
      final isMeasured = route is ModalRoute<dynamic> && route.offstage;
      if (isMeasured || status == AnimationStatus.forward || status == AnimationStatus.reverse) return;
      final wasStuck = _stuck.contains(route);
      _stopEntering(route);
      if (status == AnimationStatus.completed) _releaseCovered(route);
      wasStuck ? _update() : _releaseIfAcknowledged();
    }

    _entering[route] = listener;
    animation.addStatusListener(listener);
  }

  /// [route] is fully shown: if opaque, it covers every route below, so one whose transition never ends is not waited
  /// for. One that still animates is: [route] can leave before that, and the routes below show again.
  void _releaseCovered(TransitionRoute<dynamic> route) {
    if (!route.opaque || (route is ModalRoute<dynamic> && route.offstage)) return;
    for (final below in _routes.take(math.max(0, _routes.indexOf(route)))) {
      // ignore: invalid_use_of_protected_member
      final isAnimating = below is TransitionRoute<dynamic> && (below.controller?.isAnimating ?? false);
      if (!isAnimating && !_stuck.contains(below)) _stopEntering(below);
    }
  }

  /// Whether `Navigator.replace` left [route] partway: a pushed or replacing route animates when it is reported.
  static bool _isPartway(Route<dynamic> route) {
    if (route is! TransitionRoute<dynamic>) return false;
    // ignore: invalid_use_of_protected_member
    final isAnimating = route.controller?.isAnimating ?? true;
    return !isAnimating && !(route.animation?.isCompleted ?? true);
  }

  void _stopEntering(Route<dynamic> route) {
    _stuck.remove(route);
    final listener = _entering.remove(route);
    if (listener == null || route is! TransitionRoute<dynamic>) return;
    route.animation?.removeStatusListener(listener);
  }

  void _trackLeaving(Route<dynamic> route) {
    _stopEntering(route);
    if (route is! TransitionRoute<dynamic> || !_leaving.add(route)) return;
    route.completed.whenComplete(() {
      _leaving.remove(route);
      _releaseIfAcknowledged();
    }).ignore();
  }

  /// The route is classified in the first frame after Flutter installed it (a route added below an animating top
  /// can wait several frames).
  void _watch(Route<dynamic> route) {
    if (screenRecordingConfiguration == null) return;
    final runtime = RetrecRuntime.instance;
    if (!runtime.isAskingCaptureGuards) return;
    _unclassified.add(route);
    _guard(route, runtime);
  }

  void _guard(Route<dynamic> route, RetrecRuntime runtime) {
    if (route is TransitionRoute<dynamic> && _isForgottenOnCompletion[route] == null) {
      _isForgottenOnCompletion[route] = true;
      route.completed.whenComplete(() => _forget(route)).ignore();
    }
    if (_isGuardInstalled) return;
    _isGuardInstalled = true;
    runtime.addCaptureGuard(this, _isRestrictedRouteShown, _dropWatched);
  }

  /// A callback that throws makes the route restricting, also after it was found not restricting: a route still
  /// unclassified is classified from [_blocksUiCaptures], and one the guard stopped watching is watched again as
  /// restricted.
  void _restrictUnknown(Route<dynamic> route) {
    if (screenRecordingConfiguration == null) return;
    _blocksUiCaptures[route] = true;
    if (_unclassified.contains(route) || _restricted.contains(route)) return;
    final runtime = RetrecRuntime.instance;
    if (!runtime.isAskingCaptureGuards) return;
    _restricted.add(route);
    _guard(route, runtime);
  }

  /// Flutter disposes a route that never mounted at the end of the navigation that removed it, and one that did in a
  /// microtask after the frame that unmounts its entries (a frame may have evaluated the guard before that). So the
  /// departed routes are checked in a microtask, then after each later frame until all are disposed; no frame is
  /// needed for the first check (none runs while the app is paused).
  void _depart(Route<dynamic> route) {
    if (!_unclassified.contains(route) && !_restricted.contains(route)) return;
    if (route.navigator == null) return _forget(route);
    _departed.add(route);
    if (_isCheckScheduled) return;
    _isCheckScheduled = true;
    scheduleMicrotask(() {
      _isCheckScheduled = false;
      _prune();
    });
  }

  void _prune() {
    for (final route in List<Route<dynamic>>.of(_departed)) {
      if (route.navigator == null) _forget(route);
    }
    if (_departed.isEmpty || _isRetryScheduled) return;
    _isRetryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        _isRetryScheduled = false;
        _prune();
      });
    });
  }

  void _dropWatched() {
    _isGuardInstalled = false;
    _unclassified.clear();
    _restricted.clear();
    _departed.clear();
  }

  void _forget(Route<dynamic> route) {
    _unclassified.remove(route);
    _restricted.remove(route);
    _departed.remove(route);
    if (_unclassified.isEmpty && _restricted.isEmpty) _removeGuard();
  }

  bool _isRestricting(Route<dynamic> route) {
    final cached = _blocksUiCaptures[route];
    if (cached != null) return cached;
    final name = _nameOf(route);
    if (_isNameUnknown[route] ?? false) return _blocksUiCaptures[route] = true;
    final recording = name == null ? _unnamedRecordingOf(route) : _recordingOf(route);
    return _blocksUiCaptures[route] = !recording.enableUiCapturesRecording;
  }

  /// Asked in every frame, after it was built, painted and finalized and before a capture: whether a restricted route
  /// that holds no registration is drawn in it. A route not installed yet waits while it is in the navigator; one that
  /// left it, or a restricted one (in-place state restoration disposes routes without callbacks), was disposed.
  bool _isRestrictedRouteShown() {
    for (final route in List<Route<dynamic>>.of(_unclassified)) {
      if (route.navigator == null) {
        if (_departed.contains(route)) _forget(route);
        continue;
      }
      final isRestricting = _isRestricting(route);
      if (!_isGuardInstalled) return false;
      _unclassified.remove(route);
      if (isRestricting) {
        _restricted.add(route);
      } else {
        _departed.remove(route);
      }
    }
    var isShown = false;
    for (final route in List<Route<dynamic>>.of(_restricted)) {
      if (route.navigator == null) {
        _forget(route);
      } else if (!_screens.any((screen) => identical(screen.$1, route) && screen.$2 != null) && _isDrawn(route)) {
        isShown = true;
      }
    }
    if (_unclassified.isEmpty && _restricted.isEmpty) _removeGuard();
    return isShown;
  }

  /// A route is drawn while one of its overlay entries is mounted and onstage in the Overlay, which paints only the
  /// entries from the top down to the first opaque one. A stock modal route has two entries, its barrier below its
  /// page, so the entry holding its page decides; it is found from the page through its ancestors, so no widget of the
  /// route is asked. Any other route, or one whose entry cannot be found, counts as drawn while an entry is mounted.
  static bool _isDrawn(Route<dynamic> route) {
    final navigator = route.navigator;
    if (navigator == null || !route.overlayEntries.any((entry) => entry.mounted)) return false;
    final isStock = route is ModalRoute<dynamic> && route.overlayEntries.length == 2;
    final page = isStock ? route.subtreeContext : null;
    final overlay = navigator.overlay;
    if (page == null || !page.mounted || overlay == null || !overlay.mounted) return true;
    final overlayElement = overlay.context;
    var theater = page as Element;
    Element? entry;
    var isFound = false;
    page.visitAncestorElements((ancestor) {
      isFound = identical(ancestor, overlayElement);
      if (isFound) return false;
      entry = theater;
      theater = ancestor;
      return true;
    });
    if (!isFound || entry == null) return true;
    var isOnstage = false;
    theater.debugVisitOnstageChildren((child) => isOnstage = isOnstage || identical(child, entry));
    return isOnstage;
  }

  void _removeGuard() {
    if (!_isGuardInstalled) return;
    _isGuardInstalled = false;
    RetrecRuntime.instance.removeCaptureGuard(this);
  }

  /// A named popup is registered above the page and popups below it, which stay registered: when it closes, native
  /// returns to the newest screen still registered, which may be a nested Navigator's page or a `RetrecScreen` inside
  /// the screen below. Screens that stay are not registered again; a change below them registers them again above it.
  ///
  /// A screen shown again after another covered it is registered anew, and the live screens that were above it when
  /// it was covered (a nested Navigator's pages, `RetrecScreen`s inside it) move above it again, in their current order,
  /// and are sent again right after it, so native's newest screen is again the one the user sees. Screens registered
  /// while it was covered stay below: they cannot be told apart from those of the covering page, which may still show
  /// while it animates out.
  void _update() {
    final routes = _screenRoutes();
    var kept = 0;
    while (kept < _screens.length && kept < routes.length && identical(_screens[kept].$1, routes[kept])) {
      kept++;
    }
    final runtime = RetrecRuntime.instance;
    // Screens that take over are registered first; the ones they replace are unregistered only once native acknowledged
    // every current one, so a replaced restrictive screen never leaves a permissive gap.
    for (final (route, registration) in _screens.sublist(kept).reversed) {
      if (registration == null) continue;
      _pendingRelease.add((route, registration));
      _shownBefore[route] = <WeakReference<RetrecScreenRegistrationImpl>>[
        for (final screen in runtime.screensAbove(registration)) WeakReference<RetrecScreenRegistrationImpl>(screen),
      ];
    }
    _screens.removeRange(kept, _screens.length);
    for (final route in routes.skip(kept)) {
      final shownBefore = _shownBefore[route];
      _shownBefore[route] = null;
      final above = <RetrecScreenRegistrationImpl>{
        for (final screen in shownBefore ?? const <WeakReference<RetrecScreenRegistrationImpl>>[]) ?screen.target,
      };
      final registration = _register(route, above);
      _screens.add((route, registration));
      _trackEntering(route);
      registration?.acknowledged.then((_) => _releaseIfAcknowledged());
    }
    _releaseIfAcknowledged();
  }

  void _releaseIfAcknowledged() {
    if (_pendingRelease.isEmpty || !_entering.keys.every(_stuck.contains)) return;
    final isAcknowledged = _screens.every(((Route<dynamic>, RetrecScreenRegistrationImpl?) screen) {
      return screen.$2?.isAcknowledged ?? true;
    });
    final hidden = _pendingRelease.where(((Route<dynamic>, RetrecScreenRegistrationImpl) pending) {
      return !_leaving.contains(pending.$1);
    }).toList();
    for (final (_, registration) in hidden) {
      registration.supersede();
    }
    if (!isAcknowledged) return;
    _pendingRelease.removeWhere(hidden.contains);
    for (final (_, registration) in hidden) {
      registration.unregister();
    }
  }

  void _unregisterFrom(int index) {
    for (var i = _screens.length - 1; i >= index; i--) {
      _screens[i].$2?.unregister();
    }
    _screens.removeRange(index, _screens.length);
  }

  String? _nameOf(Route<dynamic> route) {
    if (_isNameUnknown[route] ?? false) return null;
    try {
      return screenName(route);
    } catch (error, stack) {
      _isNameUnknown[route] = true;
      _restrictUnknown(route);
      _presentError('screenName', error, stack);
      return null;
    }
  }

  RetrecScreenRecordingConfiguration _recordingOf(Route<dynamic> route) {
    final callback = screenRecordingConfiguration;
    if (callback == null) return const RetrecScreenRecordingConfiguration();
    if (_isRecordingUnknown[route] ?? false) return _unknownRecording;
    try {
      return callback(route);
    } catch (error, stack) {
      _isRecordingUnknown[route] = true;
      _restrictUnknown(route);
      _presentError('screenRecordingConfiguration', error, stack);
      return _unknownRecording;
    }
  }

  RetrecScreenRecordingConfiguration _unnamedRecordingOf(Route<dynamic> route) =>
      _unnamedRecordings[route] ??= _recordingOf(route);

  /// Whether [route], whose [name] was just resolved, has none but restricts recording. One whose name callback threw
  /// is watched instead.
  bool _isUnnamedRestricting(Route<dynamic> route, String? name) {
    if (name != null || (_isNameUnknown[route] ?? false)) return false;
    final recording = _unnamedRecordingOf(route);
    return !recording.enableUiCapturesRecording || !recording.enableTouchRecording;
  }

  RetrecScreenArguments? _argumentsOf(Route<dynamic> route) {
    final callback = screenArguments;
    if (callback == null || (_isArgumentsUnknown[route] ?? false)) return null;
    try {
      return callback(route);
    } catch (error, stack) {
      _isArgumentsUnknown[route] = true;
      _presentError('screenArguments', error, stack);
      return null;
    }
  }

  static void _presentError(String callback, Object error, StackTrace stack) {
    presentAppError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'retrec_replay',
        context: ErrorDescription('in RetrecNavigatorObserver.$callback'),
        silent: kReleaseMode,
      ),
    );
  }

  RetrecScreenRegistrationImpl? _register(Route<dynamic> route, Set<RetrecScreenRegistrationImpl> above) {
    final routeName = _nameOf(route);
    final isUnnamedRestricting = _isUnnamedRestricting(route, routeName);
    final name = isUnnamedRestricting ? _unknownScreenName : routeName;
    if (name == null) {
      _blocksUiCaptures[route] = _isNameUnknown[route] ?? false;
      return null;
    }
    // The recording configuration is read before the app's argument callback, which may change the route's data.
    final recording = isUnnamedRestricting ? _unnamedRecordingOf(route) : _recordingOf(route);
    _blocksUiCaptures[route] = !recording.enableUiCapturesRecording;
    return RetrecScreenRegistrationImpl.register(
      RetrecRuntime.instance,
      name,
      route is PopupRoute,
      _argumentsOf(route),
      recording,
      above: above,
    );
  }

  bool _isScreen(Route<dynamic> route) {
    if (route is PageRoute) return true;
    final name = _nameOf(route);
    return name != null || _isUnnamedRestricting(route, name);
  }

  /// The top-most screen route that is not a popup and the named popups above it, bottom to top.
  List<Route<dynamic>> _screenRoutes() {
    final popups = <Route<dynamic>>[];
    for (final route in _routes.reversed) {
      if (!_isScreen(route)) continue;
      final isTranslucent = (route is ModalRoute<dynamic> && !route.opaque) || _stuck.contains(route);
      if (route is! PopupRoute && !isTranslucent) return <Route<dynamic>>[route, ...popups.reversed];
      popups.add(route);
    }
    return popups.reversed.toList();
  }
}
