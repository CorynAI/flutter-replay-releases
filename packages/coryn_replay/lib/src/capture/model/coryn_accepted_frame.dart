import 'dart:typed_data';

import 'coryn_frame_key.dart';

/// The last accepted frame: its key, its read-back pixels and the hide mask revision it was retained under.
typedef CorynAcceptedFrame = ({CorynFrameKey key, ByteData pixels, int policy});
