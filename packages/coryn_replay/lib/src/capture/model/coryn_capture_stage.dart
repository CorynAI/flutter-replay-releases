import '../coryn_frame_message.dart';

/// The stage a capture is in: a failure in it is reported as `capture: <diagnosticName>` and notified as [failure].
enum CorynCaptureStage {
  scene('scene', CorynCaptureFailureReason.scene),
  readback('read-back', CorynCaptureFailureReason.readback),
  maskValidation('mask validation', CorynCaptureFailureReason.maskValidation),
  compare('compare', CorynCaptureFailureReason.compare),
  encode('encode', CorynCaptureFailureReason.encode),
  frameChannel('frame channel', CorynCaptureFailureReason.frameChannel);

  const CorynCaptureStage(this.diagnosticName, this.failure);

  final String diagnosticName;
  final CorynCaptureFailureReason failure;
}
