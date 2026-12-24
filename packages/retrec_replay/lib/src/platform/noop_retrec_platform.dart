import 'dart:typed_data';

import '../capture/retrec_frame_message.dart' show RetrecCaptureFailureReason;
import '../configuration.dart';
import 'retrec_platform.dart';

/// Used on platforms without a native Retrec SDK (iOS, web, desktop): every call completes immediately and records
/// nothing.
final class NoopRetrecPlatform implements RetrecPlatform, RetrecCaptureFailureNotifier {
  const NoopRetrecPlatform();

  @override
  bool get isSupported => false;

  @override
  Future<RetrecNativeStatus> attach(RetrecPlatformListener listener) async => const RetrecNativeStatus();

  @override
  Future<void> init(String apiKey, RetrecConfiguration? configuration) async {}

  @override
  Future<void> startRecording(String? delayReason, RetrecRecordingConfiguration? configuration) async {}

  @override
  Future<void> stopRecording(String? reason) async {}

  @override
  Future<int> registerScreen(
    String name,
    bool isDialog,
    Map<String, Object>? arguments, {
    RetrecScreenRecordingConfiguration recordingConfiguration = const RetrecScreenRecordingConfiguration(),
  }) async => 0;

  @override
  Future<void> unregisterScreen(int handle) async {}

  @override
  Future<void> setUiCapturesDisabledByScreen(bool isDisabled) async {}

  @override
  Future<void> setUiCapturesPausedByClient(bool isPaused) async {}

  @override
  Future<void> addEvent(String eventId, String? stateJson, int timePassedMs) async {}

  @override
  Future<void> addApiRequest(Map<String, Object?> request) async {}

  @override
  Future<void> reportUxEvent(String eventId, {int timePassedMs = 0, int? durationMs}) async {}

  @override
  Future<void> detectApiFailure(Map<String, Object?> request) async {}

  @override
  Future<void> onApiInterceptorInstalled() async {}

  @override
  Future<void> onApiRequestStarted(int id) async {}

  @override
  Future<void> onApiRequestFinished(int id) async {}

  @override
  Future<void> onApiCallFinished({
    required String? identity,
    required String method,
    required int sentAtUs,
    required int answeredAtUs,
    required bool isSuccessful,
    required bool isJsonResponse,
  }) async {}

  @override
  Future<void> showToast(String text, bool isLong) async {}

  @override
  Future<void> setUserId(String? userId) async {}

  @override
  Future<bool> sendStateBatch(Uint8List batch) async => true;

  @override
  Future<RetrecFrameResult> sendFrame(Uint8List header, ByteData pixels) async => RetrecFrameResult.rejected;

  @override
  Future<bool> sendUiUnchanged() async => true;

  @override
  void notifyCaptureFailure(RetrecCaptureFailureReason reason, {required int geometryRevision, required int run}) {}

  @override
  Future<bool> eraseAllData() async => false;

  @override
  Future<Map<String, Object?>> debugStats() async => const <String, Object?>{};

  @override
  Future<void> reportFailure(String reason, String? type, String? stacktrace) async {}
}
