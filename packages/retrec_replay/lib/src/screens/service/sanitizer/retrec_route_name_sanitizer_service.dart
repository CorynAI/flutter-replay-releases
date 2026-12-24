import 'package:flutter/widgets.dart';

/// Internal service stripping private deep-link parts (query, fragment, URL user info) from route names.
abstract final class RetrecRouteNameSanitizerService {
  static final RegExp _queryOrFragment = RegExp('[?#]');

  /// An RFC 3986 scheme followed by an authority.
  static final RegExp _schemeWithAuthority = RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*://');

  /// Default screen naming strategy for [RetrecNavigatorObserver].
  static String? defaultScreenName(Route<dynamic> route) {
    final isNamedByDefault = route is PageRoute || route is PopupRoute;
    final name = isNamedByDefault ? route.settings.name : null;
    return name == null ? null : withoutPrivateLinkParts(name);
  }

  /// [name] cut before its query or fragment, without user information when it is an absolute or scheme-relative URL.
  /// Works on the text only, so nothing in the path is decoded and a malformed escape (`100%`) cannot throw.
  static String withoutPrivateLinkParts(String name) {
    final queryOrFragmentStart = name.indexOf(_queryOrFragment);
    var safe = queryOrFragmentStart < 0 ? name : name.substring(0, queryOrFragmentStart);
    final authorityStart = _schemeWithAuthority.matchAsPrefix(safe)?.end ?? (safe.startsWith('//') ? 2 : -1);
    if (authorityStart >= 0) {
      // With the query and fragment gone, the authority ends at the path. User information ends at its last `@`.
      final pathStart = safe.indexOf('/', authorityStart);
      final authorityEnd = pathStart < 0 ? safe.length : pathStart;
      final userInfoEnd = authorityEnd > authorityStart ? safe.lastIndexOf('@', authorityEnd - 1) : -1;
      if (userInfoEnd >= authorityStart) safe = safe.replaceRange(authorityStart, userInfoEnd + 1, '');
    }
    return safe.isEmpty && name.isNotEmpty ? '/' : safe;
  }
}
