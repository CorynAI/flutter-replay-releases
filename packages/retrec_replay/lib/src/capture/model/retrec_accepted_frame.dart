import 'dart:typed_data';

import 'retrec_frame_key.dart';

/// The last accepted frame: its key, its read-back pixels and the hide mask revision it was retained under.
typedef RetrecAcceptedFrame = ({RetrecFrameKey key, ByteData pixels, int policy});
