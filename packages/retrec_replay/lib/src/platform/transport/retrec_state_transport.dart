import 'dart:typed_data';

/// Narrow platform transport for binary state batches.
abstract interface class RetrecStateTransport {
  Future<bool> sendStateBatch(Uint8List batch);
}
