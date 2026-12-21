import 'package:flutter/foundation.dart';

import '../../platform/transport/coryn_failure_transport.dart';
import '../coryn_diagnostic_stack.dart';
import '../coryn_failure_reporter.dart';

/// Internal service for deduplicated SDK failure reporting and debug presentation.
final class CorynSdkFailureService implements CorynFailureReporter {
  CorynSdkFailureService(this._transport, {required this._isSupported});

  /// Distinct SDK failure reasons attempted per isolate; failed attempts and later occurrences are not retried.
  static const int maxReportedFailures = 20;

  /// Stack lines sent per failure; native keeps 1,000 characters of a failure's details.
  static const int maxStackLines = 20;

  final CorynFailureTransport _transport;
  final bool Function() _isSupported;
  final Set<String> _loggedFailures = <String>{};
  final Set<String> _reportedFailures = <String>{};

  /// Debug builds print the first failure per call.
  void logFailureOnce(String call, Object error) {
    if (kReleaseMode || !_loggedFailures.add(call)) return;
    debugPrint('Coryn: $call failed: ${error.runtimeType}');
  }

  /// Sends each reason once per isolate, at most [maxReportedFailures], straight to the platform (also when attach
  /// failed). Non-release builds also hand it to [FlutterError.reportError]. Reporting is terminal: nothing here throws
  /// or is reported again.
  @override
  void reportFailure(String reason, Object? error, StackTrace? stack) {
    final isNew = _reportedFailures.length < maxReportedFailures && _reportedFailures.add(reason);
    if (!isNew || !_isSupported()) return;
    try {
      final frames = diagnosticFrames(stack, maxStackLines);
      _transport.reportFailure(reason, error?.runtimeType.toString(), frames?.join('\n')).ignore();
      if (!kReleaseMode) _presentFailure(reason, error, stack);
    } catch (_) {
      // A failing platform call or error handler: reporting must not fail its caller.
    }
  }

  static void _presentFailure(String reason, Object? error, StackTrace? stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error ?? StateError('Coryn SDK failure: $reason'),
        stack: stack,
        library: 'coryn_replay',
        context: ErrorDescription('in the Coryn SDK ($reason)'),
      ),
    );
  }
}
