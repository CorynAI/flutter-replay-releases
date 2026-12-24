import 'dart:math' as math;
import 'dart:typed_data';

/// Whether [a] and [b] hold the same bytes. Compares 64-bit words when both buffers share their alignment, bytes
/// otherwise, and stops at the first difference.
bool retrecPixelsEqual(ByteData a, ByteData b) {
  final length = a.lengthInBytes;
  if (b.lengthInBytes != length) return false;
  final aStart = a.offsetInBytes;
  final bStart = b.offsetInBytes;
  var i = 0;
  if ((aStart - bStart) & 7 == 0) {
    final head = math.min(-aStart & 7, length);
    for (; i < head; i++) {
      if (a.getUint8(i) != b.getUint8(i)) return false;
    }
    final wordCount = (length - head) >> 3;
    if (wordCount > 0) {
      final Uint64List aWords = a.buffer.asUint64List(aStart + head, wordCount);
      final Uint64List bWords = b.buffer.asUint64List(bStart + head, wordCount);
      for (var w = 0; w < wordCount; w++) {
        if (aWords[w] != bWords[w]) return false;
      }
      i += wordCount * 8;
    }
  }
  for (; i < length; i++) {
    if (a.getUint8(i) != b.getUint8(i)) return false;
  }
  return true;
}
