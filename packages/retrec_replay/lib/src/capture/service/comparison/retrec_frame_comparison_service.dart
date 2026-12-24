import 'dart:typed_data';

import '../../model/retrec_accepted_frame.dart';
import '../../model/retrec_frame_key.dart';
import '../../retrec_pixels_equal.dart';

/// Internal service managing Dart's retained copy of the last frame native accepted, used for unchanged-frame
/// comparison and refresh deadlines.
final class RetrecFrameComparisonService {
  static const int maxRetainedBytes = 768 * 1024 * 4;

  /// Dart's retained copy of the last frame native accepted, kept for the comparison.
  RetrecAcceptedFrame? _acceptedFrame;

  /// Start time of the last capture in this run that was really sent and accepted by native (not the time of the
  /// reply); the refresh deadline counts from it.
  Duration? _lastRealSendAt;

  /// Whether the last capture was skipped as unchanged, so native's copy is unverified since the last real send.
  bool _isLastCaptureSkipped = false;

  bool get isRetainingFrame => _acceptedFrame != null;

  Duration? get lastRealSendAt => _lastRealSendAt;

  bool get isLastCaptureSkipped => _isLastCaptureSkipped;

  void dropAcceptedFrame() => _acceptedFrame = null;

  void clearRun() {
    _acceptedFrame = null;
    _lastRealSendAt = null;
    _isLastCaptureSkipped = false;
  }

  /// Native holds what it accepted. Dart's copy only serves the comparison of a capture under the same explicit hide
  /// policy, so any explicit hide change since it was retained (in either direction, which advances `hideMaskRevision`)
  /// drops it at the next frame or tick, before native readiness, throttling or a capture in flight are considered:
  /// native may not be ready for a long time. Readiness, pacing, health messages and what was already sent stay as they
  /// are; the next capture is sent. Derived policies (platform views, wide masks, links) can change without advancing
  /// that revision, so this check does not cover them.
  void dropIfPolicyChanged(int currentHideMaskRevision) {
    final accepted = _acceptedFrame;
    if (accepted != null && accepted.policy != currentHideMaskRevision) _acceptedFrame = null;
  }

  void retain(RetrecFrameKey key, ByteData pixels, int policy) {
    _acceptedFrame = (key: key, pixels: pixels, policy: policy);
  }

  /// Records a capture that was really sent and accepted by native, starting the next refresh deadline from
  /// [startedAt].
  void recordAccepted(Duration startedAt) {
    _lastRealSendAt = startedAt;
  }

  /// Records whether the latest completed capture outcome skipped sending pixels as unchanged.
  void recordOutcome({required bool skipped}) {
    _isLastCaptureSkipped = skipped;
  }

  /// Whether [pixels] and [key] equal the retained frame; synchronous, so no capture keeps a reference to it.
  bool isEqualToAccepted(RetrecFrameKey key, ByteData pixels) {
    final accepted = _acceptedFrame;
    return accepted != null && accepted.key == key && retrecPixelsEqual(pixels, accepted.pixels);
  }

  /// [unchangedRefreshInterval] after the start of the last capture that was really sent and accepted; from then on an
  /// equal frame is not skipped.
  Duration? refreshAt(Duration unchangedRefreshInterval) {
    final last = _lastRealSendAt;
    return last == null ? null : last + unchangedRefreshInterval;
  }

  /// A skip happened since the last real send and that send is [unchangedRefreshInterval] old.
  bool isRefreshDue(Duration now, Duration unchangedRefreshInterval) {
    final deadline = refreshAt(unchangedRefreshInterval);
    return _isLastCaptureSkipped && deadline != null && now >= deadline;
  }
}
