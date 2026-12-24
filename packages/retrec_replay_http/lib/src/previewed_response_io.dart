import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'previewed_response.dart' as other;

/// Like the default `previewedResponse`, but an [IOStreamedResponse] stays one, with `detachSocket` of [original]; a
/// successful detach calls [onDetached]: the app took the connection, so the body's preview will never be reported.
http.StreamedResponse previewedResponse(
  http.StreamedResponse original,
  int statusCode,
  Map<String, String> headers,
  Stream<List<int>> stream,
  void Function() onDetached,
) {
  if (original is! IOStreamedResponse) {
    return other.previewedResponse(original, statusCode, headers, stream, onDetached);
  }
  if (original case http.BaseResponseWithUrl(:final url)) {
    return _IOStreamedResponseWithUrl(original, statusCode, headers, stream, onDetached, url);
  }
  return _IOStreamedResponse(original, statusCode, headers, stream, onDetached);
}

class _IOStreamedResponse extends IOStreamedResponse {
  _IOStreamedResponse(
    this._original,
    int statusCode,
    Map<String, String> headers,
    Stream<List<int>> stream,
    this._onDetached,
  ) : super(
        stream,
        statusCode,
        contentLength: _original.contentLength,
        request: _original.request,
        headers: headers,
        isRedirect: _original.isRedirect,
        persistentConnection: _original.persistentConnection,
        reasonPhrase: _original.reasonPhrase,
      );

  final IOStreamedResponse _original;
  final void Function() _onDetached;

  @override
  Future<Socket> detachSocket() => _original.detachSocket().then((Socket socket) {
    _onDetached();
    return socket;
  });
}

final class _IOStreamedResponseWithUrl extends _IOStreamedResponse implements http.BaseResponseWithUrl {
  _IOStreamedResponseWithUrl(
    super._original,
    super.statusCode,
    super.headers,
    super.stream,
    super._onDetached,
    this.url,
  );

  @override
  final Uri url;
}
