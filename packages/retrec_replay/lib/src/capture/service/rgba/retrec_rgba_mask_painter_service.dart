import 'dart:typed_data';
import 'dart:ui' show Rect;

/// Internal service that synchronously blackens the union of observed mask rectangles onto an RGBA pixel buffer.
abstract final class RetrecRgbaMaskPainterService {
  // Copy one opaque RGBA row at a time without boxing pixels or allocating a second frame.
  static final Uint32List _blackRow = Uint32List(1024)
    ..fillRange(0, 1024, Endian.host == Endian.little ? 0xFF000000 : 0x000000FF);

  /// Blackens each rectangle in [rects] on [pixels] in place, rounding outwards with a one-pixel safety margin.
  /// Returns `true` if any pixels were painted black.
  static bool applyUnion(Iterable<Rect> rects, ByteData pixels, int width, int height, double scale) {
    final rgba = Uint32List.sublistView(pixels);
    final row = _blackRow;
    // Bound repeated writes from overlapping masks. If necessary, cover their enclosing rectangle once.
    var budget = rgba.length * 2;
    var drew = false;
    void paint(Rect rect) {
      final left = ((rect.left * scale).floor() - 1).clamp(0, width);
      final top = ((rect.top * scale).floor() - 1).clamp(0, height);
      final right = ((rect.right * scale).ceil() + 1).clamp(0, width);
      final bottom = ((rect.bottom * scale).ceil() + 1).clamp(0, height);
      if (left >= right || top >= bottom) return;
      budget -= (right - left) * (bottom - top);
      for (var y = top; y < bottom; y++) {
        final end = y * width + right;
        for (var start = y * width + left; start < end; start += row.length) {
          rgba.setRange(start, (start + row.length).clamp(start, end), row);
        }
      }
      drew = true;
    }

    for (final rect in rects) {
      if (budget <= 0) {
        paint(rects.reduce((bounds, next) => bounds.expandToInclude(next)));
        break;
      }
      paint(rect);
    }
    return drew;
  }
}
