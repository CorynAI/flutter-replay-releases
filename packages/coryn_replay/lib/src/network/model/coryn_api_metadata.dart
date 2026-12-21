/// Collected API request metadata map (headers or URL parameters) and whether limits truncated it.
final class CorynApiMetadata {
  const CorynApiMetadata(this.values, this.isTruncated);

  final Map<String, List<String>> values;
  final bool isTruncated;
}
