import '../internal/retrec_runtime.dart';
import 'store/retrec_exchange_copy_store.dart';

/// Request bodies and the other copies that Retrec's HTTP integrations keep for pending exchanges (a response preview
/// and the data of the report waiting for it). Only [RetrecExchangeCopyStore] holds them, and a terminal stop
/// (`Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop) drops every one at once.
abstract final class RetrecRequestBodies {
  /// Keeps [copy] only while a session records, and tells whether it did. [key] is the caller's own object for one
  /// exchange and must be usable as an `Expando` key.
  static bool keep(Object key, Object copy) =>
      RetrecExchangeCopyStore.keep(key, copy, isRecording: RetrecRuntime.instance.isRecording);

  /// What was kept for [key], of the type it was kept with.
  static T? of<T extends Object>(Object key) => RetrecExchangeCopyStore.of(key) as T?;

  static void release(Object key) => RetrecExchangeCopyStore.release(key);
}
