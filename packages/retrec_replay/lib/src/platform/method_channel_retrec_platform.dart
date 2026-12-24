import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../capture/retrec_frame_message.dart';
import '../configuration.dart';
import '../state/retrec_state_batch.dart';
import 'retrec_platform.dart';

/// Android implementation: talks to the Kotlin plugin, which calls the Retrec Android SDK.
///
/// SDK calls use `io.retrec.replay/methods` (standard codec, Android main thread) and native callbacks (capture
/// start/stop, recording started) `io.retrec.replay/control`. Binary state batches use `io.retrec.replay/states`, and
/// binary frames, UI-unchanged ticks and capture failure notices `io.retrec.replay/frames`, both handled on a background
/// task queue.
final class MethodChannelRetrecPlatform implements RetrecPlatform, RetrecCaptureFailureNotifier {
  MethodChannelRetrecPlatform({BinaryMessenger? messenger})
    : _messenger = messenger,
      _methods = MethodChannel(methodsChannelName, const StandardMethodCodec(), messenger),
      _control = MethodChannel(controlChannelName, const StandardMethodCodec(), messenger),
      _states = BasicMessageChannel<ByteData>(statesChannelName, const BinaryCodec(), binaryMessenger: messenger),
      _frames = BasicMessageChannel<ByteData>(framesChannelName, const BinaryCodec(), binaryMessenger: messenger);

  static const String methodsChannelName = 'io.retrec.replay/methods';
  static const String controlChannelName = 'io.retrec.replay/control';
  static const String statesChannelName = 'io.retrec.replay/states';
  static const String framesChannelName = 'io.retrec.replay/frames';

  /// Message type bytes of the frames channel.
  static const int frameMessageType = 1;
  static const int unchangedMessageType = 2;
  static const int captureFailureMessageType = RetrecCaptureFailureMessage.type;

  final BinaryMessenger? _messenger;
  final MethodChannel _methods;
  final MethodChannel _control;
  final BasicMessageChannel<ByteData> _states;
  final BasicMessageChannel<ByteData> _frames;
  static final ByteData _unchangedMessage = ByteData(1)..setUint8(0, unchangedMessageType);
  bool _headerPending = false;

  /// Attachment generation from the last `attach`; native drops messages of other generations.
  int _generation = 0;

  /// Whether the last `attach` succeeded and its reply says that native reads capture failure notices. An older
  /// native plugin sends no `captureFailuresSupported`, and would not know the message type.
  bool _isCaptureFailuresSupported = false;

  @override
  bool get isSupported => true;

  @override
  Future<RetrecNativeStatus> attach(RetrecPlatformListener listener) async {
    // Until this attach succeeded, the native side is unknown.
    _isCaptureFailuresSupported = false;
    _control.setMethodCallHandler((MethodCall call) => _onControl(listener, call));
    final status = (await _methods.invokeMapMethod<String, Object?>('attach'))!;
    _generation = status['generation']! as int;
    final nativeStatus = RetrecNativeStatus(
      captureTargetFps: status['captureTargetFps'] as double?,
      captureRun: status['captureRun']! as int,
      sessionId: status['sessionId'] as String?,
      geometryRevision: status['geometryRevision']! as int,
      isRecordingStopped: status['isRecordingStopped']! as bool,
      isSurfaceLive: status['isSurfaceLive']! as bool,
      isUxBridgeSupported: status['uxBridgeSupported'] as bool? ?? false,
      isApiFailureDetectionSupported: status['apiFailureDetectionSupported'] == true,
    );
    _isCaptureFailuresSupported = status['captureFailuresSupported'] == true;
    return nativeStatus;
  }

  /// Native discards control replies, so a failure is reported here instead of being returned.
  Future<void> _onControl(RetrecPlatformListener listener, MethodCall call) async {
    try {
      _dispatchControl(listener, call);
    } catch (error, stack) {
      listener.reportFailure('control ${call.method}', error, stack);
    }
  }

  void _dispatchControl(RetrecPlatformListener listener, MethodCall call) {
    final arguments = call.arguments;
    switch (call.method) {
      case 'captureStart':
        final map = arguments as Map<Object?, Object?>;
        listener.onCaptureStart(map['targetFps']! as double, map['run']! as int);
      case 'captureStop':
        listener.onCaptureStop();
      case 'captureInvalidate':
        final map = arguments as Map<Object?, Object?>;
        listener.onCaptureInvalidate(map['geometryRevision']! as int);
      case 'captureReady':
        listener.onCaptureReady();
      case 'recordingStarted':
        final map = arguments as Map<Object?, Object?>;
        listener.onRecordingStarted(map['sessionId']! as String);
      case 'recordingStopped':
        listener.onRecordingStopped();
      case 'surfaceLive':
        final map = arguments as Map<Object?, Object?>;
        listener.onSurfaceLive(map['isLive']! as bool);
      default:
        throw MissingPluginException('Unknown Retrec control call ${call.method}');
    }
  }

  @override
  Future<void> init(String apiKey, RetrecConfiguration? configuration) {
    return _methods.invokeMethod<void>('init', <String, Object?>{
      'apiKey': apiKey,
      'configuration': configuration?.toMap(),
    });
  }

  @override
  Future<void> startRecording(String? delayReason, RetrecRecordingConfiguration? configuration) {
    return _methods.invokeMethod<void>('startRecording', <String, Object?>{
      'delayReason': delayReason,
      'configuration': configuration?.toMap(),
    });
  }

  @override
  Future<void> stopRecording(String? reason) {
    return _methods.invokeMethod<void>('stopRecording', <String, Object?>{'reason': reason});
  }

  @override
  Future<int> registerScreen(
    String name,
    bool isDialog,
    Map<String, Object>? arguments, {
    RetrecScreenRecordingConfiguration recordingConfiguration = const RetrecScreenRecordingConfiguration(),
  }) async {
    final handle = await _methods.invokeMethod<int>('registerScreen', <String, Object?>{
      'name': name,
      'isDialog': isDialog,
      'arguments': arguments,
      ...recordingConfiguration.toMap(),
    });
    return handle!;
  }

  @override
  Future<void> unregisterScreen(int handle) {
    return _methods.invokeMethod<void>('unregisterScreen', <String, Object?>{'handle': handle});
  }

  /// A native SDK older than this call does not know it; the block then stays local to Dart.
  @override
  Future<void> setUiCapturesDisabledByScreen(bool isDisabled) async {
    try {
      await _methods.invokeMethod<void>('setUiCapturesDisabledByScreen', <String, Object?>{'isDisabled': isDisabled});
    } on MissingPluginException {
      return;
    }
  }

  /// Not caught for a native SDK that does not know the call: the app must hear that touches are not paused.
  @override
  Future<void> setUiCapturesPausedByClient(bool isPaused) {
    return _methods.invokeMethod<void>('setUiCapturesPausedByClient', <String, Object?>{'isPaused': isPaused});
  }

  @override
  Future<void> addEvent(String eventId, String? stateJson, int timePassedMs) {
    return _methods.invokeMethod<void>('addEvent', <String, Object?>{
      'eventId': eventId,
      'stateJson': stateJson,
      'timePassedMs': timePassedMs,
    });
  }

  @override
  Future<void> addApiRequest(Map<String, Object?> request) {
    return _methods.invokeMethod<void>('addApiRequest', request);
  }

  @override
  Future<void> reportUxEvent(String eventId, {int timePassedMs = 0, int? durationMs}) async {
    try {
      await _methods.invokeMethod<void>('reportUxEvent', <String, Object?>{
        'eventId': eventId,
        'timePassedMs': timePassedMs,
        'durationMs': durationMs,
      });
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<void> detectApiFailure(Map<String, Object?> request) {
    return _methods.invokeMethod<void>('detectApiFailure', request);
  }

  @override
  Future<void> onApiInterceptorInstalled() async {
    try {
      await _methods.invokeMethod<void>('onApiInterceptorInstalled');
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<void> onApiRequestStarted(int id) async {
    try {
      await _methods.invokeMethod<void>('onApiRequestStarted', <String, Object?>{'id': id});
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<void> onApiRequestFinished(int id) async {
    try {
      await _methods.invokeMethod<void>('onApiRequestFinished', <String, Object?>{'id': id});
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<void> onApiCallFinished({
    required String? identity,
    required String method,
    required int sentAtUs,
    required int answeredAtUs,
    required bool isSuccessful,
    required bool isJsonResponse,
  }) async {
    try {
      await _methods.invokeMethod<void>('onApiCallFinished', <String, Object?>{
        'identity': identity,
        'method': method,
        'sentAtUs': sentAtUs,
        'answeredAtUs': answeredAtUs,
        'isSuccessful': isSuccessful,
        'isJsonResponse': isJsonResponse,
      });
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<void> showToast(String text, bool isLong) {
    return _methods.invokeMethod<void>('showToast', <String, Object?>{'text': text, 'isLong': isLong});
  }

  @override
  Future<void> setUserId(String? userId) {
    return _methods.invokeMethod<void>('setUserId', <String, Object?>{'userId': userId});
  }

  @override
  Future<bool> sendStateBatch(Uint8List batch) async {
    final data = ByteData.sublistView(batch)
      ..setUint32(RetrecStateBatchWriter.generationOffset, _generation, Endian.little);
    final reply = await _states.send(data);
    return reply != null && reply.lengthInBytes > 0 && reply.getUint8(0) == 0;
  }

  @override
  Future<RetrecFrameResult> sendFrame(Uint8List header, ByteData pixels) async {
    final data = ByteData.sublistView(header)
      ..setUint32(RetrecFrameMessage.generationOffset, _generation, Endian.little);
    // BinaryCodec passes these bytes through unchanged. A synchronous enqueue failure must propagate
    // before the next part is sent, so this skips `_frames.binaryMessenger`: with platform channel
    // profiling it is an async wrapper that turns the failure into a failed future.
    final messenger = _messenger ?? ServicesBinding.instance.defaultBinaryMessenger;
    if (_headerPending) {
      // The previous pixel enqueue threw. Native consumes the next nonempty message as
      // pixels. One byte can never be valid RGBA, so it retires the orphaned header.
      messenger.send(framesChannelName, _unchangedMessage)?.ignore();
      _headerPending = false;
    }
    final headerReply = messenger.send(framesChannelName, data);
    _headerPending = true;
    headerReply?.ignore();
    final pixelReply = messenger.send(framesChannelName, pixels);
    _headerPending = false;
    final reply = await pixelReply;
    final code = reply == null || reply.lengthInBytes == 0 ? RetrecFrameResult.rejected.index : reply.getUint8(0);
    return RetrecFrameResult.values[code];
  }

  @override
  Future<bool> sendUiUnchanged() async {
    if (_headerPending) return false;
    final reply = await _frames.send(_unchangedMessage);
    return reply != null && reply.lengthInBytes > 0 && reply.getUint8(0) == 0;
  }

  /// Queued synchronously on the frames channel, in order with frames, and never awaited. Like [sendFrame] it skips
  /// `_frames.binaryMessenger`, so no profiling wrapper defers the enqueue.
  @override
  void notifyCaptureFailure(RetrecCaptureFailureReason reason, {required int geometryRevision, required int run}) {
    // After an orphaned header native reads the next nonempty message as its pixels; the notice is dropped then, and
    // the next frame retires the header.
    if (!_isCaptureFailuresSupported || _headerPending) return;
    final message = RetrecCaptureFailureMessage.encode(
      reason: reason,
      generation: _generation,
      geometryRevision: geometryRevision,
      run: run,
    );
    try {
      final messenger = _messenger ?? ServicesBinding.instance.defaultBinaryMessenger;
      messenger.send(framesChannelName, message)?.ignore();
    } on OutOfMemoryError {
      rethrow;
    } catch (_) {
      // Best effort: a notice that cannot be queued is dropped, neither retried nor reported.
    }
  }

  @override
  Future<bool> eraseAllData() async {
    return await _methods.invokeMethod<bool>('eraseAllData') ?? false;
  }

  @override
  Future<Map<String, Object?>> debugStats() async {
    final stats = await _methods.invokeMapMethod<String, Object?>('debugStats');
    return stats ?? const <String, Object?>{};
  }

  @override
  Future<void> reportFailure(String reason, String? type, String? stacktrace) {
    return _methods.invokeMethod<void>('reportFailure', <String, Object?>{
      'reason': reason,
      'type': type,
      'stacktrace': stacktrace,
    });
  }
}
