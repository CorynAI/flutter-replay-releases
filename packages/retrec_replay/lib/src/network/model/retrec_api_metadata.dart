/// Collected API request metadata map (headers or URL parameters) and whether limits truncated it.
final class RetrecApiMetadata {
  const RetrecApiMetadata(this.values, this.isTruncated);

  final Map<String, List<String>> values;
  final bool isTruncated;
}
