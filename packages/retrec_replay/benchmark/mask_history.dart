import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Material, MaterialApp, TextField;
import 'package:retrec_replay/retrec_replay.dart';
import 'package:retrec_replay/src/capture/retrec_hidden_layers.dart';
import 'package:retrec_replay/src/capture/retrec_mask_history.dart';
import 'package:retrec_replay/src/internal/retrec_runtime.dart';

// Profile on an Android demo host with the SDK overridden to this checkout. No recording or network.
const _batch = 16;
const _warmup = 6;
const _samples = 31;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Mask count, shifted and the number of nested oval clips around the grid.
  final layout = ValueNotifier((0, false, 0));
  runApp(
    RetrecRoot(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder(
          valueListenable: layout,
          builder: (context, value, _) => LayoutBuilder(
            builder: (context, constraints) {
              final dx = constraints.maxWidth / 10;
              final dy = constraints.maxHeight / 10;
              final grid = Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFFFFFFFF)),
                  for (var i = 0; i < value.$1; i++)
                    Positioned(
                      left: dx * (i % 10 + (value.$2 ? 0.3 : 0.0)),
                      top: dy * (i ~/ 10),
                      width: dx * 0.6,
                      height: dy * 0.4,
                      child: const RetrecHide(child: ColoredBox(color: Color(0xFFFF0000))),
                    ),
                ],
              );
              return switch (value.$3) {
                0 => grid,
                1 => ClipOval(child: grid),
                _ => ClipOval(child: ClipOval(child: grid)),
              };
            },
          ),
        ),
      ),
    ),
  );
  final binding = WidgetsBinding.instance;
  await binding.endOfFrame;
  await binding.waitUntilFirstFrameRasterized;
  final root = RetrecRuntime.instance.capture.root!;
  final scale = math.min(768 / root.size.width, 1024 / root.size.height);
  final width = (root.size.width * scale).round();
  final height = (root.size.height * scale).round();
  final buffer = ByteData(width * height * 4);
  debugPrint('MASK_BENCH size=${width}x$height batch=$_batch samples=$_samples');
  for (final count in [0, 1, 20, 100]) {
    final stable = <double>[];
    final moved = <double>[];
    final fill = <double>[];
    final timer = Stopwatch();
    for (var round = -_warmup; round < _samples; round++) {
      layout.value = (count, false, 0);
      await binding.endOfFrame;
      timer.reset();
      timer.start();
      final pending = List.generate(_batch, (_) => RetrecMaskHistory()..sample(root));
      timer.stop();
      if (round >= 0) stable.add(timer.elapsedMicroseconds / _batch);
      layout.value = (count, true, 0);
      await binding.endOfFrame;
      timer.reset();
      timer.start();
      for (final history in pending) {
        history.sample(root);
      }
      timer.stop();
      if (round >= 0) moved.add(timer.elapsedMicroseconds / _batch);
      timer.reset();
      timer.start();
      var covered = 0;
      for (final history in pending) {
        if (history.invalid) throw StateError('Unexpected invalidation');
        if (history.moved && history.applyUnion(buffer, width, height, scale)) covered++;
      }
      timer.stop();
      if (covered != (count == 0 ? 0 : _batch)) throw StateError('Missing union');
      if (round >= 0) fill.add(timer.elapsedMicroseconds / _batch);
    }
    debugPrint('MASK_BENCH n=$count initial=${_summary(stable)} resample=${_summary(moved)} overlay=${_summary(fill)}');
  }
  // The same oval, or an oval inside an equal oval, is repainted over all 100 masks. Equivalent paths must permit a
  // skip. Nested clips repeat two path comparisons per mask, which a sample should make only once each.
  for (final (name, ovals) in [('sharedPath', 1), ('nestedPath', 2)]) {
    layout.value = (100, false, ovals);
    await binding.endOfFrame;
    final stationary = <double>[];
    for (var round = -_warmup; round < _samples; round++) {
      final pending = List.generate(_batch, (_) => RetrecMaskHistory()..sample(root));
      root.markNeedsPaint();
      await binding.endOfFrame;
      final timer = Stopwatch()..start();
      for (final history in pending) {
        history.sample(root);
      }
      timer.stop();
      if (pending.any((h) => h.invalid || h.moved)) throw StateError('Expected stationary masks');
      if (round >= 0) stationary.add(timer.elapsedMicroseconds / _batch);
    }
    debugPrint('MASK_BENCH n=100 $name=${_summary(stationary)}');
  }
  await _measurePendingPolicy();
  await _measurePublicPolicy();
  debugPrint('MASK_BENCH done');
}

// Model a read-back that spans another composited frame. Include the element walk,
// a moving hidden editor, two followers of its target and 100 unrelated rows.
Future<void> _measurePendingPolicy() async {
  final link = LayerLink();
  final moved = ValueNotifier(false);
  runApp(
    RetrecRoot(
      child: MaterialApp(
        home: Material(
          child: Stack(
            children: [
              SingleChildScrollView(
                child: Column(children: [for (var i = 0; i < 100; i++) SizedBox(height: 32, child: Text('Row $i'))]),
              ),
              ValueListenableBuilder(
                valueListenable: moved,
                builder: (_, moving, child) => Positioned(top: moving ? 24 : 0, left: 0, width: 240, child: child!),
                child: RetrecHide(
                  child: CompositedTransformTarget(link: link, child: const TextField()),
                ),
              ),
              for (var i = 0; i < 2; i++)
                CompositedTransformFollower(link: link, child: const SizedBox.square(dimension: 20)),
            ],
          ),
        ),
      ),
    ),
  );
  final binding = WidgetsBinding.instance;
  await binding.endOfFrame;
  final root = RetrecRuntime.instance.capture.root!;
  final samples = <double>[];
  for (var round = -_warmup; round < _samples; round++) {
    moved.value = false;
    await binding.endOfFrame;
    final pending = List.generate(_batch, (_) {
      final history = RetrecMaskHistory();
      final hidden = collectHiddenLayers(root, history: history);
      return history
        ..sample(root)
        ..watchWideMasks(root, hidden.wideBoundaries);
    });
    moved.value = true;
    await binding.endOfFrame;
    final timer = Stopwatch()..start();
    for (final history in pending) {
      history.sample(root);
      history.checkDerivedPolicy(() => resolvePendingPolicy(root, history));
    }
    timer.stop();
    if (pending.any((history) => history.invalid || !history.moved)) throw StateError('Expected known movement');
    if (round >= 0) samples.add(timer.elapsedMicroseconds / _batch);
  }
  debugPrint('MASK_BENCH pendingPolicy=${_summary(samples)}');
}

// A first automatic mask can appear while a public scene is pending.
// Measure what it costs to verify that the scene stayed public for one frame.
Future<void> _measurePublicPolicy() async {
  runApp(
    RetrecRoot(
      child: MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: Column(children: [for (var i = 0; i < 100; i++) SizedBox(height: 32, child: Text('Row $i'))]),
          ),
        ),
      ),
    ),
  );
  final binding = WidgetsBinding.instance;
  await binding.endOfFrame;
  final root = RetrecRuntime.instance.capture.root!;
  final samples = <double>[];
  for (var round = -_warmup; round < _samples; round++) {
    final pending = List.generate(_batch, (_) {
      final history = RetrecMaskHistory();
      final hidden = collectHiddenLayers(root, history: history);
      if (hidden.masks.isNotEmpty) throw StateError('Expected a public scene');
      return history
        ..sample(root)
        ..watchWideMasks(root, hidden.wideBoundaries);
    });
    await binding.endOfFrame;
    final timer = Stopwatch()..start();
    for (final history in pending) {
      history.sample(root);
      history.checkDerivedPolicy(() => resolvePendingPolicy(root, history));
    }
    timer.stop();
    if (pending.any((history) => history.invalid || history.moved)) throw StateError('Unexpected public change');
    if (round >= 0) samples.add(timer.elapsedMicroseconds / _batch);
  }
  debugPrint('MASK_BENCH publicPolicy=${_summary(samples)}');
}

String _summary(List<double> values) {
  values.sort();
  return '${values[values.length ~/ 2].toStringAsFixed(2)}/${values[(_samples * .95).ceil() - 1].toStringAsFixed(2)}';
}
