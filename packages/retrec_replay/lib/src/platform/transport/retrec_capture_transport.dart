import 'dart:typed_data';

import '../retrec_platform.dart' show RetrecFrameResult;

/// Narrow platform transport for UI capture frame submission and unchanged-frame heartbeats.
abstract interface class RetrecCaptureTransport {
  Future<RetrecFrameResult> sendFrame(Uint8List header, ByteData pixels);

  Future<bool> sendUiUnchanged();
}
