import 'retrec_ux_issue.dart';
import 'retrec_ux_long_spinner_tracker.dart' show RetrecUxEventSink;

/// Orientation classification for rotation-state detection.
enum RetrecUxOrientation { portrait, landscape }

/// Metadata-only snapshot of an editable text field (never stores text content, only length).
final class RetrecUxFieldState {
  const RetrecUxFieldState({required this.key, required this.length, required this.isRotationStateIgnored});

  final String key;
  final int length;
  final bool isRotationStateIgnored;
}

/// Detects `StateLostOnRotation` when an editable text field that held a stable non-empty value before a rotation
/// settles empty on the same identified screen after rotation. Mirrors Android's `RetrecUxRotationStateTracker`.
final class RetrecUxRotationStateTracker {
  RetrecUxRotationStateTracker(this._report);

  static final String eventId = retrecUxEventId(RetrecRecordingUxIssue.stateLostOnRotation);
  static const int minSettlingSamples = 4;
  static const int minSettlingMs = 2000;

  final RetrecUxEventSink _report;

  final Map<String, int> _currentLengths = <String, int>{};
  final Set<String> _currentIgnoredKeys = <String>{};
  int _samplesOnScreen = 0;
  bool _isBaselineStable = false;
  _Departure? _departure;
  int _settlingSamples = 0;
  RetrecUxOrientation? _lastOrientation;

  bool get hasPendingDeparture => _departure != null;

  /// True when fields are present on the screen but the current field lengths have not yet been confirmed by a second
  /// consecutive matching sample (initial baseline or after an edit).
  bool get needsBaselineSample => _samplesOnScreen > 0 && !_isBaselineStable && _currentLengths.isNotEmpty;

  void onSample({
    required List<RetrecUxFieldState> fields,
    required RetrecUxOrientation? orientation,
    required String? screen,
    required bool isScreenIdentified,
    required int atMs,
  }) {
    _openInPlaceRotation(orientation, screen, isScreenIdentified, atMs);
    if (orientation != null) _lastOrientation = orientation;

    final observed = _toCurrentLengths(fields);
    _isBaselineStable = _samplesOnScreen > 0 && _mapsEqual(observed, _currentLengths);
    _samplesOnScreen++;
    _currentLengths
      ..clear()
      ..addAll(observed);
    _currentIgnoredKeys.clear();
    for (final field in fields) {
      if (field.isRotationStateIgnored) {
        _currentIgnoredKeys.add(field.key);
      }
    }
    _resolveDeparture(orientation, screen, atMs);
  }

  void onScreenEntered(String? screenName) {
    final departure = _departure;
    if (departure != null && screenName != null && departure.screen != screenName) {
      _departure = null;
    }
    reset();
  }

  void onScreenLeft(String screen, bool isScreenIdentified, int atMs) {
    _departure ??= _getDeparture(screen, isScreenIdentified, _lastOrientation, atMs);
    reset();
  }

  void onDetectionDisabled() {
    _departure = null;
    _lastOrientation = null;
    reset();
  }

  void reset() {
    _currentLengths.clear();
    _currentIgnoredKeys.clear();
    _samplesOnScreen = 0;
    _isBaselineStable = false;
    _settlingSamples = 0;
  }

  void _openInPlaceRotation(RetrecUxOrientation? orientation, String? screen, bool isScreenIdentified, int atMs) {
    if (screen == null) return;
    final known = _lastOrientation;
    if (orientation == null || known == null || orientation == known || _departure != null) return;
    _departure = _getDeparture(screen, isScreenIdentified, known, atMs);
    _settlingSamples = 0;
  }

  _Departure? _getDeparture(String screen, bool isScreenIdentified, RetrecUxOrientation? orientation, int atMs) {
    if (!isScreenIdentified || !_isBaselineStable || _currentLengths.isEmpty) return null;
    final hasText = _currentLengths.values.any((int length) => length > 0);
    if (!hasText) return null;
    return _Departure(
      screen: screen,
      lengths: Map<String, int>.of(_currentLengths),
      ignoredKeys: Set<String>.of(_currentIgnoredKeys),
      orientation: orientation,
      atMs: atMs,
    );
  }

  void _resolveDeparture(RetrecUxOrientation? orientation, String? screen, int atMs) {
    final departure = _departure;
    if (departure == null || departure.screen != screen) return;

    if (orientation != null && orientation == departure.orientation) {
      _departure = null;
      return;
    }

    _settlingSamples++;
    for (final entry in _currentLengths.entries) {
      if (entry.value > 0) departure.restoredKeys.add(entry.key);
    }
    final isSettled = _settlingSamples >= minSettlingSamples && atMs - departure.atMs >= minSettlingMs;
    if (!isSettled) return;

    _departure = null;
    if (orientation == null || departure.orientation == null || orientation == departure.orientation) return;

    final isLost = _currentLengths.entries.any((MapEntry<String, int> entry) {
      final had = departure.lengths[entry.key] ?? 0;
      final isIgnored = _currentIgnoredKeys.contains(entry.key) || departure.ignoredKeys.contains(entry.key);
      return had > 0 && entry.value == 0 && !departure.restoredKeys.contains(entry.key) && !isIgnored;
    });
    if (isLost) {
      _report(eventId);
    }
  }

  static Map<String, int> _toCurrentLengths(List<RetrecUxFieldState> fields) {
    final lengths = <String, int>{};
    final ambiguous = <String>{};
    for (final field in fields) {
      if (lengths.containsKey(field.key)) {
        ambiguous.add(field.key);
      } else {
        lengths[field.key] = field.length;
      }
    }
    for (final key in ambiguous) {
      lengths.remove(key);
    }
    return lengths;
  }

  static bool _mapsEqual(Map<String, int> a, Map<String, int> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}

final class _Departure {
  _Departure({
    required this.screen,
    required this.lengths,
    required this.ignoredKeys,
    required this.orientation,
    required this.atMs,
  });

  final String screen;
  final Map<String, int> lengths;
  final Set<String> ignoredKeys;
  final RetrecUxOrientation? orientation;
  final int atMs;
  final Set<String> restoredKeys = <String>{};
}
