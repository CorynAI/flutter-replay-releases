/// Testable in-RAM store holding weak copies of pending HTTP exchange payloads for the active recording session.
///
/// Dropping [_copies] on a terminal stop releases every retained body/preview at once even while the app still holds
/// the request or response object.
final class RetrecExchangeCopyStoreImpl {
  Expando<Object>? _copies;

  bool keep(Object key, Object copy, {required bool isRecording}) {
    if (!isRecording) return false;
    (_copies ??= Expando<Object>())[key] = copy;
    return true;
  }

  Object? of(Object key) => _copies?[key];

  void release(Object key) => _copies?[key] = null;

  void clear() => _copies = null;
}
