import 'dart:io' show HttpException;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show NetworkImageLoadException;

import '../state/coryn_state.dart';
import 'coryn_diagnostic_stack.dart';
import 'store/coryn_error_reporter_store.dart';
import 'store/coryn_error_reporter_store_impl.dart';

/// Records uncaught Flutter framework and platform-dispatcher errors as Coryn events. `Coryn.init` installs it.
///
/// Dart errors do not crash the process, so the native crash reporting does not see them. Previous handlers keep
/// running; a handler assigned later without chaining replaces Coryn's.
///
/// Errors that Coryn's packages caught in app callbacks and present themselves are not recorded: they are handled, and
/// their stack can be app-supplied text.
///
/// At most [maxEventsPerWindow] errors are recorded in each one-second window, so an error repeated every frame (a
/// failing animation listener or paint) costs little; the others, distinct ones too, still reach the previous handlers.
abstract final class CorynErrorReporter {
  /// Event id of recorded errors.
  static const String eventId = 'FlutterError';
  static const int maxMessageLength = 2000;
  static const int maxStackLines = 40;
  static const int maxEventsPerWindow = CorynErrorReporterStoreImpl.maxEventsPerWindow;
  static const Duration window = CorynErrorReporterStoreImpl.window;
  static final _libraryName = RegExp(r'^[\w.-]{1,80}(?: (?:library|framework|dispatcher|resource service))?$');

  /// Current time for the recording window; tests replace it.
  @visibleForTesting
  static Duration Function() get now => CorynErrorReporterStore.now;

  @visibleForTesting
  static set now(Duration Function() value) => CorynErrorReporterStore.now = value;

  /// Installs the handlers once per isolate. [includeMessages] adds the (truncated) error message to recorded errors,
  /// which always hold the type, library and stack frames. The message is null for errors whose text repeats a full
  /// URL ([NetworkImageLoadException], an [HttpException] with a URI) or raw input (a [FormatException] with a
  /// source), and for any other whose truncated message contains `://`: an absolute URL, also one that a wrapper or
  /// package:http's `ClientException` repeats. Such URLs and inputs can contain credentials.
  static void install({
    required bool includeMessages,
    required bool Function() isRecordingStopped,
    required void Function(String eventId, CorynState state) addEvent,
  }) {
    if (CorynErrorReporterStore.isInstalled) return;
    CorynErrorReporterStore.isInstalled = true;
    final previousFlutterHandler = CorynErrorReporterStore.previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = CorynErrorReporterStore.flutterHandler = (FlutterErrorDetails details) {
      if (!_isPresentedByCoryn(details)) {
        _record(
          details.exception,
          details.stack,
          details.library,
          isFatal: false,
          includeMessages: includeMessages,
          isRecordingStopped: isRecordingStopped,
          addEvent: addEvent,
        );
      }
      previousFlutterHandler?.call(details);
    };
    final dispatcher = ui.PlatformDispatcher.instance;
    final previousDispatcherHandler = CorynErrorReporterStore.previousDispatcherHandler = dispatcher.onError;
    dispatcher.onError = CorynErrorReporterStore.dispatcherHandler = (Object error, StackTrace stack) {
      _record(
        error,
        stack,
        'platform dispatcher',
        isFatal: true,
        includeMessages: includeMessages,
        isRecordingStopped: isRecordingStopped,
        addEvent: addEvent,
      );
      return previousDispatcherHandler?.call(error, stack) ?? false;
    };
  }

  /// Restores the handlers that Coryn still owns and allows another install, for `CorynRuntime.debugReset`.
  static void debugReset() => CorynErrorReporterStore.reset();

  static bool _isPresentedByCoryn(FlutterErrorDetails details) => details.library?.startsWith('coryn_replay') ?? false;

  /// Never throws: a failure here must not keep the previous handlers from running.
  static void _record(
    Object error,
    StackTrace? stack,
    String? library, {
    required bool isFatal,
    required bool includeMessages,
    required bool Function() isRecordingStopped,
    required void Function(String eventId, CorynState state) addEvent,
  }) {
    try {
      if (isRecordingStopped() || !CorynErrorReporterStore.takeWindowBudget()) return;
      final frames = diagnosticFrames(stack, maxStackLines);
      final state = CorynJsonState(<String, Object?>{
        'type': error.runtimeType.toString(),
        'library': library != null && _libraryName.hasMatch(library) ? library : null,
        'uncaught': isFatal,
        if (includeMessages) 'message': _message(error),
        'stack': frames?.toList(growable: false),
      });
      addEvent(eventId, state);
    } catch (_) {
      // A throwing toString() of the app's error, for example.
    }
  }

  /// Null for the errors named in [install]; the known URL- and input-bearing types are not converted.
  static String? _message(Object error) {
    if (error is NetworkImageLoadException ||
        (error is HttpException && error.uri != null) ||
        (error is FormatException && error.source != null)) {
      return null;
    }
    var message = error.toString();
    if (message.length > maxMessageLength) {
      // A cut after a lead surrogate would leave a lone surrogate, which is not valid Unicode text.
      final isPairSplit = (message.codeUnitAt(maxMessageLength - 1) & 0xFC00) == 0xD800;
      message = message.substring(0, isPairSplit ? maxMessageLength - 1 : maxMessageLength);
    }
    // Only the kept text is checked: it is all that is recorded.
    return message.contains('://') ? null : message;
  }
}
