import 'dart:math' as math;

/// Internal service managing capture memory/native-rejection exponential backoff and privacy-retry budgets.
final class RetrecCaptureBackoffService {
  static const int maxPrivacyRetries = 2;

  /// Retries started since the last capture that was no retry, so an interval holds at most three attempts.
  int _privacyRetries = 0;

  /// Whether the next capture may skip the capture interval to retry one discarded for privacy.
  bool _isPrivacyRetryGranted = false;

  int? _retryAtUs;
  int _retrySeconds = 2;
  int _nativeRejections = 0;
  int? _retryNativeAtUs;

  bool get isPrivacyRetryGranted => _isPrivacyRetryGranted;

  void revokePrivacyRetry() => _isPrivacyRetryGranted = false;

  /// Consumes any pending privacy retry grant at the start of a capture attempt; returns whether this attempt is a
  /// retry.
  bool consumeAttemptStart() {
    if (_isPrivacyRetryGranted) {
      _privacyRetries++;
      _isPrivacyRetryGranted = false;
      return true;
    }
    _privacyRetries = 0;
    _isPrivacyRetryGranted = false;
    return false;
  }

  /// Lets the next composited frame retry a capture discarded for privacy instead of waiting a capture interval, if the
  /// budget allows and the discarded attempt took at most a quarter of the interval. That attempt waited an interval
  /// after the last send, or retried one that did, so sent frames stay an interval apart.
  void grantPrivacyRetry({required Duration startedAt, required Duration now, required Duration captureInterval}) {
    if (_privacyRetries >= maxPrivacyRetries) return;
    if ((now - startedAt) * 4 > captureInterval) return;
    _isPrivacyRetryGranted = true;
  }

  bool isBackedOff(int nowUs) {
    final retryAt = _retryAtUs;
    if (retryAt != null && nowUs < retryAt) return true;
    final retryNativeAt = _retryNativeAtUs;
    return retryNativeAt != null && nowUs < retryNativeAt;
  }

  void recordMemoryBackoff(int nowUs) {
    _retryAtUs = nowUs + _retrySeconds * Duration.microsecondsPerSecond;
    _retrySeconds = math.min(30, _retrySeconds * 2);
  }

  void resetMemoryBackoff() {
    _retryAtUs = null;
    _retrySeconds = 2;
  }

  // The Android bridge reports bitmap allocation failure with the same code as a stale
  // frame. Allow two normal retries, then slow down repeated full-size allocations.
  void recordNativeRejection(int nowUs) {
    if (++_nativeRejections < 3) return;
    final seconds = math.min(30, 2 << math.min(4, _nativeRejections - 3));
    _retryNativeAtUs = nowUs + seconds * Duration.microsecondsPerSecond;
  }

  void resetNativeRejections() {
    _nativeRejections = 0;
    _retryNativeAtUs = null;
  }
}
