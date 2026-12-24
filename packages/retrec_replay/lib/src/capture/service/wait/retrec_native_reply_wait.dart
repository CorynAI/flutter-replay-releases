import 'dart:async';

/// A wait for native's reply that ends at the first of: the reply or its error, the deadline ([TimeoutException]) or
/// [retire] (`null`). Ending cancels the deadline timer and ignores a later reply or error, which then reaches only this
/// small object: nothing of the capture, its image or its pixels.
final class RetrecNativeReplyWait<T extends Object> {
  RetrecNativeReplyWait(Future<T> reply, this._timeout) {
    _deadline = Timer(_timeout, _expire);
    reply.then(_complete, onError: _fail);
  }

  final Duration _timeout;
  final Completer<T?> _result = Completer<T?>();
  late final Timer _deadline;

  Future<T?> get result => _result.future;

  /// Ends the wait now without a reply. Its waiter resumes in a microtask, never synchronously.
  void retire() => _complete(null);

  void _expire() => _fail(TimeoutException('No native reply', _timeout), StackTrace.empty);

  void _complete(T? value) {
    if (_result.isCompleted) return;
    _deadline.cancel();
    _result.complete(value);
  }

  void _fail(Object error, StackTrace stack) {
    if (_result.isCompleted) return;
    _deadline.cancel();
    _result.completeError(error, stack);
  }
}
