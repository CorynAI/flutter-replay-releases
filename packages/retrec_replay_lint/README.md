# retrec_replay_lint

Static analysis rules for [`retrec_replay`](../retrec_replay) privacy masking (`RetrecHide`).

Built on the official Dart `analysis_server_plugin` API (Dart 3.10+), so diagnostics appear in your IDE and fail `dart analyze` / `flutter analyze` in CI without an extra CLI tool.

> **A clean lint report does not guarantee coverage.** Static analysis cannot follow compiled packages, dynamic widget builders, or runtime state. Hiding is **best effort** — **always verify** in your own app that private content stays hidden in the captures.

## Setup

Add `retrec_replay_lint` under `plugins:` in your project's `analysis_options.yaml`.

From pub (once published):

```yaml
plugins:
  retrec_replay_lint: ^0.1.0
```

Or from a local / git path:

```yaml
plugins:
  retrec_replay_lint:
    path: ../path/to/packages/retrec_replay_lint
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
// ignore: retrec_replay_lint/retrec_hide_around_copy_source
showDialog<void>(context: context, builder: (_) => const PublicConfirmDialog());
```

## Rules

All rules below only ship for patterns that leaked on real Android captures (or violate the Flutter paint contract detected at runtime). Rules only fire when `RetrecHide` is enabled (`hide` omitted, constant `true`, or a non-constant expression); `RetrecHide(hide: false, ...)` is never reported.

| Rule id | Severity | Reports | Blind spots |
|---|---|---|---|
| `retrec_hide_outside_hero` | `ERROR` | A `Hero` under an enabled `RetrecHide` whose `child` subtree has no enabled `RetrecHide`; or a `Hero` with a custom `flightShuttleBuilder` / `placeholderBuilder` that omits `RetrecHide` while its child or an ancestor is hidden. | Does not follow `Hero` widgets or builders defined in compiled packages, across libraries, or more than 3 helper/widget calls deep. Does not check whether the destination route in another file also puts `RetrecHide` inside its matching `Hero`. |
| `retrec_hide_in_removed_list_item` | `ERROR` | `AnimatedList`, `SliverAnimatedList`, or `AnimatedGrid` whose `itemBuilder` builds an enabled `RetrecHide`, where a `removeItem` call in the same library omits `RetrecHide` in its removed-item builder (and the list itself is not wrapped in `RetrecHide`). | Only correlates `itemBuilder` and `removeItem` within the same library (up to 3 calls deep). Builders returned from compiled packages or cross-library helpers are not inspected. |
| `retrec_hide_in_animated_switch` | `ERROR` (key+hide race) / `WARNING` (other) | An enabled `RetrecHide` inside `AnimatedSwitcher`, `AnimatedCrossFade`, `PageTransitionSwitcher`, or `Visibility` / `Offstage` with a non-constant flag, when no outer enabled `RetrecHide` wraps the outermost animated widget. Escalates to `ERROR` when `AnimatedSwitcher.child`'s `key` and inner `RetrecHide.hide` read the same variable. | Only checks within the same library up to 3 calls deep. Does not detect custom animation wrappers or hide/key coupling hidden behind helper functions or external packages. |
| `retrec_hide_around_copy_source` | `WARNING` | Calls under an enabled `RetrecHide` that hand a subtree to another route or the `Overlay` without its own `RetrecHide`: `showDialog`, `showGeneralDialog`, `showModalBottomSheet`, `showBottomSheet`, `showMenu`, `PopupMenuButton.itemBuilder`, `DropdownButton.items`, `Draggable.feedback`, `CupertinoContextMenu.child`, `OverlayEntry.builder`, `ReorderableListView` (`children` / `itemBuilder`). | Only inspects the same library up to 3 calls deep. May report public dialogs/sheets opened from inside a hidden section — verify and suppress with `// ignore: retrec_replay_lint/retrec_hide_around_copy_source`. Does not inspect custom wrapper functions that call `Overlay.of(context).insert(...)` in another library. |
| `retrec_hide_image_of_widget` | `WARNING` | `toImage` / `toImageSync` called on `RenderRepaintBoundary`, `OffsetLayer`, or `Scene` in a library that also builds an enabled `RetrecHide`. | Heuristic scoped to the same library. Does not report `toImage` in a library that has no `RetrecHide` even if it captures a hidden descendant from another file, and cannot prove whether the resulting `ui.Image` is later painted inside `RetrecHide`. |
| `retrec_hide_painted_directly` | `ERROR` | Calling `.paint(context, offset)` directly on a `RenderObject` inside `RenderObject.paint` instead of `context.paintChild(child, offset)` (which causes the SDK to stop UI captures with `FlutterHidePaintedDirectly`). | Does not follow indirect calls through non-`RenderObject` dynamic receivers or helpers outside `paint`. |

## Development

```bash
cd packages/retrec_replay_lint
dart analyze
dart test
```
