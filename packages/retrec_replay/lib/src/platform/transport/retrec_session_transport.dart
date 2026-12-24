import '../../configuration.dart';
import '../retrec_platform.dart' show RetrecNativeStatus, RetrecPlatformListener;

/// Narrow platform transport for SDK session, lifecycle, event, user ID, and diagnostic calls.
abstract interface class RetrecSessionTransport {
  bool get isSupported;

  Future<RetrecNativeStatus> attach(RetrecPlatformListener listener);

  Future<void> init(String apiKey, RetrecConfiguration? configuration);

  Future<void> startRecording(String? delayReason, RetrecRecordingConfiguration? configuration);

  Future<void> stopRecording(String? reason);

  Future<void> addEvent(String eventId, String? stateJson, int timePassedMs);

  Future<void> showToast(String text, bool isLong);

  Future<void> setUserId(String? userId);

  Future<bool> eraseAllData();

  Future<Map<String, Object?>> debugStats();
}
