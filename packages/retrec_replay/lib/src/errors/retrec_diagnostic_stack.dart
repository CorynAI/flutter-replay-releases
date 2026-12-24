import 'dart:convert';

// StackTrace.fromString can include arbitrary messages, URLs and absolute paths.
// Only retain numbered Dart frames, async boundaries and symbolication metadata.
// A member name can end in `=` (a setter, `[]=`, `==`) or hold `/` (`/`, `~/`).
final _frame = RegExp(
  r'^#\d+[ \t]+[\w$.<>+\-*~&|^%!\[\],=/ ]+'
  r'\((?:package|dart):[\w./-]+(?::\d+){0,2}\)$',
);
// Obfuscated and split-debug-info builds: Dart 3.13 names `_kDartSnapshotText`, older versions the instructions.
final _nativeFrame = RegExp(
  r'^#\d+\s+abs (?:0x)?[a-fA-F0-9]+(?: virt (?:0x)?[a-fA-F0-9]+)?'
  r'(?: _kDart(?:(?:Isolate|Vm)SnapshotInstructions|SnapshotText)\+0x[a-fA-F0-9]+)?$',
);
final _metadata = RegExp(
  r"^(?:build_id: '[a-fA-F0-9]+'|isolate_(dso_base|instructions): (?:0x)?[a-fA-F0-9]+"
  r'(?:, vm_\1: (?:0x)?[a-fA-F0-9]+)?)$',
);

Iterable<String>? diagnosticFrames(StackTrace? stack, int limit) {
  if (stack == null) return null;
  return LineSplitter.split(stack.toString())
      .take(limit * 4)
      .map((line) => line.trim())
      .where((line) {
        if (line.isEmpty || line.length > 1024) return false;
        return line == '<asynchronous suspension>' ||
            _frame.hasMatch(line) ||
            _nativeFrame.hasMatch(line) ||
            _metadata.hasMatch(line);
      })
      .take(limit);
}
