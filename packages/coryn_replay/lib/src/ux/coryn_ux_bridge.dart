import '../internal/coryn_runtime.dart';
import 'coryn_ux_request_tracker.dart';

/// Internal bridge for `coryn_replay_dio` and `coryn_replay_http` to report network lifecycle to UX detectors.
abstract final class CorynUxBridge {
  static Stopwatch get clock => CorynRuntime.instance.ux.requestTracker.clock;

  static void onApiInterceptorInstalled() {
    final runtime = CorynRuntime.instance;
    if (!runtime.platform.isSupported) return;
    runtime.ux.onApiInterceptorInstalled();
  }

  static int? onApiRequestStarted() {
    final runtime = CorynRuntime.instance;
    if (!runtime.platform.isSupported || !runtime.isRecording) return null;
    return runtime.ux.onApiRequestStarted();
  }

  static void onApiRequestFinished(int? id) {
    if (id == null) return;
    final runtime = CorynRuntime.instance;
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
    final runtime = CorynRuntime.instance;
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

  static String buildCallIdentity(String method, String url, Iterable<MapEntry<String, String>> headers) =>
      CorynUxRequestTracker.buildCallIdentity(method, url, headers);

  static bool isJsonContentType(Iterable<String> contentTypes) => CorynUxRequestTracker.isJsonContentType(contentTypes);
}
