# coryn_replay_lint

Static analysis rules for [`coryn_replay`](../coryn_replay) privacy masking (`CorynHide`).

Built on the official Dart `analysis_server_plugin` API (Dart 3.10+), so diagnostics appear in your IDE and fail `dart analyze` / `flutter analyze` in CI without an extra CLI tool.

> **A clean lint report does not guarantee coverage.** Static analysis cannot follow compiled packages, dynamic widget builders, or runtime state. Hiding is **best effort** — **always verify** in your own app that private content stays hidden in the captures.

## Setup

Add `coryn_replay_lint` under `plugins:` in your project's `analysis_options.yaml`.

From pub (once published):

```yaml
plugins:
  coryn_replay_lint: ^0.1.0
```

Or from a local / git path:

```yaml
plugins:
  coryn_replay_lint:
    path: ../path/to/packages/coryn_replay_lint
```

No `dev_dependencies` entry is required for `analysis_server_plugin` plugins (the Dart analyzer resolves `plugins:` directly).

## Running in CI

Dart has no build-failing severity like Android's `FATAL` with `lintVital`. Instead, `dart analyze` and `flutter analyze` exit non-zero on any `error` or `warning` diagnostic:

```bash
flutter analyze
# or
dart analyze
```

Treat any non-zero exit as a CI failure so breaking a leak rule requires a deliberate ignore comment.

### Suppressing a verified finding

```dart
// ignore: coryn_replay_lint/coryn_hide_around_copy_source
showDialog<void>(context: context, builder: (_) => const PublicConfirmDialog());
```

## Rules

All rules below only ship for patterns that leaked on real Android captures (or violate the Flutter paint contract detected at runtime). Rules only fire when `CorynHide` is enabled (`hide` omitted, constant `true`, or a non-constant expression); `CorynHide(hide: false, ...)` is never reported.

| Rule id | Severity | Reports | Blind spots |
|---|---|---|---|
| `coryn_hide_outside_hero` | `ERROR` | A `Hero` under an enabled `CorynHide` whose `child` subtree has no enabled `CorynHide`; or a `Hero` with a custom `flightShuttleBuilder` / `placeholderBuilder` that omits `CorynHide` while its child or an ancestor is hidden. | Does not follow `Hero` widgets or builders defined in compiled packages, across libraries, or more than 3 helper/widget calls deep. Does not check whether the destination route in another file also puts `CorynHide` inside its matching `Hero`. |
| `coryn_hide_in_removed_list_item` | `ERROR` | `AnimatedList`, `SliverAnimatedList`, or `AnimatedGrid` whose `itemBuilder` builds an enabled `CorynHide`, where a `removeItem` call in the same library omits `CorynHide` in its removed-item builder (and the list itself is not wrapped in `CorynHide`). | Only correlates `itemBuilder` and `removeItem` within the same library (up to 3 calls deep). Builders returned from compiled packages or cross-library helpers are not inspected. |
| `coryn_hide_in_animated_switch` | `ERROR` (key+hide race) / `WARNING` (other) | An enabled `CorynHide` inside `AnimatedSwitcher`, `AnimatedCrossFade`, `PageTransitionSwitcher`, or `Visibility` / `Offstage` with a non-constant flag, when no outer enabled `CorynHide` wraps the outermost animated widget. Escalates to `ERROR` when `AnimatedSwitcher.child`'s `key` and inner `CorynHide.hide` read the same variable. | Only checks within the same library up to 3 calls deep. Does not detect custom animation wrappers or hide/key coupling hidden behind helper functions or external packages. |
| `coryn_hide_around_copy_source` | `WARNING` | Calls under an enabled `CorynHide` that hand a subtree to another route or the `Overlay` without its own `CorynHide`: `showDialog`, `showGeneralDialog`, `showModalBottomSheet`, `showBottomSheet`, `showMenu`, `PopupMenuButton.itemBuilder`, `DropdownButton.items`, `Draggable.feedback`, `CupertinoContextMenu.child`, `OverlayEntry.builder`, `ReorderableListView` (`children` / `itemBuilder`). | Only inspects the same library up to 3 calls deep. May report public dialogs/sheets opened from inside a hidden section — verify and suppress with `// ignore: coryn_replay_lint/coryn_hide_around_copy_source`. Does not inspect custom wrapper functions that call `Overlay.of(context).insert(...)` in another library. |
| `coryn_hide_image_of_widget` | `WARNING` | `toImage` / `toImageSync` called on `RenderRepaintBoundary`, `OffsetLayer`, or `Scene` in a library that also builds an enabled `CorynHide`. | Heuristic scoped to the same library. Does not report `toImage` in a library that has no `CorynHide` even if it captures a hidden descendant from another file, and cannot prove whether the resulting `ui.Image` is later painted inside `CorynHide`. |
| `coryn_hide_painted_directly` | `ERROR` | Calling `.paint(context, offset)` directly on a `RenderObject` inside `RenderObject.paint` instead of `context.paintChild(child, offset)` (which causes the SDK to stop UI captures with `FlutterHidePaintedDirectly`). | Does not follow indirect calls through non-`RenderObject` dynamic receivers or helpers outside `paint`. |

## Development

```bash
cd packages/coryn_replay_lint
dart analyze
dart test
```
