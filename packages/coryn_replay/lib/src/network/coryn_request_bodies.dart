import '../internal/coryn_runtime.dart';
import 'store/coryn_exchange_copy_store.dart';

/// Request bodies and the other copies that Coryn's HTTP integrations keep for pending exchanges (a response preview
/// and the data of the report waiting for it). Only [CorynExchangeCopyStore] holds them, and a terminal stop
/// (`Coryn.stopRecording`, `Coryn.eraseAllData` or a native stop) drops every one at once.
abstract final class CorynRequestBodies {
  /// Keeps [copy] only while a session records, and tells whether it did. [key] is the caller's own object for one
  /// exchange and must be usable as an `Expando` key.
  static bool keep(Object key, Object copy) =>
      CorynExchangeCopyStore.keep(key, copy, isRecording: CorynRuntime.instance.isRecording);

  /// What was kept for [key], of the type it was kept with.
  static T? of<T extends Object>(Object key) => CorynExchangeCopyStore.of(key) as T?;

  static void release(Object key) => CorynExchangeCopyStore.release(key);
}
