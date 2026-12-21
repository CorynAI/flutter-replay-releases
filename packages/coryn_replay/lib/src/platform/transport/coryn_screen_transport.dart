import '../../configuration.dart';

/// Narrow platform transport for manual screen registrations and covered-route capture blocks.
abstract interface class CorynScreenTransport {
  Future<int> registerScreen(
    String name,
    bool isDialog,
    Map<String, Object>? arguments, {
    CorynScreenRecordingConfiguration recordingConfiguration = const CorynScreenRecordingConfiguration(),
  });

  Future<void> unregisterScreen(int handle);

  Future<void> setUiCapturesDisabledByScreen(bool isDisabled);
}
