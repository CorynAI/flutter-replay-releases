import '../../configuration.dart';

/// Narrow platform transport for manual screen registrations and covered-route capture blocks.
abstract interface class RetrecScreenTransport {
  Future<int> registerScreen(
    String name,
    bool isDialog,
    Map<String, Object>? arguments, {
    RetrecScreenRecordingConfiguration recordingConfiguration = const RetrecScreenRecordingConfiguration(),
  });

  Future<void> unregisterScreen(int handle);

  Future<void> setUiCapturesDisabledByScreen(bool isDisabled);

  Future<void> setUiCapturesPausedByClient(bool isPaused);
}
