/// Narrow platform transport for SDK internal failure reports.
abstract interface class CorynFailureTransport {
  Future<void> reportFailure(String reason, String? type, String? stacktrace);
}
