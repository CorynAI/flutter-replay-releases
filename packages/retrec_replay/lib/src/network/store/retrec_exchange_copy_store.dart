import 'retrec_exchange_copy_store_impl.dart';

/// Process-scope in-RAM store for pending HTTP exchange copies. Holds no logic; delegates to [RetrecExchangeCopyStoreImpl].
abstract final class RetrecExchangeCopyStore {
  static final RetrecExchangeCopyStoreImpl _impl = RetrecExchangeCopyStoreImpl();

  static bool keep(Object key, Object copy, {required bool isRecording}) =>
      _impl.keep(key, copy, isRecording: isRecording);

  static Object? of(Object key) => _impl.of(key);

  static void release(Object key) => _impl.release(key);

  static void clear() => _impl.clear();
}
