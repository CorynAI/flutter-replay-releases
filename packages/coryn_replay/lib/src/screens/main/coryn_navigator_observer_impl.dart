import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../configuration.dart';
import '../../errors/coryn_app_errors.dart';
import '../../internal/coryn_runtime.dart';
import '../coryn_screen_arguments.dart';
import '../coryn_screen_registration.dart';

/// Internal implementation backing [CorynNavigatorObserver].
final class CorynNavigatorObserverImpl {
  CorynNavigatorObserverImpl({
    required this.screenName,
    required this.screenArguments,
    required this.screenRecordingConfiguration,
  });

  final String? Function(Route<dynamic> route) screenName;
  final CorynScreenArguments? Function(Route<dynamic> route)? screenArguments;
  final CorynScreenRecordingConfiguration Function(Route<dynamic> route)? screenRecordingConfiguration;

  /// Every route of the navigator, bottom to top.
  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  /// The registered screens, bottom to top: the top-most page and the named popups above it.
  final List<(Route<dynamic>, CorynScreenRegistrationImpl?)> _screens =
      <(Route<dynamic>, CorynScreenRegistrationImpl?)>[];

  /// Replaced registrations, unregistered once their route left the screen and native acknowledged every current one.
  final List<(Route<dynamic>, CorynScreenRegistrationImpl)> _pendingRelease =
      <(Route<dynamic>, CorynScreenRegistrationImpl)>[];

  /// Popped or removed routes whose exit transition may still show them.
  final Set<Route<dynamic>> _leaving = <Route<dynamic>>{};

  /// Screen routes whose enter transition may still show the routes they replace, with their status listener.
  final Map<TransitionRoute<dynamic>, AnimationStatusListener> _entering =
      <TransitionRoute<dynamic>, AnimationStatusListener>{};

  /// For a route whose screen was replaced while the route stayed in the navigator: the screens registered above that
  /// screen at that moment, in order. Weak, so screens unregistered since are not kept.
  final Expando<List<WeakReference<CorynScreenRegistrationImpl>>> _shownBefore =
      Expando<List<WeakReference<CorynScreenRegistrationImpl>>>();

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

  static const CorynScreenRecordingConfiguration _unknownRecording = CorynScreenRecordingConfiguration(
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
    if (newRoute != null) _watch(newRoute);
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
  }

  void _trackEntering(Route<dynamic> route) {
    if (route is! TransitionRoute<dynamic>) return;
    final animation = route.animation;
    if (animation == null || animation.isCompleted || _entering.containsKey(route)) return;
    void listener(AnimationStatus status) {
      final isMeasured = route is ModalRoute<dynamic> && route.offstage;
      if (isMeasured || status == AnimationStatus.forward || status == AnimationStatus.reverse) return;
      _stopEntering(route);
      _releaseIfAcknowledged();
    }

    _entering[route] = listener;
    animation.addStatusListener(listener);
  }

  void _stopEntering(Route<dynamic> route) {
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
    final runtime = CorynRuntime.instance;
    if (!runtime.isAskingCaptureGuards) return;
    _unclassified.add(route);
    _guard(route, runtime);
  }

  void _guard(Route<dynamic> route, CorynRuntime runtime) {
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
    final runtime = CorynRuntime.instance;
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
    return _blocksUiCaptures[route] = name == null
        ? _isNameUnknown[route] ?? false
        : !_recordingOf(route).enableUiCapturesRecording;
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
    CorynRuntime.instance.removeCaptureGuard(this);
  }

  /// A named popup is registered above the page and popups below it, which stay registered: when it closes, native
  /// returns to the newest screen still registered, which may be a nested Navigator's page or a `CorynScreen` inside
  /// the screen below. Screens that stay are not registered again; a change below them registers them again above it.
  ///
  /// A screen shown again after another covered it is registered anew, and the live screens that were above it when
  /// it was covered (a nested Navigator's pages, `CorynScreen`s inside it) move above it again, in their current order,
  /// and are sent again right after it, so native's newest screen is again the one the user sees. Screens registered
  /// while it was covered stay below: they cannot be told apart from those of the covering page, which may still show
  /// while it animates out.
  void _update() {
    final routes = _screenRoutes();
    var kept = 0;
    while (kept < _screens.length && kept < routes.length && identical(_screens[kept].$1, routes[kept])) {
      kept++;
    }
    final runtime = CorynRuntime.instance;
    // Screens that take over are registered first; the ones they replace are unregistered only once native acknowledged
    // every current one, so a replaced restrictive screen never leaves a permissive gap.
    for (final (route, registration) in _screens.sublist(kept).reversed) {
      if (registration == null) continue;
      _pendingRelease.add((route, registration));
      _shownBefore[route] = <WeakReference<CorynScreenRegistrationImpl>>[
        for (final screen in runtime.screensAbove(registration)) WeakReference<CorynScreenRegistrationImpl>(screen),
      ];
    }
    _screens.removeRange(kept, _screens.length);
    for (final route in routes.skip(kept)) {
      final shownBefore = _shownBefore[route];
      _shownBefore[route] = null;
      final above = <CorynScreenRegistrationImpl>{
        for (final screen in shownBefore ?? const <WeakReference<CorynScreenRegistrationImpl>>[]) ?screen.target,
      };
      final registration = _register(route, above);
      _screens.add((route, registration));
      _trackEntering(route);
      registration?.acknowledged.then((_) => _releaseIfAcknowledged());
    }
    _releaseIfAcknowledged();
  }

  void _releaseIfAcknowledged() {
    if (_pendingRelease.isEmpty || _entering.isNotEmpty) return;
    final isAcknowledged = _screens.every(((Route<dynamic>, CorynScreenRegistrationImpl?) screen) {
      return screen.$2?.isAcknowledged ?? true;
    });
    final hidden = _pendingRelease.where(((Route<dynamic>, CorynScreenRegistrationImpl) pending) {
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

  CorynScreenRecordingConfiguration _recordingOf(Route<dynamic> route) {
    final callback = screenRecordingConfiguration;
    if (callback == null) return const CorynScreenRecordingConfiguration();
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

  CorynScreenArguments? _argumentsOf(Route<dynamic> route) {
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
        library: 'coryn_replay',
        context: ErrorDescription('in CorynNavigatorObserver.$callback'),
        silent: kReleaseMode,
      ),
    );
  }

  CorynScreenRegistrationImpl? _register(Route<dynamic> route, Set<CorynScreenRegistrationImpl> above) {
    final name = _nameOf(route);
    if (name == null) {
      _blocksUiCaptures[route] = _isNameUnknown[route] ?? false;
      return null;
    }
    // The recording configuration is read before the app's argument callback, which may change the route's data.
    final recording = _recordingOf(route);
    _blocksUiCaptures[route] = !recording.enableUiCapturesRecording;
    return CorynScreenRegistrationImpl.register(
      CorynRuntime.instance,
      name,
      route is PopupRoute,
      _argumentsOf(route),
      recording,
      above: above,
    );
  }

  /// The top-most screen route that is not a popup and the named popups above it, bottom to top.
  List<Route<dynamic>> _screenRoutes() {
    final popups = <Route<dynamic>>[];
    for (final route in _routes.reversed) {
      final isScreen = route is PageRoute || _nameOf(route) != null;
      if (!isScreen) continue;
      final isTranslucent = route is ModalRoute<dynamic> && !route.opaque;
      if (route is! PopupRoute && !isTranslucent) return <Route<dynamic>>[route, ...popups.reversed];
      popups.add(route);
    }
    return popups.reversed.toList();
  }
}
