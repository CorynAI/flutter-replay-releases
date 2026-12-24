import '../internal/retrec_runtime.dart';
import '../network/retrec_api_request.dart';
import 'retrec_ux_request_tracker.dart';

/// Internal bridge for `retrec_replay_dio` and `retrec_replay_http` to report network lifecycle to UX detectors.
abstract final class RetrecUxBridge {
  static Stopwatch get clock => RetrecRuntime.instance.ux.requestTracker.clock;

  static void onApiInterceptorInstalled() {
    final runtime = RetrecRuntime.instance;
    if (!runtime.platform.isSupported) return;
    runtime.ux.onApiInterceptorInstalled();
  }

  static int? onApiRequestStarted() {
    final runtime = RetrecRuntime.instance;
    if (!runtime.platform.isSupported || !runtime.isRecording) return null;
    return runtime.ux.onApiRequestStarted();
  }

  static void onApiRequestFinished(int? id) {
    if (id == null) return;
    final runtime = RetrecRuntime.instance;
    if (!runtime.platform.isSupported) return;
    runtime.ux.onApiRequestFinished(id);
  }

  static void onApiCallFinished({
    required String? identity,
    required String method,
    required int sentAtUs,
    required int answeredAtUs,
    required bool isSuccessful,
    required bool isJsonResponse,
  }) {
    final runtime = RetrecRuntime.instance;
    if (!runtime.platform.isSupported || !runtime.isRecording) return;
    runtime.ux.onApiCallFinished(
      identity: identity,
      method: method,
      sentAtUs: sentAtUs,
      answeredAtUs: answeredAtUs,
      isSuccessful: isSuccessful,
      isJsonResponse: isJsonResponse,
    );
  }

  /// Has native decide now whether [request], a response whose body the app has yet to read, is an `ApiError`, and
  /// returns whether it did: its later report must then leave the issue out. `false` with an older native SDK.
  static bool detectApiFailure(RetrecApiRequest request) {
    final runtime = RetrecRuntime.instance;
    final responseCode = request.responseCode;
    if (!runtime.platform.isSupported || !runtime.isRecording) return false;
    if (responseCode == null || responseCode < 400) return false;
    return runtime.detectApiFailure(request.toMap());
  }

  static String buildCallIdentity(String method, String url, Iterable<MapEntry<String, String>> headers) =>
      RetrecUxRequestTracker.buildCallIdentity(method, url, headers);

  static bool isJsonContentType(Iterable<String> contentTypes) =>
      RetrecUxRequestTracker.isJsonContentType(contentTypes);
}
