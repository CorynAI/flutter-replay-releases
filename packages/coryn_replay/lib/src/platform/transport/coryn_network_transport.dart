/// Narrow platform transport for recorded HTTP requests.
abstract interface class CorynNetworkTransport {
  Future<void> addApiRequest(Map<String, Object?> request);
}
