import 'package:flutter/widgets.dart';

import '../configuration.dart';
import 'main/retrec_navigator_observer_impl.dart';
import 'retrec_screen_arguments.dart';
import 'service/sanitizer/retrec_route_name_sanitizer_service.dart';

/// Records the top-most page, dialog or sheet route of a [Navigator] as the current screen.
///
/// A route is a screen only when [screenName] gives it a name, which is recorded as given. The default,
/// [defaultScreenName], names a [PageRoute] or [PopupRoute] by its [RouteSettings.name] without a link's query,
/// fragment and user information, and names no other route. Keep private data out of route paths, or name such routes
/// with a [screenName] of your own. The observer takes, from the top, the top-most route that is a [PageRoute] or
/// named and is neither a [PopupRoute] (dialog, bottom sheet, menu) nor translucent, together with the named popups
/// and the translucent pages or named routes above it, and registers each of these that has a name, bottom to top;
/// a popup is recorded with `isDialog: true`. The newest of them is the recorded screen. An unnamed route among them
/// registers nothing, so the newest named route below it stays the screen; when that top-most opaque page is unnamed
/// and nothing above it is named, the Navigator records no screen. The exception is an unnamed route that
/// [screenRecordingConfiguration] restricts: it is registered as `Unknown`, as Android names such a destination.
/// Routes below a named popup or translucent page stay registered, and the newest of them is the screen again when it
/// closes. Route arguments are not recorded unless [screenArguments] returns them, because they often contain private
/// data. The name and arguments are read when a route is registered: a reused `Page` updated in place keeps them (give
/// it a new key, or use `RetrecScreen`). With a [screenRecordingConfiguration] callback, a route below the top that the
/// observer has not classified yet is also asked [screenName] and [screenRecordingConfiguration], once after Flutter installed it (it may be drawn without becoming the screen). [screenName], [screenArguments] and
/// [screenRecordingConfiguration] must answer the same for the same route for as long as it lives.
///
/// Native records the newest registered screen. The SDK restores the order in two cases: a page shown again after the
/// pages above it left gets its earlier inner screens (a nested Navigator's pages, `RetrecScreen`s) back above it, and
/// a `RetrecScreen` re-registered in place keeps the screens above it. Otherwise screens follow registration order: a
/// route changed underneath a still visible dialog or page of another Navigator becomes the recorded screen.
///
/// Create one observer per Navigator and keep it for the Navigator's lifetime (a `State` field, not `build`): a new
/// observer does not learn the routes pushed before it. Call [dispose] when the Navigator goes away while the app keeps
/// running (for example a nested Navigator, or the Navigator of an app re-keyed to reset it), because observers get no
/// callback for that.
///
/// With `Navigator.pages`, observers hear no callback for pages reordered below an unchanged top route. Removing or
/// replacing a lower page imperatively (`removeRoute`, `replace`) after such a reorder can then record a covered page.
///
/// [screenRecordingConfiguration] is read for every route, also an unnamed one such as a `MaterialPageRoute` or a dialog
/// without a name: return the default configuration for a route the callback does not know. An unnamed route is asked
/// once and is a screen, `Unknown`, only when the answer turns off UI captures or touches. Every callback gets the route as the Navigator holds it, so a deep-linked route's
/// [RouteSettings.name] keeps the link's query and fragment. Comparing that name with a bare path misses the link.
/// Match a route to restrict by its recorded name, [defaultScreenName] or your own [screenName]. The configuration applies while the route is a registered screen:
/// `enableUiCapturesRecording: false` blocks UI captures in Dart from the registration, and either flag `false` blocks
/// touch recording once Android accepted it. A replacing screen is registered before the one it replaces is
/// unregistered, and a released screen's UI capture block stays in Dart until native has answered every call for it. A
/// route that is not registered (covered, or gone but still shown by a transition) keeps only
/// `enableUiCapturesRecording: false` in force, in every frame in which it is drawn, also when no screen is registered
/// at all: a back gesture, a translucent or interrupted route above it, a removed route still shown by a transition. UI
/// captures stop from that frame; touches stop once the Android SDK has applied the block, as for a registered screen
/// without UI captures. The
/// route's own touch flag is not applied. For a stock modal route that is while the Overlay paints the entry that holds
/// its page; a route with other overlay entries counts as drawn while any of them is mounted. Content such a route
/// shows outside its own overlay entries (an `OverlayPortal` or overlay entry in an outer Overlay, a Hero flight, a
/// dialog it opened) is not covered by that once another page covers the route.
///
/// A callback that throws goes to the app's error handling (`FlutterError.onError`) and the navigation continues. The
/// callback that threw is never asked again for that route. Only a throwing [screenName] or
/// [screenRecordingConfiguration] of an observer with a [screenRecordingConfiguration] callback restricts the route,
/// which then blocks UI captures in every frame in which it is drawn, as a covered route without UI captures does. A
/// route whose [screenName] throws records no screen and is not configured, so it blocks also while it is the top
/// route. Without a [screenRecordingConfiguration] callback it only records no screen. A route whose
/// [screenRecordingConfiguration] throws is registered under the name [screenName] gives with both flags `false`, and
/// still blocks when it is drawn after that registration was released. A route whose callbacks answered before is
/// asked again when it is registered again, such as a page shown again after the page above it left. If [screenName]
/// or [screenRecordingConfiguration] throws at that point, the route is restricted from then on. A route whose
/// [screenArguments] throws restricts nothing and is registered without arguments and with its known configuration.
class RetrecNavigatorObserver extends NavigatorObserver {
  RetrecNavigatorObserver({
    String? Function(Route<dynamic> route)? screenName,
    this.screenArguments,
    this.screenRecordingConfiguration,
  }) : screenName = screenName ?? defaultScreenName {
    _impl = RetrecNavigatorObserverImpl(
      screenName: this.screenName,
      screenArguments: screenArguments,
      screenRecordingConfiguration: screenRecordingConfiguration,
    );
  }

  /// Name of [route], or `null` to record no screen for it.
  final String? Function(Route<dynamic> route) screenName;

  /// Optional arguments recorded with the screen.
  final RetrecScreenArguments? Function(Route<dynamic> route)? screenArguments;

  /// Permissions of a route, read when it is registered or first classified below the top; defaults inherit
  /// session settings. A route without a name is asked once. Its `ignoredUxIssues` are copied at each registration of the
  /// route and only add to what the recording ignores; a route whose callback throws ignores none.
  final RetrecScreenRecordingConfiguration Function(Route<dynamic> route)? screenRecordingConfiguration;

  late final RetrecNavigatorObserverImpl _impl;

  /// Names a [PageRoute] or a [PopupRoute] by its [RouteSettings.name] without the private parts a link can carry,
  /// because screen names are recorded with the session. This is the default [screenName].
  ///
  /// `WidgetsApp` pushes a deep link to a Navigator app without `routerConfig` as a route named by the link's path,
  /// query and fragment, percent-decoded, such as `/reset-password?token=...#...`.
  /// Apps also push links as route names. The name therefore ends before its first `?` or `#`. Absolute names such as
  /// `https://user:password@host/path` and scheme-relative names such as `//user@host/path` also lose the user
  /// information of their authority. A name that is only a query or fragment becomes `/`, so the route stays a screen
  /// and [screenRecordingConfiguration] is asked. Nothing is decoded or parsed. The rest of the name keeps its exact
  /// text, path included, so `/home`, `/users/42` and `Confirm` stay unchanged. A question mark or `#` in an ordinary
  /// name also ends it, so `Delete item?` becomes `Delete item`.
  ///
  /// The route itself stays unchanged, and the other callbacks and the app see the full [RouteSettings.name].
  /// A callback that matches a route by its recorded name compares this value, which also matches a deep link with a
  /// query.
  static String? defaultScreenName(Route<dynamic> route) => RetrecRouteNameSanitizerService.defaultScreenName(route);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _impl.didPush(route, previousRoute);

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) =>
      _impl.didChangeTop(topRoute, previousTopRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _impl.didPop(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _impl.didRemove(route, previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _impl.didReplace(newRoute: newRoute, oldRoute: oldRoute);

  /// Routes watched for UI-capture restrictions, for tests.
  @visibleForTesting
  int get watchedRouteCount => _impl.watchedRouteCount;

  /// Ends the current screen and forgets the routes. Safe to call more than once.
  void dispose() => _impl.dispose();
}
