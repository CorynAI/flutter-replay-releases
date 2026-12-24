/// Narrow platform transport for UX issue events and API request/call UX tracking.
abstract interface class RetrecUxTransport {
  Future<void> reportUxEvent(String eventId, {int timePassedMs = 0, int? durationMs});

  Future<void> detectApiFailure(Map<String, Object?> request);

  Future<void> onApiInterceptorInstalled();

  Future<void> onApiRequestStarted(int id);

  Future<void> onApiRequestFinished(int id);

  Future<void> onApiCallFinished({
    required String? identity,
    required String method,
    required int sentAtUs,
    required int answeredAtUs,
    required bool isSuccessful,
    required bool isJsonResponse,
  });
}
