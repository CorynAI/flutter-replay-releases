import 'dart:typed_data';

/// Frame header for the Kotlin `RetrecFlutterFrameHeader`. The RGBA pixels are sent as the very next message on the same
/// channel rather than joined to the header: the read-back exposes them to Dart as external typed data without a copy,
/// and sending the platform message copies them once.
///
/// Layout (little endian, 52 bytes): `u8 type = 1`, `u8 version = 5`, `u16 flags`, `u32 imageWidth`,
/// `u32 imageHeight`, `i32 rootLeft`, `i32 rootTop`, `u32 rootWidth`, `u32 rootHeight`, `u32 viewWidth`,
/// `u32 viewHeight`, `u32 generation`, `u32 timePassedMs`, `u32 geometryRevision`, `u32 run`. Root and view values are physical
/// pixels of the Flutter view; the pixel message holds `imageWidth * imageHeight * 4` premultiplied RGBA bytes. The
/// generation (attachment of the sending isolate) is written by the platform bridge at [generationOffset]; the geometry
/// revision is the native view revision the frame was captured for; the run is the native capture run it was captured in.
/// The lowest bit of the flags marks an over-masked frame; the other fifteen are reserved and always 0.
abstract final class RetrecFrameMessage {
  static const int type = 1;
  static const int version = 5;
  static const int headerSize = 52;
  static const int generationOffset = 36;
  static const int flagOvermasked = 1;

  static Uint8List header({
    required int imageWidth,
    required int imageHeight,
    required int rootLeft,
    required int rootTop,
    required int rootWidth,
    required int rootHeight,
    required int viewWidth,
    required int viewHeight,
    required int timePassedMs,
    required int geometryRevision,
    required int run,
    required bool isOvermasked,
  }) {
    final message = Uint8List(headerSize);
    ByteData.sublistView(message)
      ..setUint8(0, type)
      ..setUint8(1, version)
      ..setUint16(2, isOvermasked ? flagOvermasked : 0, Endian.little)
      ..setUint32(4, imageWidth, Endian.little)
      ..setUint32(8, imageHeight, Endian.little)
      ..setInt32(12, rootLeft, Endian.little)
      ..setInt32(16, rootTop, Endian.little)
      ..setUint32(20, rootWidth, Endian.little)
      ..setUint32(24, rootHeight, Endian.little)
      ..setUint32(28, viewWidth, Endian.little)
      ..setUint32(32, viewHeight, Endian.little)
      ..setUint32(40, timePassedMs, Endian.little)
      ..setUint32(44, geometryRevision, Endian.little)
      ..setUint32(48, run, Endian.little);
    return message;
  }
}

/// Why a UI capture failed, for native's session timeline. [id] is the wire value shared with the Android plugin, which
/// maps the reasons in this order to its timeline reasons `FLUTTER_<NAME>` 155 to 164: never renumber or reuse an id.
enum RetrecCaptureFailureReason {
  /// Collecting the hidden layers or building the masked scene threw.
  scene(1),

  /// The masked scene was refused because it cannot be captured without risking a leak (an unsupported layer, or a
  /// `RetrecHide` that its parent paints itself).
  sceneRejected(2),

  /// The GPU read-back of the masked image failed.
  readback(3),

  /// The read-back returned no pixels or not as many as the image holds.
  incompleteReadback(4),

  /// Checking the masks again after an asynchronous wait threw.
  maskValidation(5),

  /// Comparing the pixels with the last accepted frame threw.
  compare(6),

  /// Applying the final mask for movement or building the frame header threw.
  encode(7),

  /// Handing the frame to native or receiving native's reply failed.
  frameChannel(8),

  /// Native did not answer a frame before the reply deadline.
  frameReplyTimeout(9),

  /// Native did not answer the "unchanged" probe for a frame equal to the last accepted one before the reply deadline.
  unchangedReplyTimeout(10);

  const RetrecCaptureFailureReason(this.id);

  /// Stable wire id (`u8`).
  final int id;
}

/// Capture failure message of the frames channel: a standalone message of its own type, next to frame headers (type
/// [RetrecFrameMessage.type]) and "unchanged" health messages (type 2). It carries only fixed codes, no text, user data
/// or pixels.
///
/// Layout (little endian, 14 bytes): `u8 type = 3`, `u8 reason` ([RetrecCaptureFailureReason.id]), `u32 generation`,
/// `u32 geometryRevision`, `u32 run`. The generation is the attachment of the sending isolate; the geometry revision
/// and the run are the native view revision and the native capture run the failed capture was taken for.
abstract final class RetrecCaptureFailureMessage {
  static const int type = 3;
  static const int size = 14;
  static const int reasonOffset = 1;
  static const int generationOffset = 2;
  static const int geometryRevisionOffset = 6;
  static const int runOffset = 10;

  static ByteData encode({
    required RetrecCaptureFailureReason reason,
    required int generation,
    required int geometryRevision,
    required int run,
  }) {
    return ByteData(size)
      ..setUint8(0, type)
      ..setUint8(reasonOffset, reason.id)
      ..setUint32(generationOffset, generation, Endian.little)
      ..setUint32(geometryRevisionOffset, geometryRevision, Endian.little)
      ..setUint32(runOffset, run, Endian.little);
  }
}
