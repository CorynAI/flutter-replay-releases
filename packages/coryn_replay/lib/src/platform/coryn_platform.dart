import '../capture/coryn_frame_message.dart' show CorynCaptureFailureReason;
import '../errors/coryn_failure_reporter.dart';
import 'transport/coryn_capture_transport.dart';
import 'transport/coryn_failure_transport.dart';
import 'transport/coryn_network_transport.dart';
import 'transport/coryn_screen_transport.dart';
import 'transport/coryn_session_transport.dart';
import 'transport/coryn_state_transport.dart';
import 'transport/coryn_ux_transport.dart';

export 'transport/coryn_capture_transport.dart';
export 'transport/coryn_failure_transport.dart';
export 'transport/coryn_network_transport.dart';
export 'transport/coryn_screen_transport.dart';
export 'transport/coryn_session_transport.dart';
export 'transport/coryn_state_transport.dart';
export 'transport/coryn_ux_transport.dart';

/// Result of a frame submission, mirroring the Android `CorynExternalUiCaptureResult`.
enum CorynFrameResult {
  /// The frame was copied and will be recorded.
  accepted,

  /// The previous frame is still being compressed; the frame was dropped.
  busy,

  /// The frame was dropped (capturing stopped, app not visible, or native preparation failed).
  rejected,
}

/// Callbacks from the native SDK. A callback that throws is reported as an SDK failure.
abstract interface class CorynPlatformListener implements CorynFailureReporter {
  /// UI capturing started or changed its target rate. Frames carry [run]; native rejects frames of another run.
  void onCaptureStart(double targetFps, int run);

  /// UI capturing stopped.
  void onCaptureStop();

  /// The native view moved, resized, or changed display or Activity ([geometryRevision] is its new revision). Frames
  /// captured before the next Flutter frame are rejected.
  void onCaptureInvalidate(int geometryRevision);

  /// Native finished the previous frame and accepts the next one.
  void onCaptureReady();

  /// A recording session started. Forwarded to `onRecordingStarted` passed to `Coryn.startRecording`.
  void onRecordingStarted(String sessionId);

  /// The native recorder stopped (stop request, cancellation, remote disablement); the stop is final for the process.
  void onRecordingStopped();

  /// The renderer's display state changed. A loss arrives before the engine destroys the surface and must be applied
  /// synchronously. A display event can be stale; it does not identify the current surface.
  void onSurfaceLive(bool isLive);
}

/// Native status returned by [CorynSessionTransport.attach].
final class CorynNativeStatus {
  const CorynNativeStatus({
    this.captureTargetFps,
    this.captureRun = 0,
    this.sessionId,
    this.geometryRevision = 0,
    this.isRecordingStopped = false,
    this.isSurfaceLive = false,
    this.isUxBridgeSupported = true,
  });

  /// Target capture rate when the native SDK is capturing UI now, otherwise `null`.
  final double? captureTargetFps;

  /// Capture run of [captureTargetFps]; frames carry it.
  final int captureRun;

  /// Id of the session that is recording now, if any.
  final String? sessionId;

  /// Revision of the native view geometry; frames carry the revision they were captured for.
  final int geometryRevision;

  /// The native recorder stopped (a stop is final for the process), for example before this isolate or engine existed.
  final bool isRecordingStopped;

  /// The renderer's display state at attach; it does not certify the current surface.
  final bool isSurfaceLive;

  /// Whether the attached native Android plugin implements the UX event and API-call bridge methods.
  final bool isUxBridgeSupported;
}

/// Native bridge used by the Dart SDK. Android talks to the Coryn Android SDK; other platforms use a no-op.
///
/// Composes the narrow per-slice transport ports so individual vertical slices depend only on the transport slice they
/// need while implementations ([MethodChannelCorynPlatform], [NoopCorynPlatform]) implement the full bridge.
abstract interface class CorynPlatform
    implements
        CorynSessionTransport,
        CorynScreenTransport,
        CorynStateTransport,
        CorynCaptureTransport,
        CorynNetworkTransport,
        CorynUxTransport,
        CorynFailureTransport {}

/// A platform that can mark failed UI captures on native's session timeline. Separate from [CorynPlatform], so a
/// platform without it needs nothing new; the capture scheduler then notifies nothing.
///
/// Unlike SDK failure reports ([CorynFailureTransport.reportFailure]), which the runtime sends once per reason and
/// isolate, this is meant for every capture that actually failed, also the same failure again after captures recovered.
abstract interface class CorynCaptureFailureNotifier {
  /// Tells native that a capture taken for native capture [run] and view [geometryRevision] failed for [reason].
  /// Synchronous and best effort: it never waits for native, and a notice native cannot take (an older native plugin,
  /// no successful attach, a channel failure) is dropped without a report. Throws nothing but [OutOfMemoryError].
  void notifyCaptureFailure(CorynCaptureFailureReason reason, {required int geometryRevision, required int run});
}
