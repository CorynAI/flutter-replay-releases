import 'package:flutter/foundation.dart';

/// Reports at most one app-callback or request-conversion failure per integration client/interceptor instance.
final class RetrecIntegrationCallbackFailureReporter {
  RetrecIntegrationCallbackFailureReporter({required this.library, required this.contextDescription});

  final String library;
  final String contextDescription;
  bool _isReported = false;

  void reportOnce(Object error, StackTrace stack) {
    if (_isReported) return;
    _isReported = true;
    try {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: library,
          context: ErrorDescription(contextDescription),
          silent: kReleaseMode,
        ),
      );
    } catch (_) {
      // A failing app error handler must not replace the transport result.
    }
  }
}
