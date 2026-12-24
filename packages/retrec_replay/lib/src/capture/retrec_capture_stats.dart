import '../platform/retrec_platform.dart';

/// Timing and outcome counters of Dart UI captures, for tests and benchmarks. Counts, totals and maxima are never
/// reset: they accumulate over every native capture run, stop and restart in this isolate.
final class RetrecCaptureStats {
  int accepted = 0;
  int busy = 0;
  int rejected = 0;
  int rejectedCaptures = 0;
  int outOfMemoryErrors = 0;
  int unchangedTicks = 0;

  /// Captures not sent because their pixels and header (every field except `timePassedMs`) equal the last accepted
  /// frame; native got a health message.
  int skippedUnchanged = 0;

  /// Attempts discarded before handoff because mask coverage was uncertain at the decision, in every run so far: a new
  /// run, a stop or a restart does not reset it. Compare two readings to count the discards of one interval.
  /// A simultaneous pause or geometry change still counts once. A later mask change cannot reclassify a drop.
  /// The scheduler requests a fresh capture without reporting a failure.
  int privacyDiscards = 0;

  /// Captures started in the next composited frame after a privacy discard, instead of a capture interval later. Never
  /// reset.
  int privacyRetries = 0;

  /// Frames produced while a capture was pending, whose masks and policy were checked again on the UI thread. Not part
  /// of the walk times below.
  int pendingWalks = 0;
  Duration totalPendingWalk = Duration.zero;
  Duration maxPendingWalk = Duration.zero;

  int lastHiddenLayers = 0;
  int lastBytes = 0;

  /// UI-thread time to collect hidden layers, rebuild the scene and start rasterization, for sent and skipped captures.
  Duration totalWalk = Duration.zero;
  Duration maxWalk = Duration.zero;

  /// Rasterization and GPU-to-CPU read-back (asynchronous, off the UI thread), for sent and skipped captures.
  Duration totalReadback = Duration.zero;

  /// UI-thread time to apply any additional mask for movement and build the frame header.
  Duration totalEncode = Duration.zero;

  /// UI-thread time to compare the pixels with the last accepted frame, for sent and skipped captures.
  Duration totalCompare = Duration.zero;
  Duration maxCompare = Duration.zero;

  /// Channel round trip until native's reply, which for an accepted frame usually includes its copy and composition.
  Duration totalSend = Duration.zero;
  Duration totalCapture = Duration.zero;
  Duration maxCapture = Duration.zero;

  int get frames => accepted + busy + rejected;

  void record({
    required RetrecFrameResult result,
    required int hiddenLayers,
    required int bytes,
    required Duration walk,
    required Duration readback,
    required Duration encode,
    Duration compare = Duration.zero,
    required Duration send,
    required Duration total,
  }) {
    switch (result) {
      case RetrecFrameResult.accepted:
        accepted++;
      case RetrecFrameResult.busy:
        busy++;
      case RetrecFrameResult.rejected:
        rejected++;
    }
    lastHiddenLayers = hiddenLayers;
    lastBytes = bytes;
    _recordRendered(walk, readback, compare);
    totalEncode += encode;
    totalSend += send;
    totalCapture += total;
    if (total > maxCapture) maxCapture = total;
  }

  void recordSkipped({required Duration walk, required Duration readback, required Duration compare}) {
    skippedUnchanged++;
    _recordRendered(walk, readback, compare);
  }

  void recordPendingWalk(Duration walk) {
    pendingWalks++;
    totalPendingWalk += walk;
    if (walk > maxPendingWalk) maxPendingWalk = walk;
  }

  void _recordRendered(Duration walk, Duration readback, Duration compare) {
    totalWalk += walk;
    if (walk > maxWalk) maxWalk = walk;
    totalReadback += readback;
    totalCompare += compare;
    if (compare > maxCompare) maxCompare = compare;
  }

  Map<String, Object> toMap() {
    final rendered = frames + skippedUnchanged;
    double average(Duration total, int count) => count == 0 ? 0 : total.inMicroseconds / count / 1000;
    return <String, Object>{
      'frames': frames,
      'accepted': accepted,
      'busy': busy,
      'rejected': rejected,
      'rejectedCaptures': rejectedCaptures,
      'outOfMemoryErrors': outOfMemoryErrors,
      'unchangedTicks': unchangedTicks,
      'lastHiddenLayers': lastHiddenLayers,
      'lastBytes': lastBytes,
      'avgWalkMs': average(totalWalk, rendered),
      'maxWalkMs': maxWalk.inMicroseconds / 1000,
      'avgReadbackMs': average(totalReadback, rendered),
      'avgEncodeMs': average(totalEncode, frames),
      'avgSendMs': average(totalSend, frames),
      'avgCaptureMs': average(totalCapture, frames),
      'maxCaptureMs': maxCapture.inMicroseconds / 1000,
      'skippedUnchanged': skippedUnchanged,
      'avgCompareMs': average(totalCompare, rendered),
      'maxCompareMs': maxCompare.inMicroseconds / 1000,
      'privacyDiscards': privacyDiscards,
      'privacyRetries': privacyRetries,
      'pendingWalks': pendingWalks,
      'avgPendingWalkMs': average(totalPendingWalk, pendingWalks),
      'maxPendingWalkMs': maxPendingWalk.inMicroseconds / 1000,
    };
  }
}
