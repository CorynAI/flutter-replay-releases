/// Narrow platform transport for SDK internal failure reports.
abstract interface class RetrecFailureTransport {
  Future<void> reportFailure(String reason, String? type, String? stacktrace);
}
