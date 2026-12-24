import 'dart:ffi';
import 'dart:typed_data';

/// Whether [a] and [b] hold the same bytes, compared by the C library's `memcmp`: on a Pixel 7 the Dart word loop over
/// two equal 461 x 1024 read-backs took 3 to 6 ms of the UI thread, `memcmp` about a fifth of that.
bool retrecPixelsEqual(ByteData a, ByteData b) {
  final length = a.lengthInBytes;
  if (b.lengthInBytes != length) return false;
  final aBytes = a.buffer.asUint8List(a.offsetInBytes, length);
  final bBytes = b.buffer.asUint8List(b.offsetInBytes, length);
  return _memcmp(aBytes.address, bBytes.address, length) == 0;
}

@Native<Int Function(Pointer<Uint8>, Pointer<Uint8>, Size)>(symbol: 'memcmp', isLeaf: true)
external int _memcmp(Pointer<Uint8> a, Pointer<Uint8> b, int length);
