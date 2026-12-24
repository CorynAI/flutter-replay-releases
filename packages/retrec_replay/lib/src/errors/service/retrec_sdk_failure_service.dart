import 'package:flutter/foundation.dart';

import '../../capture/retrec_scene_masker.dart';
import '../../platform/transport/retrec_failure_transport.dart';
import '../retrec_diagnostic_stack.dart';
import '../retrec_failure_reporter.dart';

/// Internal service for deduplicated, limited SDK failure reporting and debug presentation.
final class RetrecSdkFailureService implements RetrecFailureReporter {
  RetrecSdkFailureService(this._transport, {required this._isSupported});

  /// Stack lines sent per failure; native keeps 1,000 characters of a failure's details.
  static const int maxStackLines = 20;

  /// Equal to `RetrecErrorStoreImpl.MAX_INTERNAL_CONTINUE_ERRORS_SIZE` of the Android SDK: it keeps no more.
  static const int maxFailures = 40;

  final RetrecFailureTransport _transport;
  final bool Function() _isSupported;
  final Set<String> _loggedFailures = <String>{};
  final Set<(String, String?, String?)> _internalFailures = <(String, String?, String?)>{};
  final Set<(String, String?, String?)> _integrationFailures = <(String, String?, String?)>{};

  /// Debug builds print the first failure per call.
  void logFailureOnce(String call, Object error) {
    if (kReleaseMode || !_loggedFailures.add(call)) return;
    debugPrint('Retrec: $call failed: ${error.runtimeType}');
  }

  /// Sends each different failure (reason, error type and frames) once per isolate, straight to the platform (also when
  /// attach failed). After [maxFailures] internal ones it returns before reading the stack. Native records
  /// [hidePaintedDirectlyFailure] as an integration error, which that limit does not cover. Non-release builds also
  /// hand what is sent to [FlutterError.reportError]. Reporting is terminal: nothing here throws or is reported again.
  @override
  void reportFailure(String reason, Object? error, StackTrace? stack) {
    if (!_isSupported()) return;
    final failures = reason == hidePaintedDirectlyFailure ? _integrationFailures : _internalFailures;
    if (failures.length == maxFailures) return;
    try {
      final type = error?.runtimeType.toString();
      final frames = diagnosticFrames(stack, maxStackLines)?.join('\n');
      if (!failures.add((reason, type, frames))) return;
      _transport.reportFailure(reason, type, frames).ignore();
      if (!kReleaseMode) _presentFailure(reason, error, stack);
    } catch (_) {
      // A failing platform call or error handler: reporting must not fail its caller.
    }
  }

  static void _presentFailure(String reason, Object? error, StackTrace? stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error ?? StateError('Retrec SDK failure: $reason'),
        stack: stack,
        library: 'retrec_replay',
        context: ErrorDescription('in the Retrec SDK ($reason)'),
      ),
    );
  }
}
