import '../../configuration.dart';
import '../coryn_platform.dart' show CorynNativeStatus, CorynPlatformListener;

/// Narrow platform transport for SDK session, lifecycle, event, user ID, and diagnostic calls.
abstract interface class CorynSessionTransport {
  bool get isSupported;

  Future<CorynNativeStatus> attach(CorynPlatformListener listener);

  Future<void> init(String apiKey, CorynConfiguration? configuration);

  Future<void> startRecording(String? delayReason, CorynRecordingConfiguration? configuration);

  Future<void> stopRecording(String? reason);

  Future<void> addEvent(String eventId, String? stateJson, int timePassedMs);

  Future<void> showToast(String text, bool isLong);

  Future<void> setUserId(String? userId);

  Future<bool> eraseAllData();

  Future<Map<String, Object?>> debugStats();
}
