import 'dart:typed_data';

import '../coryn_platform.dart' show CorynFrameResult;

/// Narrow platform transport for UI capture frame submission and unchanged-frame heartbeats.
abstract interface class CorynCaptureTransport {
  Future<CorynFrameResult> sendFrame(Uint8List header, ByteData pixels);

  Future<bool> sendUiUnchanged();
}
