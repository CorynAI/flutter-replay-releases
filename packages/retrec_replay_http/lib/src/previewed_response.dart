import 'package:http/http.dart' as http;

/// Replaces the body of [original] with [stream], reusing [statusCode] and [headers] from the first read.
/// Keeps the final URL after redirects. Only IO responses can detach their socket and call [onDetached].
http.StreamedResponse previewedResponse(
  http.StreamedResponse original,
  int statusCode,
  Map<String, String> headers,
  Stream<List<int>> stream,
  void Function() onDetached,
) {
  if (original case http.BaseResponseWithUrl(:final url)) {
    return _StreamedResponseWithUrl(
      stream,
      statusCode,
      url: url,
      contentLength: original.contentLength,
      request: original.request,
      headers: headers,
      isRedirect: original.isRedirect,
      persistentConnection: original.persistentConnection,
      reasonPhrase: original.reasonPhrase,
    );
  }
  return http.StreamedResponse(
    stream,
    statusCode,
    contentLength: original.contentLength,
    request: original.request,
    headers: headers,
    isRedirect: original.isRedirect,
    persistentConnection: original.persistentConnection,
    reasonPhrase: original.reasonPhrase,
  );
}

final class _StreamedResponseWithUrl extends http.StreamedResponse implements http.BaseResponseWithUrl {
  _StreamedResponseWithUrl(
    super.stream,
    super.statusCode, {
    required this.url,
    super.contentLength,
    super.request,
    super.headers,
    super.isRedirect,
    super.persistentConnection,
    super.reasonPhrase,
  });

  @override
  final Uri url;
}
