import '../internal/retrec_runtime.dart';

/// Failures of Retrec's own packages for the native error reporting: each different one once per isolate up to a limit,
/// only the error's type and stack frames, never its message. A no-op outside the root isolate and on unsupported
/// platforms.
abstract final class RetrecSdkFailures {
  /// [reason] is a fixed text of the reporting package (never request or app data).
  static void report(String reason, Object? error, StackTrace? stack) {
    RetrecRuntime.instance.reportFailure(reason, error, stack);
  }
}
