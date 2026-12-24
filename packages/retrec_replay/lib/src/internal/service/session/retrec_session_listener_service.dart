import 'package:flutter/foundation.dart';

import '../../../errors/retrec_app_errors.dart';

/// Internal service managing `onRecordingStarted` listeners and safe notification delivery.
final class RetrecSessionListenerService {
  /// Session listeners with the number of listeners added before them.
  final List<(int, void Function(String sessionId))> _listeners = <(int, void Function(String sessionId))>[];
  int _listenersAdded = 0;

  int get listenerCount => _listeners.length;

  /// Calls [listener] immediately if [currentSessionId] is already known; otherwise queues it unless
  /// [isRecordingStopped]. Returns the registration token when queued.
  int? addListener(
    void Function(String sessionId) listener, {
    required String? currentSessionId,
    required bool isRecordingStopped,
  }) {
    if (currentSessionId != null) {
      notifyListener(listener, currentSessionId);
      return null;
    }
    if (isRecordingStopped) return null;
    final token = _listenersAdded++;
    _listeners.add((token, listener));
    return token;
  }

  void removeListener(int token) => _listeners.removeWhere((listener) => listener.$1 == token);

  void notifyAll(String sessionId) {
    final listeners = _listeners.map((listener) => listener.$2).toList();
    _listeners.clear();
    for (final listener in listeners) {
      notifyListener(listener, sessionId);
    }
  }

  void clear() => _listeners.clear();

  /// A throwing listener must not keep the others from hearing about the session.
  static void notifyListener(void Function(String sessionId) listener, String sessionId) {
    try {
      listener(sessionId);
    } catch (error, stack) {
      presentAppError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'retrec_replay',
          context: ErrorDescription('in an onRecordingStarted listener'),
          silent: kReleaseMode,
        ),
      );
    }
  }
}
