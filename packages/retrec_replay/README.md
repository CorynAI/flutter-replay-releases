# retrec_replay

Retrec Session Replay SDK for Flutter. Android records sessions through the native Retrec Android SDK. On iOS, web and
desktop nothing is recorded: every call returns at once, `RetrecRoot` only adds a repaint boundary, the other widgets
only render their child, and a `RetrecNavigatorObserver` still calls your naming, argument and configuration callbacks.

Network integrations: [`retrec_replay_http`](../retrec_replay_http) for `package:http` and
[`retrec_replay_dio`](../retrec_replay_dio) for Dio.

## Quick start

Install it from the [releases repository](https://github.com/CorynAI/flutter-replay-releases) at a release tag:

```yaml
dependencies:
  retrec_replay:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/retrec_replay
      ref: v1.0.3
```

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // After other error reporters (Crashlytics, Sentry): init chains the error handlers set before it.
  await Retrec.init('YOUR_RETREC_API_KEY');
  await Retrec.startRecording(
    // UI capturing is disabled by default: hide private content with RetrecHide first, then enable it.
    configuration: const RetrecRecordingConfiguration(uiCapturingEnabled: true),
    onRecordingStarted: (sessionId) => analytics.setSessionId(sessionId),
  );
  runApp(const RetrecRoot(child: MyApp()));
}
```

Use one `RetrecRoot` around the app. A nested root leaves the outer capture intact. Separate sibling roots
do not combine their screens, and removing the active sibling does not switch capture back to an earlier one.
When UI recording is enabled, [texture-backed Android views](#recording-android-platform-views) such as WebViews
can appear in replays. Wrap each private view in `RetrecHide` before it first appears.

The plugin's Android code and the Retrec Android SDK come from the Retrec Maven repository, which the app declares
where it declares its other repositories. In a Flutter app that is `android/build.gradle.kts`:

```kotlin
// android/build.gradle.kts
allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://nexus.retrec.io/repository/android-public") }
    }
}
```

A host app that declares repositories in `settings.gradle.kts` (`dependencyResolutionManagement`, for example with
add-to-app) adds the same `maven { ... }` line there; the plugin declares no repositories of its own.

The packages need Flutter 3.47.0 or later (Dart 3.13). `retrec_replay` depends on `material_ui` and `cupertino_ui`:
hiding and UX detection recognize their widgets as well as those of the Material and Cupertino libraries bundled with
Flutter, so screens can use either or both. `minSdk` must be 26 or higher and `compileSdk` 36 or higher
(Flutter's default). This release requires Retrec Android SDK 1.0.3: its plugin pins that version, and all native Retrec modules must resolve to it.

Retrec supports Android release builds with Flutter's `--obfuscate` and `--split-debug-info` and with R8, using the
bundled consumer rules; recorded diagnostic type names and Dart stack traces may be obfuscated, so keep the matching
symbol files and, if needed, an obfuscation name map.

Initialise on every app start with `Retrec.init` before `runApp`, whatever the user's consent: init does not start a
replay session (it can still store SDK diagnostics and upload data stored by earlier launches). To also cover crashes
before the Flutter engine starts, initialise natively in `Application.onCreate` with
`RetrecFlutter.init(application, apiKey)`, or `RetrecFlutter.init(application, apiKey, networkBaseUrl)` for a self-hosted
deployment (the Android SDK's `Retrec.init` throws in a Flutter app). If your app calls `RetrecFlutter.init` from Kotlin,
add this dependency to the app module, at the version the plugin pins (`retrecAndroidSdkVersion` in the plugin's
`android/build.gradle.kts`): `implementation("io.retrec.replay.internal:flutter:<that version>")`. The first init of the
process fixes the native API key and settings; `RetrecFlutter.init` takes the native defaults for all but the URL. A
later Dart `Retrec.init` does not change them, but still does what it does for its engine: it hands native the engine's
current Activity. In each attached engine's root isolate, the first Dart `Retrec.init` installs the error hooks, before
its native init; later calls leave them as they are (non-root isolates install none). No native overload takes
`isUploadOnMeteredNetworkAllowed`, `isPreEraseEnabled` or the Log Viewer indicator settings: an app that needs any of
them initialises from Dart only. Initialisation and recording are separate on purpose, so gate `Retrec.startRecording`
(with a `delayReason` such as `'Waiting for user consent'`) on consent, never `init`. Init must come first, before any
call that needs native initialisation (listed below) and before any screen (`RetrecNavigatorObserver`, `RetrecScreen`):
`Retrec.init` in Dart or `RetrecFlutter.init` in `Application.onCreate` satisfies the native prerequisite; a Dart
`Retrec.init` adds, per engine, what is described above. As in the Android SDK, a call that needs native initialisation
(start, stop, screens, events, API requests, toasts, user ID, erase) made before init, or one the Android SDK rejects
with an exception (an invalid argument, for example), crashes the app; `debugStats` and `init` itself need no earlier
initialisation, and state providers (`Retrec.provideState`, `RetrecStateScope`) only register in Dart until a recording
starts. The plugin must stay registered with an engine for as long as the engine runs. Keep one `RetrecNavigatorObserver`
per Navigator for the Navigator's lifetime (a field, not created in `build`), and call its `dispose()` when a nested
Navigator goes away while the app keeps running.

Touch recording defaults to `false`. Enable it in `Retrec.startRecording` configuration, then disable it on PIN screens
with `enableTouchRecording: false`. Android records touches only while it allows UI captures: they also need
`uiCapturingEnabled: true` and the backend allowing UI captures, and a registered screen with
`enableUiCapturesRecording: false` turns touches off too. A covered route without UI captures that is still drawn (a
back gesture, see "Screen recording permissions") stops touches once the Android SDK has applied its block. `RetrecHide` does not
affect touches.

`Retrec.init` records uncaught Dart errors by chaining `FlutterError.onError` and `PlatformDispatcher.instance.onError`,
so call it after other error reporters (Crashlytics, Sentry) set theirs. The previous `PlatformDispatcher` handler is
then called in the zone in which `Retrec.init` ran: call `Retrec.init` in the zone where that reporter set its handler, or
have the handler bound to its zone (`Zone.current.bindBinaryCallback`) when it is set.

### UI capturing, user ID and retention

`RetrecRecordingConfiguration.uiCapturingEnabled` turns UI captures (visuals) on. It defaults to `false`, and the
backend can only lower it. Hide private content with `RetrecHide` before enabling it. No screen text is recorded.

`Retrec.setUserId(accountId)` records your user's ID in the session, so that the sessions in which a person was signed in
can be found and erased on request. Use an internal account ID, never an email, phone number or name. The ID identifies
sessions, not data inside a session: a request to erase a user's data removes every whole session in which that ID was
set. The ID is recorded as a State when it is set or changed, and an ID set before recording starts is carried by the
session's first recording; it does not count toward the recording size limit. A call
that could give one recording (15 seconds) more than 10 IDs (sign-outs not counted), or an ID longer than 1,024
characters, is refused: recording stops, and the session is deleted from the device and uploads nothing more but a
request that was already being sent (what it uploaded before stays). When 100 sessions already wait for that deletion,
or the session cannot be stored as one waiting for it, everything the SDK stored on the device is erased instead, as
`Retrec.eraseAllData` does.

Call it from the root isolate after init (`Retrec.init`, or `RetrecFlutter.init` in `Application.onCreate`). Before
presenting any information of a new user, `await Retrec.setUserId(id)` and show that user only after the future has
completed. At sign-out, `await Retrec.setUserId(null)` before showing the signed-out state. Normally the future
completes when native takes the ID or refuses the call. If the plugin cannot attach or its channel fails, the
future still completes without confirming that native received the ID. Data shown before the call completes
is already being recorded. If the session ends or the process dies first, or a recording holding that
data is rolled over and uploaded and the ID is never set, that data sits in a session without the ID, which a request to
erase that user's data cannot find. The SDK does not enforce this order: awaiting creates no capture boundary, and
nothing is held back, dropped or re-attributed around the call. Keeping the order is the app's part, and awaiting is how
it keeps it.

`Retrec.eraseAllData()` cancels recording for the rest of the process and deletes the SDK's local data. It completes with
`true` once an erase-pending flag is written, before the data is deleted: from then on no new upload of data recorded so
far starts (one already in flight can still reach the server), and a deletion that does not finish in this process is
tried again at the next start, before any upload. `false` means the erasure could not be scheduled.

Sessions that were not uploaded are deleted from the device after the retention period (`ttl` from the backend, 7 days
by default).

Only the root (UI) isolate records. In other isolates (`compute`, `Isolate.run`) every Retrec call is a no-op,
`Retrec.isRecording` is `false`, and `RetrecHttpClient` / `RetrecDioInterceptor` pass requests through unrecorded.

## API

| Android (`Retrec.kt`) | Flutter |
|---|---|
| `Retrec.init(application, apiKey, configuration)` | `Retrec.init(apiKey, configuration: RetrecConfiguration(...))` |
| `Retrec.startRecording(delayReason, configuration)` + `RetrecRecordingListener` | `Retrec.startRecording(delayReason:, configuration:, onRecordingStarted:)` |
| `Retrec.stopRecording(reason)` | `Retrec.stopRecording(reason)`; final for the process: recording cannot start again until the next app start |
| `registerScreen` / `registerManualScopeScreen` (arguments `Bundle`) | `RetrecNavigatorObserver`, `RetrecScreen(name:, isDialog:, arguments:)`, `Retrec.registerScreen(name, isDialog:, arguments:)`; arguments are a `RetrecScreenArguments` bundle, copied at registration |
| `provide` / `provideManualScopeStateProvider` | `RetrecStateScope`, `Retrec.provideState(id, provider)` / `removeState(id, provider:)` |
| — | `Retrec.removeState(id, provider: p)` removes only while `p` is registered |
| — (recording state) | `Retrec.isRecording`, `Retrec.sessionId` |
| `RetrecStateProvider` / `RetrecState` | `RetrecStateProvider` / `RetrecState` (+ `RetrecJsonState`, `RetrecValueListenableStateProvider`) |
| `addEvent(eventId, state, timePassedMs)` | `Retrec.addEvent(id, state:, timePassed:)` |
| `addApiRequest(...)`, OkHttp interceptor | `Retrec.addApiRequest(RetrecApiRequest(...))`, `RetrecHttpClient`, `RetrecDioInterceptor` |
| `hideFromUiCapture(view)`, `Modifier.retrecHideFromUiCapture()` | `RetrecHide(child:, padding:)` |
| `setUserId(userId)` | `await Retrec.setUserId(userId)` |
| `eraseAllData(listener)` | `await Retrec.eraseAllData()` (the listener's `isScheduled`) |
| `RetrecRecordingConfiguration.Builder().setUiCapturingEnabled(...)` | `RetrecRecordingConfiguration(uiCapturingEnabled: ...)` |
| `acceptToast(...)` | `Retrec.showToast(text)` |
| — (native crashes) | `Retrec.init` also records uncaught Dart errors, without their messages |

The SDK never records the message of an error, because it can contain user data. The Android SDK leaves it out too.
Recorded errors hold the type, the library and the stack.

The SDK filters stack lines to retain Dart package and SDK frames, async boundaries
and recognized symbolication records. Keep private data out of identifiers such as library labels and source
names. App error handlers still receive the original error and stack.

### Ignore UX issues

Use `ignoredUxIssues` to skip selected findings or `RetrecRecordingUxIssue.all` to skip all 15 types.
It defaults to empty. The first call to start recording in the process supplies the settings.

```dart
await Retrec.startRecording(
  configuration: const RetrecRecordingConfiguration(
    ignoredUxIssues: [RetrecRecordingUxIssue.apiError],
  ),
);

final screen = Retrec.registerScreen(
  'Editor',
  isDialog: false,
  ignoredUxIssues: const [
    RetrecRecordingUxIssue.deadTap,
    RetrecRecordingUxIssue.longSpinner,
    RetrecRecordingUxIssue.backPressThrash,
  ],
);
// Call screen.unregister() when the editor closes.
```

`RetrecScreen` and the navigator observer's `RetrecScreenRecordingConfiguration` take the same option.
Screens use the same `RetrecRecordingUxIssue` values and can ignore any of the 15 types. The list defaults to
empty. To ignore every finding while the editor is in front, pass `ignoredUxIssues: RetrecRecordingUxIssue.all`. A dialog uses its own
list until the page underneath returns to the front.

**Ignores combine with OR.** If the recording or the applicable screen, request or widget ignores a type,
the SDK skips the UX report. In this example, a request marked `retrecIgnoreApiError(false)` still cannot
produce an `ApiError`, and an unmarked button on the editor cannot produce a `DeadTap`.
Requests, touches, custom events, UI capture permissions and hiding are unchanged.

`LongSpinner` counts only an indeterminate `ProgressIndicator` (`value` is `null`) or an animating
`CupertinoActivityIndicator`, from `material_ui` and `cupertino_ui` or from Flutter's bundled libraries. A determinate
indicator shows progress and is not reported.
The spinner check visits at most 1,024 widget-tree elements per sample, so a spinner after a long list in the tree, such
as one shown over the list in a `Stack`, can be missed. `StateLostOnRotation` shares this limit: in a form
with many text fields, only the first ones are checked.

### Ignore an expected API failure

Set the Boolean `ignoreApiErrorEvent: true` on a `RetrecApiRequest` when reporting a request manually. The
response code and transport error stay in the replay. The SDK skips only the `ApiError` UX event for that
request. Without the flag, a failed response such as a real 404 still counts as an `ApiError`, even when
`error` is `null`.

```dart
Retrec.addApiRequest(const RetrecApiRequest(
  endpoint: 'https://api.example.com/optional-profile',
  method: 'GET',
  durationMs: 120,
  responseCode: 404,
  ignoreApiErrorEvent: true,
));
```

With the [HTTP](../retrec_replay_http) and [Dio](../retrec_replay_dio) integrations, use
`retrecIgnoreApiError()` on a request, or the client's `ignoreApiError` predicate callback, to ignore all
its failures. These markers and predicates are resolved per request and written into the report's
`ignoreApiErrorEvent` field. To ignore only an expected status, return a marked report from the client's
`transform` callback.

```dart
transform: (report) => report.endpoint == 'https://api.example.com/optional-profile' &&
        report.responseCode == 404
    ? report.withIgnoreApiErrorEvent()
    : report,
```

The flag is local to the SDK and leaves the HTTP exchange,
`ExcessiveApiCalls` and recording privacy settings unchanged.

### Hiding content

```dart
RetrecHide(padding: EdgeInsets.all(4), child: Text(cardNumber))
```

Captures rebuild the last frame with every hidden subtree replaced by a black box *before* blur, magnifiers, image
filters, shaders or opacity apply, so no effect can reveal or move hidden pixels; everything the subtree paints is
removed, including overflow. Hiding is explicit: wrap every input or other widget the client wants hidden in
`RetrecHide`, including password fields. An unwrapped password field is captured as drawn, including a briefly revealed
typed character and "show password" contents. Video, camera and map textures are captured unless hidden by `RetrecHide`;
live textures keep captures running even when Flutter widgets do not repaint. Texture pixels are sampled during
rasterization and can be newer than the surrounding Flutter frame. Hide the whole texture widget to exclude it.
The same rule applies to [Android platform views](#recording-android-platform-views) drawn as textures.

Enable `RetrecHide` before or in the build that first paints private content. The change takes effect
when it reaches `RenderRetrecHide`. Flutter discards a pending capture if the privacy policy changes
and requests a fresh frame. It cannot recall frames already submitted while the content was public
(for example when `hide` is switched on from a post-frame callback after a frame has already been submitted).

#### Hiding is best effort

Hiding is a best-effort protection. Many Flutter rendering and lifecycle edge cases are handled, including:

- route transitions (`MaterialPageRoute`, `CupertinoPageRoute`, `PageRouteBuilder`, `ZoomPageTransitionsBuilder`, predictive back, `Navigator.pushReplacement`), including reversed and interrupted transitions;
- scaling, rotation, clips, blur, shaders, image filters and opacity above or below `RetrecHide`;
- scrolling, keyboard resize and layout changes;
- `OverlayPortal` popups (tooltips, `MenuAnchor`, `DropdownMenu`, `Autocomplete`) and `CompositedTransformFollower` links;
- Material ink (`Ink` decorations, splashes and highlights) inside hidden subtrees, from `material_ui` or Flutter's
  bundled library;
- Flutter's own text selection handles, toolbar and magnifier for hidden text;
- `SnapshotWidget` image caches during transitions;
- app lifecycle pauses, another Activity appearing on top, and `Retrec.startRecording` started mid-transition;
- rapid `hide` toggles while a frame readback is in flight;
- texture-backed Android views (such as `WebViewWidget`) wrapped in `RetrecHide`.

The known limitations are documented below and in the `RetrecHide` API docs. Apps differ in their widgets, packages,
animations and devices, and no SDK can prove every combination safe, so **you are responsible for testing hiding in your
own app**: record the screens that show sensitive content, including their transitions, and review the captures before
you release.

If you find sensitive content in a capture, remove the affected sessions in the Dashboard or through the API, stop
recording with the Dashboard's remote configuration until the cause is fixed, and report the case at
[github.com/CorynAI/coryn-issues](https://github.com/CorynAI/coryn-issues).

A custom render object must paint `RetrecHide` with `PaintingContext.paintChild`, as Flutter requires. If it calls the
hide's `paint` itself, the hidden content lands in its own picture, where no mask reaches it. **To protect your users'
private content from leaking into a replay, the SDK then stops UI captures instead of recording frames it cannot mask.**
They stay stopped while such a hide stays mounted and hidden, also after the render object switches to `paintChild`,
because its old picture can still hold a copy, and after hiding is switched off until the render object paints the hide
itself once more. Other recording continues. The SDK reports the misuse once (debug builds also show it through
`FlutterError.reportError`). The Android SDK records it as the integration error `FlutterHidePaintedDirectly`.

What a hidden subtree shows in the Overlay through an `OverlayPortal` (tooltips, `MenuAnchor` and `DropdownMenu` menus,
`Autocomplete` options) is masked too, at the Overlay's nearest repaint boundary: usually the whole screen is black
while it is shown. A `CompositedTransformFollower` linked to a hidden `CompositedTransformTarget` is omitted
even when the target is offstage and the follower can paint independently. This also applies to further
followers linked through that subtree. While any hide is active, the rotation detector skips editors in
followers because it cannot always determine which offstage target owns them.

Under memory pressure the SDK drops the comparison image and any pending capture, then retries a fresh frame
after a cooldown. Three consecutive native frame rejections also trigger a cooldown because Android
uses the same reply for a failed bitmap allocation. The retry delay grows from 2 to 30 seconds. For diagnostics,
`Retrec.captureStats.outOfMemoryErrors` counts allocation errors caught by the Dart capture pipeline.

`RetrecHide` puts transparent `Material`s inside itself, so ink of Material widgets below it (`Ink`, `InkWell` splashes
and highlights) is painted inside the hidden area and masked with it. Ink uses the nearest `Material` of its own
library, and `material_ui` and the Material library bundled with Flutter have distinct types, so `RetrecHide` always
inserts one of each, and a `GlobalKey` move of `RetrecHide` keeps the state of its child. Each takes the colour of the
enclosing `Material` of its library when `RetrecHide` builds or that library's theme changes, and popups opened from
inside keep the text style they opened with. On iOS, web and desktop `RetrecHide` returns its child unchanged, so keep
a `Material` above it for the widgets below that need one.

Flutter's own selection handles, toolbar and magnifier of hidden text are left out of captures or masked (the magnifier
masks its Overlay, usually the whole screen), for text fields and selection areas of `material_ui` and `cupertino_ui` as
well as of Flutter's bundled libraries. A text field or selection area once captured hidden stays treated that
way for as long as it is mounted, also after `hide` is switched off; after an enabled hide is removed or disabled, so
is every text field and selection area on screen at the next capture.

Content that another widget paints again elsewhere, or shows in a route or the Overlay, is not hidden by a `RetrecHide`
around the original: put `RetrecHide` inside a `Hero` in every route that shows it (and inside any custom
`flightShuttleBuilder` or `placeholderBuilder`), inside the removed-item builder of `AnimatedList`,
`SliverAnimatedList` and `AnimatedGrid` (or around the whole list), inside each row of a reorderable list and inside
`CupertinoContextMenu.child`, around the content you pass to dialogs, sheets, menus and `Draggable.feedback`, and in
overlay entries and custom painters that show the same data. For shared content (`Hero`), put `RetrecHide` inside the
`Hero` in every route that shows it: a flight shows the destination Hero's child by default (on a pop, the revealed
route's), and a custom `flightShuttleBuilder` or `placeholderBuilder` must wrap what it returns too. Decide a changing
`hide` inside the Hero's child (for example with a `ValueListenableBuilder`) so the flying copy, built as the flight
starts, follows it, and enable it no later than the build that first paints private content. Tie that setting to the
content, as for `AnimatedSwitcher` below: share one setting between both Heroes only while they show the same data,
since the flight shows one route's child while a setting turned off for the other route's content would unmask it.
The search field in the view that a `SearchAnchor` inside a `RetrecHide` opens is hidden with it, but its suggestions
need their own.

A `Hero` below a hidden `RetrecHide` is covered too, but its whole Navigator is black while it flies. That includes the
Heroes that `FloatingActionButton`, `SnackBar`, `MaterialBanner`, `CupertinoNavigationBar` and
`CupertinoSliverNavigationBar` build themselves. To record such a transition, put `RetrecHide` inside the Hero, or around
the button's label or the bar's title, with none around it, or turn the flight off (`heroTag: null`,
`transitionBetweenRoutes: false`).

#### Animated visibility

**Content whose visibility is animated must be hidden through a parent that stays mounted, visible and in place for the
whole animation.** Put `RetrecHide` on a visibility-stable parent outside widgets that animate a child in or out:
`AnimatedSwitcher`, `AnimatedCrossFade`, `PageTransitionSwitcher` (`animations` package), `Visibility`/`Offstage`
toggles, and `AnimatedOpacity` to `0` followed by removal. For `AnimatedList`, `SliverAnimatedList` and `AnimatedGrid`
removals, either wrap the whole list in `RetrecHide` or also wrap the widget returned by the `removeItem` builder.

This rule is **not** about scrolling, keyboard resize or layout changes, nor about content that stays mounted while it
moves, scales, rotates or exits as part of a route transition: `RetrecHide` follows those in place.

An `AnimatedSwitcher` never builds its outgoing child again, so a `hide` changed in the same build as the child's key
does not reach the outgoing `RetrecHide`. From private to public that keeps the old content masked while it fades out.
From public to private the old child stays unmasked, also if private content appears in it during the fade. Tie `hide`
to the content it covers: keep it `true` for content that is always private, and let content that can become private
while shown listen to a setting of its own inside the switched child. Do not share one setting between the outgoing and
the incoming child: turning it off for the new content would also unmask the old private content during its fade.

Hide yourself, too, what app code places elsewhere from
hidden text: a custom `contextMenuBuilder` or magnifier, a reassigned `TextMagnifier.adaptiveMagnifierConfiguration`,
ink sent to a `Material` obtained outside `RetrecHide`, a selection registrar passed in from outside, and a selection
moved out of `RetrecHide` with a `GlobalKey` before a capture saw it hidden. The `RetrecHide` API doc has the details.

Touches are configured only per screen and require `enableTouchRecording: true` and UI captures when starting the
session. `RetrecHide` only masks captured pixels (no screen text is recorded anywhere). For a PIN pad, disable touches
for the entire screen with `RetrecScreen(enableTouchRecording: false, ...)` or the matching `Retrec.registerScreen` flag.

Snapshots (`SnapshotWidget`, used by several page transitions while they run) can draw a cached image that
still holds content hidden or removed since, so a snapshot is recorded black unless its controller does not allow
snapshotting and its child is seen painting live (a `RepaintBoundary` in the child whose layer is attached). This
includes the default Android transition: a page change is black in replays while it runs (about 450 ms). To record a page that opens, turn snapshotting off in the theme:

```dart
ThemeData(
  pageTransitionsTheme: const PageTransitionsTheme(
    builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(allowSnapshotting: false),
      // A platform without an entry gets the zoom transition.
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    },
  ),
)
```

`ZoomPageTransitionsBuilder` and `FadeForwardsPageTransitionsBuilder` have the same parameter. A route created with
`allowSnapshotting: false` covers only its own page: the other page of the transition is still black. Going back
stays black from about 150 ms on, when the closing page has faded out. Transitions then paint the live pages in each
frame, which costs more.

#### Recording Android platform views

With UI recording enabled, the SDK captures the Flutter scene under `RetrecRoot`. That scene can include
pixels produced by Android. For example, an unwrapped `WebViewWidget` or map can appear in replays when
Flutter draws it as a texture. Session and screen permissions still apply.

**Wrap the entire private view in Flutter.** The recorder sees a single image. It cannot apply Android
view masks or detect individual HTML fields, passwords or payment details.

```dart
RetrecHide(child: WebViewWidget(controller: privateController))
```

A WebView can redirect or update without a Flutter build. If it can ever show private content, keep it
hidden from the first build. Waiting for a page-load or navigation callback can be too late. For a screen
with sensitive taps, disable touch recording on that screen too.

The [default Android WebView setting](https://pub.dev/documentation/webview_flutter_android/latest/webview_flutter_android/AndroidWebViewWidgetCreationParams/displayWithHybridComposition.html)
requests texture rendering. Flutter can fall back to [hybrid composition](https://docs.flutter.dev/platform-integration/android/platform-views),
where Android draws the view separately. Those views and any platform views whose texture the SDK cannot
identify stay black. Separate Android windows are absent from the capture, whether or not the view is hidden: the
dialogs of a WebView's `<select>`, date field and JavaScript alert, its text menu, and the dialog of a native `Spinner`.

A dialog that your app shows in Flutter for a WebView, for example from `setOnJavaScriptAlertDialog`, is ordinary Flutter
content. `RetrecHide` around the WebView does not cover it: wrap the content of the dialog too.

An unhidden live WebView keeps capture running at the configured rate even when Flutter is idle. The SDK
still reads the pixels to check whether the frame changed.

#### Lint checks

[`retrec_replay_lint`](../retrec_replay_lint) is a Dart analyzer plugin (`analysis_server_plugin`, Dart 3.10+) that flags
the `RetrecHide` patterns above at analysis time.

Enable it in your project's `analysis_options.yaml`:

```yaml
plugins:
  retrec_replay_lint:
    path: ../path/to/packages/retrec_replay_lint
```

Dart has no build-failing severity like Android's `FATAL` with `lintVital`; `dart analyze` and `flutter analyze` exit
non-zero on any `error` or `warning` diagnostic, so failing the build means running `flutter analyze` (or
`dart analyze`) in CI and failing on a non-zero exit code. Suppress a verified false positive with
`// ignore: retrec_replay_lint/<rule_id>`.

| Rule id | Severity | Reports | Blind spots |
|---|---|---|---|
| `retrec_hide_outside_hero` | `ERROR` | A `Hero` under an enabled `RetrecHide` whose `child` omits `RetrecHide`, or a `Hero` with a `flightShuttleBuilder` / `placeholderBuilder` that omits `RetrecHide` while its child or an ancestor is hidden. | Only follows helpers and widgets in the same library up to 3 calls deep; stops at compiled packages; does not check the matching `Hero` in another route file. |
| `retrec_hide_in_removed_list_item` | `ERROR` | `AnimatedList`, `SliverAnimatedList` or `AnimatedGrid` whose `itemBuilder` builds an enabled `RetrecHide` while a `removeItem` call in the same library omits `RetrecHide` (and the list itself is not wrapped in `RetrecHide`). | Same-library correlation only (up to 3 calls deep); stops at compiled packages and cross-library builders. |
| `retrec_hide_in_animated_switch` | `ERROR` (key+hide race) / `WARNING` (other) | An enabled `RetrecHide` inside `AnimatedSwitcher`, `AnimatedCrossFade`, `PageTransitionSwitcher`, or `Visibility` / `Offstage` with a non-constant flag, with no outer enabled `RetrecHide`. Reports `ERROR` when `AnimatedSwitcher.child`'s `key` and inner `RetrecHide.hide` read the same variable. | Same-library up to 3 calls deep; does not follow custom animation wrappers or external packages. |
| `retrec_hide_around_copy_source` | `WARNING` | Content passed under an enabled `RetrecHide` without its own `RetrecHide` to `showDialog`, `showGeneralDialog`, `showModalBottomSheet`, `showBottomSheet`, `showMenu`, `PopupMenuButton.itemBuilder`, `DropdownButton.items`, `Draggable.feedback`, `CupertinoContextMenu.child`, `OverlayEntry.builder`, or `ReorderableListView`. | Same-library up to 3 calls deep; may flag public dialogs opened from hidden widgets (suppress with `// ignore: retrec_replay_lint/retrec_hide_around_copy_source` after verifying); does not follow custom overlay helpers in other libraries. |
| `retrec_hide_image_of_widget` | `WARNING` | `toImage` / `toImageSync` called on `RenderRepaintBoundary`, `OffsetLayer` or `Scene` in a library that also builds an enabled `RetrecHide`. | Same-library heuristic; misses `toImage` called in a library without `RetrecHide`, and cannot prove whether the image is drawn inside `RetrecHide`. |
| `retrec_hide_painted_directly` | `ERROR` | Direct `child.paint(context, offset)` on a `RenderObject` inside `RenderObject.paint` instead of `context.paintChild(child, offset)`. | Does not follow dynamic receivers or helper methods outside `paint`. |

**A clean lint report does not guarantee coverage.** Always verify captures in your own app.

### States

```dart
final class CartState implements RetrecState {
  const CartState(this.items);
  final List<String> items;
  @override
  Object? toJson() => {'items': items};
  @override
  bool operator ==(Object other) => other is CartState && listEquals(other.items, items);
  @override
  int get hashCode => Object.hashAll(items);
}

Retrec.provideState('cart', RetrecCallbackStateProvider(() => CartState(List<String>.unmodifiable(cart.items))));
```

The provider copies the list: a state holding the cart's own list would change with it, so the previous state would
always equal the current one and no change would be sent.

States must be immutable and `==` must agree with `toJson`. While a session records, `getState` runs on the UI isolate
every 100 ms while the app is visible and every second in the background (a provider whose reads fail waits for its
backoff), also when no frame is drawn. A state that is `identical` or `==` to the last one read is ignored; another
becomes the value to send for its id. At most one batch is in flight: while it waits for native, a newer value replaces
the one still waiting for the same id, so intermediate states can be skipped. A value is encoded when its batch is
written and is not sent when its JSON equals what native last acknowledged. After native rejects a batch, each of its
ids that still has a provider is read again at its next due read (a provider in backoff waits) and its current value is
sent. A state class without `==` still works (unchanged JSON is not sent again), but a provider that returns a new
instance on every read has it encoded for every batch. `getState`, `toJson` and `==` must only read: never register or
remove providers from them.


### Screen names

Screen names are recorded with the session, so keep private data out of them. By default `RetrecNavigatorObserver`
names a `PageRoute` or `PopupRoute` after its `RouteSettings.name` (`RetrecNavigatorObserver.defaultScreenName`). A
deep link reaches a `Navigator` app without `routerConfig` as a route named by the link's path, query and fragment,
such as `/reset-password?token=...#...`. Apps also push links as route names themselves. The default name therefore
ends before the first `?` or `#`, and that route is recorded as `/reset-password`. A name that is only a query or
fragment is recorded as `/`, so the route stays a screen and its recording configuration applies. Absolute and
scheme-relative names also lose their user information. `https://user:password@example.com/reset` is recorded as
`https://example.com/reset`, and `//user@example.com/reset` as `//example.com/reset`. Nothing is decoded. The rest
of the name keeps its exact text, path included, so `/home`, `/users/42` and `Confirm` are recorded unchanged. A
question mark or `#` in an ordinary name also ends the default name, so `Delete item?` is recorded as `Delete item`.

The default keeps the whole path, private segments included. If a path holds an email address, a token, an account
number or another identifier (`/users/jane@example.com`, `/invite/K7Q2...`), give the observer a `screenName` that
returns one fixed name per kind of route. The SDK records a name from `screenName` exactly as given, so keep private
data out of it too.

```dart
String? screenName(Route<dynamic> route) {
  final name = RetrecNavigatorObserver.defaultScreenName(route);
  return name != null && name.startsWith('/invite/') ? '/invite/:code' : name;
}

final observer = RetrecNavigatorObserver(screenName: screenName);
```

Names passed to `RetrecScreen` and `Retrec.registerScreen` are recorded as given too.

The SDK leaves every route and the app's navigation as they are. `screenRecordingConfiguration`, `screenArguments`
and your routing receive the full link in `RouteSettings.name`. A check such as
`route.settings.name == '/reset-password'` is therefore `false` for `/reset-password?token=...`, and the deep-linked
page would stay unrestricted. Compare the recorded name to restrict that page. The example below turns off UI
captures and touches on the reset page and leaves its navigation unchanged.

```dart
RetrecNavigatorObserver(
  screenRecordingConfiguration: (route) {
    final isPrivate = RetrecNavigatorObserver.defaultScreenName(route) == '/reset-password';
    return RetrecScreenRecordingConfiguration(enableUiCapturesRecording: !isPrivate, enableTouchRecording: !isPrivate);
  },
)
```

With your own `screenName`, compare its result, such as `screenName(route) == '/invite/:code'`. Route arguments are
recorded only when `screenArguments` returns them.

### Screen recording permissions

Touch recording defaults to false. Opt in with
`RetrecRecordingConfiguration(uiCapturingEnabled: true, enableTouchRecording: true)`: touches need
`uiCapturingEnabled: true`. `RetrecScreen` and `Retrec.registerScreen` accept `enableTouchRecording` and
`enableUiCapturesRecording` (both default true). Each feature requires both the session and every active screen to allow
it, and touches also need UI captures: `enableUiCapturesRecording: false` turns touches off too. For Navigator routes
use `RetrecNavigatorObserver.screenRecordingConfiguration`. It is read for every route, also one without a screen name
such as a `MaterialPageRoute` or dialog without `RouteSettings.name` (see [Screen names](#screen-names) for deep
links), so return the default configuration for a route your callback does not know. An unnamed route whose
configuration turns off UI captures or touches is recorded as the screen `Unknown`; any other unnamed route is no
screen. Flags stop applying when the screen unregisters (its UI capture block once native has answered every call for
it): a `RetrecScreen` restricts for as long as it is mounted (touches from when Android accepted it, see below), also
while a route above covers it. An observer route restricts while it is visible: below a translucent page, below a page
still animating in, and while it animates out after a pop. While it is covered or gone, its
`enableUiCapturesRecording: false` still blocks UI captures in every frame in which it is drawn (a back gesture, an
interrupted transition, a route removed above it, a removed route still shown while the next one animates in), also when
no screen is registered at all; for a stock modal route that is while the Overlay paints its page, and a route with
other overlay entries counts as drawn while any of them is mounted. UI captures stop from that frame; Dart also tells
the Android SDK, which, once it has applied the block, stops touch recording as for a registered screen with
`enableUiCapturesRecording: false`, records the UI captures as disabled by a screen, and starts capturing again at the
next eligible frame after the block, under the normal pacing. The route's own touch flag applies only while it is registered (the cases
above), and content it shows outside its own route (an outer Overlay, a Hero, a dialog it opened) is not covered by it.
A nested Navigator's observer is not told that an outer route covers it, so its restrictions stay until it changes.
Visual hiding has no touch option; disable touch recording on the whole PIN screen. UI captures remain subject to the
session's `uiCapturingEnabled` and backend permissions.

### Pause UI captures

`Retrec.pauseUiCaptures()` stops UI captures, touch recording and the UI sampling of UX issue detection until
`Retrec.continueUiCaptures()`. Prefer `RetrecHide` or a screen permission; use the pause only when the app's own flow
has to stop and continue captures by hand. Flutter UI captures stop before the call returns. Await its future before
showing the sensitive content: touches and native screens stop when it completes. Call `Retrec.init` first. A pause
belongs to its engine: captures continue once neither this engine, another one nor the host app pauses them. Continue
only after the content left the screen, exit animation included.

```dart
await Retrec.pauseUiCaptures();
await showSensitiveFlow();
await Retrec.continueUiCaptures();
```

### Observer callback errors

If a `RetrecNavigatorObserver` callback throws, the error goes to the app's error handling (`FlutterError.onError`) and
the navigation continues, and that callback is not asked again for that route. A throwing `screenName` or
`screenRecordingConfiguration` of an observer with a `screenRecordingConfiguration` callback makes that route block
UI captures whenever it is drawn, also when it is shown again later. A throwing `screenName` records no screen for the
route, and a throwing `screenRecordingConfiguration` registers it with both flags `false`. A throwing
`screenArguments` restricts nothing, and the screen is registered without arguments and keeps its configuration.

A screen with `enableUiCapturesRecording: false` blocks UI captures in Dart as soon as it is registered, and after it
unregisters until native has answered every call for it. Android blocks touch recording once it has accepted a screen
with either flag `false`; a screen with both flags `true` (the default) restricts nothing. Init must come first:
`Retrec.init` before `runApp`, or `RetrecFlutter.init` in `Application.onCreate`. Where it matters, await such a
registration's `acknowledged` (`Retrec.registerScreen`) before showing the sensitive content. On Android with the plugin
attached, `acknowledged` means the plugin accepted the registration and handed it to the SDK (after a final stop no
recorder applies it); it also completes where there is no native side (other platforms, an engine without the plugin, a
failed attach), and `isAcknowledged` stays `true` after `unregister()`, so neither tells whether a restriction is in
force now. Awaiting it is therefore a privacy gate only in an engine with a working plugin: in another engine it
completes once the attach result is known while a recorder started elsewhere in the process may be running.

### Kept-alive tabs

An `IndexedStack` keeps every tab mounted, and go_router's `StatefulShellRoute.indexedStack` every tab it has opened. A
`RetrecScreen` in each tab, or a named root route in each tab's Navigator, therefore stays registered. The tab mounted
last stays the current screen when the user switches to another tab, and a tab root that turns UI captures off keeps
them off on every tab until its route pops. Name the selected tab with one `RetrecScreen` keyed by the selected index,
beside the stack rather than around it (a new key rebuilds the widget's child), and leave the tab roots unnamed and
unrestricted, for example with a `screenName` that returns `null` for them. Hide private content in a tab with
`RetrecHide`, or restrict a route pushed inside the tab: it turns UI captures off on every tab while it is open and
stops when it pops.

```dart
Column(
  children: [
    Expanded(child: IndexedStack(index: index, children: tabs)),
    RetrecScreen(key: ValueKey(index), name: tabNames[index], isDialog: false, child: const SizedBox.shrink()),
  ],
)
```
