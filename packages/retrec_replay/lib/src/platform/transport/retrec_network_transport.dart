/// Narrow platform transport for recorded HTTP requests.
abstract interface class RetrecNetworkTransport {
  Future<void> addApiRequest(Map<String, Object?> request);
}
