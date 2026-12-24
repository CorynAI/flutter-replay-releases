import '../retrec_frame_message.dart';

/// The stage a capture is in: a failure in it is reported as `capture: <diagnosticName>` and notified as [failure].
enum RetrecCaptureStage {
  scene('scene', RetrecCaptureFailureReason.scene),
  readback('read-back', RetrecCaptureFailureReason.readback),
  maskValidation('mask validation', RetrecCaptureFailureReason.maskValidation),
  compare('compare', RetrecCaptureFailureReason.compare),
  encode('encode', RetrecCaptureFailureReason.encode),
  frameChannel('frame channel', RetrecCaptureFailureReason.frameChannel);

  const RetrecCaptureStage(this.diagnosticName, this.failure);

  final String diagnosticName;
  final RetrecCaptureFailureReason failure;
}
