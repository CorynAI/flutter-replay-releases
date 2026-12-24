## 1.0.3

* **Changed:** the packages are now `retrec_replay`, `retrec_replay_http`, `retrec_replay_dio` and `retrec_replay_lint`
  (`coryn_*` before), and their classes start with `Retrec`.
* Requires Retrec Android SDK 1.0.3, which the plugin pins; all native Retrec modules must resolve to the same version.
  Its version number starts again: 1.0.3 is newer than the Coryn Android SDK 1.1.149 that 0.3.0 pinned.
* **Changed:** more generic names are redacted by default, as on Android: `code`, `pin`, `sig`, `signature`,
  `X-Amz-Credential` and `X-Goog-Credential`. Default names now match with other or no `_` and `-`.
* **Changed:** a captured URL-encoded form body, request or response, is redacted field by field instead of being left out
  whole: a private field keeps its name and loses its value, a skipped field is left out. This also applies to the fields
  that the entries below describe as leaving the body out.
* Redact more URL parameters and form fields by default: credential headers that some APIs also take as a parameter, such
  as `x-access-token`, `x-auth-token`, `x-token`, `x-csrf-token`, `x-user-token` and `x-client-secret`, and `user_token`
  and `device_token`. They were recorded in clear in URLs, redirect headers and captured forms. The HTTP and Dio
  READMEs list them all.
* Content below a `RetrecHide` no longer shows while a `Hero` flies between pages. `FloatingActionButton`, `SnackBar`,
  `MaterialBanner` and the Cupertino navigation bars build a `Hero` themselves, so a page hidden as a whole showed their
  text during its transition. The Navigator is recorded black for the flight. A `RetrecHide` inside the `Hero`, with none
  around it, still masks only itself.
* The view that a `SearchAnchor` below a `RetrecHide` opens no longer shows the typed query: its search field is masked.
  Its suggestions still need their own `RetrecHide`.
* Redact credentials that were recorded in clear: those of a URL embedded in the endpoint path (image and CORS proxies),
  headers such as `JWT`, `User-Token`, `Device-Token`, `FCM-Token`, `Secret-Key` and `OTP`, parameters such as
  `access_key`, `app_secret`, `auth_code` and `x-rapidapi-key`, logins in URLs with escaped slashes (`https:\/\/`), names
  with invisible characters, and a login that the end of a response preview cuts.
* Scrolling a long lazy form right after a rotation no longer reports `StateLostOnRotation` for text that is still there.
* `LongSpinner` and `StateLostOnRotation` cover larger screens: a sample visits 1,024 elements instead of 512, enough for a
  form of about 10 text fields.
* A route put in place with `Navigator.replace` during a page transition or a back swipe, or a page pushed and popped at
  once after a replacement, no longer keeps the UI captures of later screens off.
* `DeadTap` and `RageTap` also cover links inside a text (a `TextSpan` with a tap recognizer).
* A press that stops a moving list no longer reports `DisabledTap` for the disabled row below it.
* Page changes with the default Android transition are recorded black while they run: `material_ui` now animates cached
  images of the pages. The README shows how to record most of it.
* What a `transform` of the Dio and HTTP integrations returns is redacted again: headers, URL parameters and
  form fields.
* A cancelled request is marked as such and is no `ApiError`. Reports carry the declared body sizes. A request that
  outlives its session is not recorded in the next one. A request with a body no longer counts for `ExcessiveApiCalls`.
* Add `Retrec.pauseUiCaptures` and `Retrec.continueUiCaptures`.
* **Changed:** `RetrecNavigatorObserver.screenRecordingConfiguration` is asked for routes without a name too. One that it
  restricts is recorded as the screen `Unknown`. It used to be recorded without restriction.
* **Changed:** as on Android, taps, spinners and rotations are checked for UX issues only while UI captures run, and tap
  issues are recorded only while touches are.
* `application/stream+json` counts as a streaming type, so its body is never previewed.
* A captured URL-encoded response body with a private field name (`access_token=...`, which GitHub's OAuth token endpoint
  sends by default) is left out of API reports like such a request body. It was recorded unredacted by apps that set
  `captureResponseBody`. A form of public names, JSON and other bodies are recorded as before.
* Redact more names by default. Headers of gateways, identity proxies and hosted services, such as
  `X-Forwarded-Authorization`, `X-Forwarded-Access-Token`, `X-Bearer-Token`, `X-Password`, `X-Amzn-Oidc-Data`,
  `CF-Access-Jwt-Assertion`, `DPoP`, `X-Firebase-Auth`, `X-Appwrite-Session`, `X-Parse-Master-Key` and `X-GitHub-Token`. URL parameters and form
  fields: `authorization`, `bearer_token`, `csrf_token` and other anti-forgery fields, `magic_token`, `invite_token`,
  `personal_access_token`, `logout_token`, `fcm_token`, `registration_token`, `passcode`, `card_number`,
  `credit_card_number`, `cc_number`, `cvv`, `cvc`, `ssn`, `SAMLResponse`, `PHPSESSID` and `JSESSIONID`. The HTTP and
  Dio READMEs list them all. A session ID in the path (`/home;jsessionid=...`) is still recorded and needs `transform`. A captured form body
  with such a field is left out. `otp`, which 0.3.0 kept visible, is now redacted too, with `otp_code` and
  `one_time_password`: they can hold a live login code.
* A redacted or skipped name also matches two neighbouring parts of a nested name, with or without an underscore between
  them: `card[number]` and `payment[card][number]` count as `card_number`. This includes names an app configures.
* A login in a URL whose `:` is escaped and whose password holds a delimiter (`https://user%3Apass/word@host`) is removed
  from headers and URL parameters like `https://user:pass/word@host`. It was recorded as written. An escaped
  `:` never counts as the start of a port, so `https://host%3A8443/u/me@example.com` loses the text before its `@` too.
* **Changed:** `RetrecConfiguration.includeErrorMessages` is removed; delete it from your configuration. As on Android,
  the message of an uncaught error is never recorded. The type, library and stack still are.
* **Changed:** as on Android, only the size limit of a recording bounds how many uncaught Dart errors are recorded. It
  used to be 10 in each second.
* An internal SDK failure is reported again when its type or stack differs, as on Android, up to 40 different ones. It
  used to be reported once per kind.
* `RetrecHide` now keeps `material_ui` ink, including image decorations under clips and fades, inside the hidden
  layer. It continues to support ink from Flutter's bundled Material library. The plugin now depends on
  `material_ui` and `cupertino_ui`.
* Hiding a stock text field from either package no longer masks the whole surrounding Overlay just because the
  field is mounted. Custom magnifier configurations keep the wider mask.
* `LongSpinner` now recognises indeterminate and animating indicators from both packages. Portal taps and
  rotation checks honour the mounted `RetrecIgnoreUxIssues` settings until Flutter applies a widget update.
* API reports redact additional spellings of refresh, ID, API, session and private token headers and client
  secret headers in both directions. Request builders reuse the normalised default rules.

## 0.3.0

* A `RetrecHide` that a custom render object paints by calling its `paint` itself, instead of with
  `PaintingContext.paintChild` as Flutter requires, was recorded unmasked, also as a copy beside its own painting (a
  reflection) and after a `GlobalKey` move. To protect private content from leaking into a replay, UI captures now stop
  instead of recording frames that cannot be masked: while such a hide stays mounted and hidden, also when it was
  enabled after that paint or is painted with `paintChild` again, and after hiding is switched off until the render
  object paints it itself once more. Other recording continues. A capture pending when this starts is discarded. The SDK
  reports `capture: RetrecHide painted without PaintingContext.paintChild` once, which the pinned Android SDK 1.1.149
  records as the integration error `FlutterHidePaintedDirectly` (older bridges record a Flutter SDK failure).
* A `GlobalKey` move of a repaint boundary above a `CompositedTransformFollower` no longer makes every capture fail
  while anything is hidden. The follower repaints once and the capture is retried in the next frame, without a
  failure report.
* Network reports redact a parameter name with whitespace at either end (`& token=`, `?token%20=`) and a name after
  an HTML-escaped ampersand (`&amp;access_token=`, also `&#38;` and `&#x26;`) like the name itself, in the query,
  in URLs in headers and in form bodies. The default `auth` is redacted after `amp;` too, while `auth.user` and
  `auth[public]` stay visible. Names are recorded as written, and skipping still wins.
* Redact more names by default. Headers: `X-ApiKey`, `x_api_key`, `X-AuthToken`, `x_auth_token`, `X-AccessToken`,
  `x_access_token`, `Authentication`, `CSRF-Token`, `XSRF-TOKEN`, `X-Vault-Token`, `X-Amz-Access-Token`, `X-JWT`,
  `X-User-Token`, `X-Api-Secret`, `X-Secret-Key`, `DD-API-KEY` and `xi-api-key`. URL parameters and form fields:
  `x-api-key` (also `x_api_key`, `x-apikey` and `xapikey`), `client_assertion`, `assertion`, `subject_token`,
  `actor_token`, `device_code`, `jwt`, `pwd`, `passwd`, `passphrase`, `secret_key`, `api_secret`, `private_key`,
  `reset_token`, `verification_token`, `confirm_new_password`, `new_password_confirm`, `repeat_password`,
  `password_repeat` and `user_password`, each name with an underscore also in camelCase and kebab-case. A captured
  form body with such a field is left out.
  `user_code`, `grant_type`, `token_type`, `client_assertion_type`, `subject_token_type`, `client_id`, `session_id`
  and `otp` stay visible.
* A `Content-Type` value with a long run of spaces inside is read in linear time.
* Recorded errors and SDK failure reports keep the Dart frames of `--obfuscate` and `--split-debug-info` builds,
  which Dart 3.13 prints with `_kDartSnapshotText` and which were all dropped, and the frames of setters and
  operators (`value=`, `[]=`, `==`, `~/`).
* Document that an `AnimatedSwitcher` keeps its outgoing `RetrecHide` with its old `hide`, and that `hide` should follow
  the content it covers, not a setting shared by the outgoing and the incoming child.
* Redact more header names by default: the token names with an underscore or without a separator
  (`access_token`, `accesstoken`, `refresh_token`, `id_token`, `auth_token`, `api_token`, `session_token`,
  `private_token` and their joined forms), `api_key`, `password`, `client_secret`, `clientsecret`, `client-secret`,
  `X-Client-Secret`, `X-IBM-Client-Secret`, `X-Auth-Key` and `X-RapidAPI-Key`. Client IDs stay visible.
* Retry a capture discarded for privacy in the next composited frame instead of a capture interval later, at most
  twice per interval and only when the discarded attempt was quick, so a list scrolling hidden rows keeps updating the
  replay. Sent frames stay at least a capture interval apart. `Retrec.captureStats` reports `privacyRetries`.
* `LongSpinner` counts only an indeterminate `ProgressIndicator` and an animating `CupertinoActivityIndicator`. A
  determinate progress indicator or a static Cupertino indicator is no longer reported.
* A press on an enabled control whose response window is still open when the app goes from resumed to inactive, such
  as one that opens a system sheet or permission dialog, is no longer reported as `DeadTap`. Presses on disabled
  controls are judged as before. Captures and sampling go on while inactive.
* Document how to name and restrict kept-alive tabs (`IndexedStack`, `StatefulShellRoute.indexedStack`) and the
  512-element limit of the spinner check.
* Support all 15 UX issue types per screen. Screens and the recording both take `RetrecRecordingUxIssue`
  (`RetrecRecordingUxIssue.all` for every type); `RetrecScreenUxIssue` and the public `eventId` getter are removed.
  Screen ignores are now sent in the same order as recording ignores. Recording, front screen, request and widget
  exclusions combine with OR.
* Configure `ignoredUxIssues` at recording start or screen registration. Recording, screen, widget and
  request exclusions combine with OR. Both new lists default to empty and require an updated Android bridge.
* Set `ignoreApiErrorEvent: true` on a `RetrecApiRequest`, or copy a report with `withIgnoreApiErrorEvent()`, to
  suppress the `ApiError` UX event while keeping the request, its response code and error in the replay. Without the
  flag, a real 404 with a `null` error still counts. Requires an updated Android bridge.
* Protect credentials in a redirect split across query entries even when the login separator or URL prefix
  is encoded. Redact additional dedicated headers and URL parameters by default, including `Private-Token`,
  `X-Parse-Session-Token`, `X-Hasura-Admin-Secret`, `api_token`, `reset_password_token` and `new_password`.
* Track the motion of directly painted platform views while a frame waits for pixels. Discard the frame
  if the SDK cannot match a view or place its mask.
* Discard a pending frame if reparenting replaces an omitted follower layer. This keeps the position of its
  hidden overlay out of the replay.
* On Android SDKs with UX support, observe controls in visible portals even when the owner is offstage or a nested
  Navigator covers its page. Respect tap opt-outs on the owner, skip invisible controls and detect taps on gesture
  handlers in the portal. If the SDK cannot identify the owner within its search budget, it applies all
  enabled tap opt-outs in the mounted tree to that press. This can suppress an unrelated tap report.
* With error messages enabled, withhold messages from network image failures, HTTP exceptions with a URI and
  format exceptions with input. Also withhold messages containing `://` in the recorded prefix. Keep complete
  Unicode code points when shortening long messages.
* Hide linked overlays even when a custom control builds an offstage target alongside a widget child.
  Discard a pending image if that target changes its link.
* Place a hidden layer's black rectangle using both the offset and matrix of its own stock `TransformLayer`.
* Prioritize visible fields and spinners when a transparent branch would exhaust the UX sampling budget.
  Keep disabled controls detectable below large transparent branches. Skip UX observations for a root
  inside an entry covered by an opaque overlay. Ignore taps that a dialog above the root takes.
* Discard a capture if a hidden render object has detached but its painted layer remains in the scene.
  Resume after repaint or safe reattachment.
* Track a wide mask's own image filter or transform. Discard a pending capture when a custom annotation
  moves a mask or a custom boundary's placement becomes uncertain, including changes between frames.
* Allow static captures when a whole boundary already masks a nested hide. Report privacy discards
  and the time spent checking pending frames through `Retrec.captureStats`.
* Skip texture polling when the image bounds or clips keep the texture offscreen. Poll again as soon as
  it can affect the capture.
* Discard a pending image and retry when a temporary unsupported compositing layer makes the position
  of a hide or a wide mask uncertain, even if the layer disappears before readback.
* Check the tap radius on release and on every move, including consecutive moves with the same timestamp.
  A drag that returns to the starting point no longer counts as a tap in these cases.
* Protect redirect logins when decoding an escaped `@` also introduces Unicode whitespace or another separator
  inside the login. This covers query keys, values and recorded headers.
* While anything is hidden, a pending capture is now discarded when a custom render object outside every hidden
  `RetrecHide` starts painting its own `FollowerLayer` instead of using `CompositedTransformFollower`, also if it stops
  again before the pixels return. The SDK then requests a fresh capture. A `RetrecRoot` placed below such a layer is
  recorded black and flagged as overmasked. Such a layer inside a `CompositedTransformFollower` that is hidden because
  its target is missing now also fails the capture, or discards a pending one: Flutter does not draw that follower,
  but a portal inside the layer can still show in the `Overlay`. Such a layer inside an `Overlay` that is masked only
  for another hidden portal now also fails the capture, because its own portal can still show in the root `Overlay`.
* Network reports check a redirect written into a query without escaping before the query is decoded. An escaped
  `#`, `&` or `=` no longer cuts a nested credential short. For example, `?next=/cb?password=a%23b` now records
  `/cb?password=<redacted>`. A skipped nested parameter is dropped with all of its value. Fully encoded redirects are
  checked as before. URL user information is also removed when an unescaped `/`, `?` or `#` in the password leaves a
  port that is not a number (`https://user:p/ss@host`). It is also removed when a raw `&` in the password splits the
  query. The report is then marked truncated. URLs with ambiguous or mixed separators may be masked conservatively. A
  simple query such as `?token=abc&page=2` keeps the public `page=2`.
* Dotted parameter names (`auth.password`, `items.0.token`) take the rule of each part, like bracketed names, so
  `sort.key` is now redacted like `sort[key]`. Dots do not split a name containing `/`, `:` or `@`.
* New default redacted headers are `Api-Key`, `apikey`, `access-token`, `Ocp-Apim-Subscription-Key`,
  `X-Refresh-Token`, `X-Id-Token`, `X-CSRF-Token`, `X-XSRF-Token` and `X-CSRFToken`. New default redacted URL
  parameters are `api-key`, `subscription-key`, `oauth_token`, `oauth_token_secret`, `oauth_signature`,
  `oauth_verifier` and `code_verifier`. Generic names such as `code`, `sig` and `signature` stay visible.
* Network reports now redact `X-Amz-Signature`, `X-Amz-Security-Token`, `X-Amz-S3session-Token`, `X-Goog-Signature`
  and `X-Goog-Api-Key` in queries and redirect URLs. The default header list now covers the AWS session token, the
  S3 Express One Zone session token `X-Amz-S3session-Token`, the Google API key and customer-provided encryption keys
  for S3 and Google Cloud Storage. Signing identities remain visible. Add generic names such as `Signature`, `Policy`
  and `sig` to `redactedUrlParameters` if your app uses them. An app-specific secret in an endpoint path needs an HTTP
  or Dio `transform` that rewrites it or drops the report.
* Network reports now redact the Firebase App Check header `X-Firebase-AppCheck`, the FCM registration token header
  `Firebase-Instance-ID-Token` of callable functions and the Firebase Realtime Database REST `auth` query parameter,
  also in nested redirects and header URLs. The default `auth` matches only a whole name,
  so `auth.user` and `auth[public]` stay visible. An `auth` added to `redactedUrlParameters` or
  `skippedUrlParameters` still matches parts of bracketed and dotted names.
* Network reports now redact the default OAuth 2 names and `code_verifier` also in camelCase and kebab-case
  (`accessToken`, `refresh-token`, `idToken`, `clientSecret`, `codeVerifier`), the Firebase email action code
  `oobCode` and the `X-Api-Token` and `X-Session-Token` headers, also as parts of bracketed and dotted names
  (`auth.idToken`) and in header URLs. The OpenID Connect logout `id_token_hint` and the Stripe
  `payment_intent_client_secret` and `setup_intent_client_secret` are also redacted by default in URLs and
  redirects. A query key that holds a URL, as when a whole URL is the request query
  (`?https://host/cb?token=...`), now takes the rule of each name after a `?`, `&` or `#` in it: the token is
  redacted, or the entry left out when a name in it is skipped. A request URL without a query skips query parsing.
* Default `RetrecNavigatorObserver` screen names now end before the first `?` or `#` and drop user
  information from absolute and scheme-relative URLs. A deep link to `/reset-password?token=...` is
  recorded as `/reset-password`. Callbacks and app routing receive the full route name. To restrict
  such a route, compare `RetrecNavigatorObserver.defaultScreenName(route)`.
* A pending capture that a pause, surface loss, block, memory pressure or root change made permanently obsolete no
  longer runs mask checks in later frames, and one made obsolete by app code while it starts is dropped before its
  image is built or read back. Such a capture is never sent or kept for comparison, and a fresh capture follows. Active
  captures keep all their checks.
* A stationary hidden panel under an image filter or perspective transform no longer prevents
  the recorder from masking a separate moving field at all its observed positions. If the panel
  itself moves or a backdrop filter makes coverage uncertain, the recorder requests a fresh frame.
* If a mask check throws while Flutter waits for pixels or a comparison reply, an active capture
  reports a mask validation failure. A normal hide change still triggers a silent retry.
* With the pinned Android SDK 1.1.149 bridge, recording timelines identify Flutter capture failures
  such as an incomplete image readback or a missing frame reply (older bridges such as 1.1.140
  keep their existing reporting).
* A pending capture now covers changes to a custom clip that reuses the same path and bounds.
  Masks under nested clips share path comparisons within each sample.
* A failed readback from a retired surface or capture run no longer delays new captures. A missing native
  reply no longer blocks later runs. A ready signal during readback cannot release a later submission.
  If a frame reply takes longer than four seconds, the SDK reports `capture: frame reply timeout` and
  waits for native readiness or a definitive rejection before sending more pixels in that run.
* UI recordings now include Android platform views that Flutter draws as textures, including standard
  WebViews. Wrap the entire private view in `RetrecHide` in Flutter before it first appears. Individual
  HTML and native fields cannot be masked separately. Views drawn separately by Android stay black.
* Pending captures now follow hybrid Android views and changes in ancestor clips. A masked platform view
  or a cached snapshot that first appears during readback requires a fresh capture.
* Hidden content inside an omitted follower no longer leaves a black trail on public areas.
  Changes while native answers a submitted frame prevent its reuse for comparison.
* A value-listenable state provider now maps an initial `const Object()` like any other value.
* While a capture is pending, moving a private overlay or rotating a hide between positions with
  identical bounding rectangles now counts as mask movement.
* On Android hosts with the UX bridge enabled, requests that answer disabled taps count toward tap
  classification. A late timer no longer extends the response window for network activity.
* With a compatible Android UX bridge, a burst of more than 16 requests that start after the one second response
  window no longer suppresses a tap report while the response timer runs late.
* Channel profiling no longer interferes with frame recovery after a synchronous enqueue failure.
* A throwing `RetrecNavigatorObserver` callback no longer interrupts the navigation. Its error goes to the app's error
  handling, and that callback is not asked again for the route. A throwing `screenName` or
  `screenRecordingConfiguration` of an observer with a configuration callback blocks UI captures whenever the route
  is drawn, also when it is shown again. A throwing `screenArguments` registers the screen without its arguments.
* A failed `Retrec.startRecording` no longer keeps its `onRecordingStarted` callback for a later session; the future
  still completes with the original error. The UX sampler retries a walk that threw at most twice on an unchanged
  screen, and drops a walk during which app code stopped the recording, blocked UI captures or changed the screen.
* A moving hide now invalidates a pending capture if a backdrop filter could have copied pixels
  outside the covered area. Public overlay changes no longer discard captures on screens with no masks.
* HTTP and Dio reports apply skip and redaction rules to individual parts of bracketed query names.
  URL credentials are checked before query decoding can turn an escaped delimiter into a path separator.
* Failed screen releases retry known handles. Unconfirmed screen state keeps UI capture restricted.
* On hosts with UX reporting, tap detection respects screen changes, long presses and per-issue
  opt-outs across a group of taps.
* Pending frames now detect keyed content moving into an active hide, changes in overlay coverage
  and retained follower relinks. Rotation sampling stops if a hide changes during a field scan.
* The request builder redacts nested credential assignments in query values and redirect headers.
* A terminal native stop drops queued recording reports. Platform call failures after attach are
  contained, and failed screen guards retry on idle screens while keeping capture blocked.
* Hidden targets now protect chains of followers through offstage children, including selection handles
  and magnifiers of fields in those followers. Pending frames are discarded
  when the private followers change, including during an unchanged-frame check. Moving masks use the
  current transform. Repeated masks share pictures within one scene.
* Allocation failures in screen guards, scheduling and binary frame submission now follow the capture
  recovery path. Repeated native rejections slow down retries. Failed screen block updates retry the latest policy.
* The request builder checks additional encodings of parameter names and embedded query pairs.
  The rotation sampler skips editors in followers while a hide is active.
* The Flutter minimum is now 3.47.0, the first stable release with Dart 3.13, which the packages already required
  (`sdk: ^3.13.0`): with the earlier `flutter: '>=3.38.0'` they did not resolve on Flutter 3.38 to 3.44.
* An http(s) URL with an empty path is recorded with the path `/` (`https://api.example.com/`), as the Android
  interceptor records it.
* `RetrecApiRequestBuilder.charset` returns the first `charset` parameter of a content type, parsed as
  `isPreviewableBody` parses media types.
* Every header value that contains `=` is checked for URL parameter names: the text after its first `?`, `&` or `#` is
  split into parameters at `&` and `#` (a `Location` or `Referer` query or fragment, joined header fields); a redacted
  name's value is replaced by `<redacted>` up to the next `&` or `#`, a skipped name's parameter is dropped, and a name
  whose percent escapes do not decode as UTF-8 is redacted. Only a kept parameter is checked again after a literal `?`
  in it (an unencoded nested URL). The text before the first delimiter is kept unchanged, and a value without any `=` is
  kept as it is, also when it holds a bare redacted or skipped name. It masks at least what the Android interceptor
  masks in header values. ASCII parameter and header names match case-insensitively as on Android.
* Bodies with the media subtype `ndjson` (`text/ndjson`, `application/ndjson`) are never previewed, like `x-ndjson`,
  `event-stream` and `json-seq`, as in the Android interceptor.
* Breaking: no screen text is recorded any more. `RetrecUiCapturing` and `RetrecRecordingConfiguration.uiCapturing` are
  removed; `RetrecRecordingConfiguration` takes `uiCapturingEnabled` (default `false`) for UI captures.
* Breaking: touch recording is off by default. Enable it with
  `RetrecRecordingConfiguration(uiCapturingEnabled: true, enableTouchRecording: true)`. `RetrecHide` no longer takes
  `allowTouchRecording`: hiding affects visuals only. `RenderRetrecHide` no longer has the `allowTouchRecording`
  constructor parameter, getter and setter, nor `isTouchBlocking`. To keep touches of a screen out of the recording,
  give that screen `enableTouchRecording: false` (`RetrecScreen`, `Retrec.registerScreen` or
  `RetrecNavigatorObserver.screenRecordingConfiguration`, see below). Touches are recorded by the Android SDK (Dart no
  longer forwards them), only while it allows UI captures: with `uiCapturingEnabled: false`, while the backend turns UI
  captures off, or once Android has accepted a screen with `enableUiCapturesRecording: false`, no touch is recorded even
  with `enableTouchRecording: true`. They do not depend on Flutter capture health. A covered observer route without UI
  captures that is still drawn (for example during a back gesture) stops them too, as a registered screen does, with an
  Android SDK that takes `setUiCapturesDisabledByScreen`.
* Screens can restrict touches and UI captures while they are the screen: `RetrecScreen`, `Retrec.registerScreen` and
  `RetrecNavigatorObserver.screenRecordingConfiguration` take `enableTouchRecording` and `enableUiCapturesRecording`.
  They combine with AND with the session configuration and every other registered screen; a screen cannot enable what
  the session disabled, and a screen without UI captures also turns touches off. A `RetrecScreen` restricts for as long
  as it is mounted, also while covered. A named observer route restricts while it is a registered screen, including
  during its transitions; while it is not (a back gesture such as a Cupertino swipe or Android predictive back, an
  interrupted transition, a route removed above it, a removed route still shown while the next one animates in), its
  `enableUiCapturesRecording: false` still blocks Dart UI captures in every frame in which it is drawn (for a modal
  route with the stock two overlay entries, while the Overlay paints its page entry; otherwise while any of its entries
  is mounted), also with no screen registered. From the frame that starts the block no capture and no "unchanged" health
  message is sent, and after that frame Android is told (`setUiCapturesDisabledByScreen`) that a screen disables UI
  captures (a block that clears before that report stays in Dart): it stops the UI capture and touch recording as for a
  registered screen with `enableUiCapturesRecording: false`, records the UI captures as disabled by a screen instead of
  a capture failure, and starts a new capture once the block ends; Dart captures again at the next eligible frame under
  the normal pacing. Such a route's own touch flag is not applied then. An Android SDK without that call (1.1.139 and
  earlier) ignores it; the block then stays in Dart, touches continue, and Android may report a UI capture failure after
  about 4 s. With a `screenRecordingConfiguration` callback, `screenName` is also asked once for a route below the top
  after Flutter installed it, and `screenRecordingConfiguration` too when that route has a name; a route already
  classified while it was registered keeps that answer. A registration with `enableUiCapturesRecording: false` blocks UI
  captures in Dart from the registration; Android blocks touch recording once it has accepted a registration with either
  flag `false`, a short time later also during a recording (for such a registration,
  `RetrecScreenRegistration.acknowledged` completes once the Android plugin accepted it). A registration with both flags
  at their default `true` restricts nothing.
* Breaking: `RetrecCaptureOptions` and `Retrec.init(captureOptions: ...)` are removed, and text fields with `obscureText`
  are no longer masked automatically in visuals. Wrap password fields in `RetrecHide`: an unwrapped field is captured as
  drawn, including a briefly revealed typed character and "show password" contents.
* Unhidden textures are captured: video, camera previews and texture-based maps, with their Flutter clipping, transforms
  and controls. Wrap a texture with sensitive content in `RetrecHide`. Native platform views, including texture-backed
  Android views, stay black. While an unfrozen texture is visible, frames are eligible for capture even without Dart
  repaints, under the usual gates (the backend rate, native readiness, a reply still outstanding).
* Visible inactive windows (picture-in-picture, focus loss) keep capturing, as native Android does; hidden or background
  apps and lost render surfaces pause capture.
* Requires Retrec Android SDK 1.1.149, which the plugin pins; all native Retrec modules must resolve to the same version.
* As in the Android SDK, a call that needs native initialisation (start, stop, screens, events, API
  requests, toasts, user ID, erase) made before init, or one the Android SDK rejects with an exception (an invalid
  argument, for example), crashes the app; native no longer returns errors to Dart. `Retrec.init`,
  `Retrec.startRecording`, `Retrec.stopRecording` and `Retrec.debugStats` complete with an error only when the plugin
  attach fails (a malformed attach reply); `Retrec.eraseAllData` then completes with `false`.
* `Retrec.setUserId` follows the Android SDK: the ID is a State of the session, recorded when it is set or changed, and
  is never sized; the ID identifies sessions, and a request to erase a user's data removes every whole session in which
  that ID was set; a call that could give one recording more than 10 IDs (sign-outs not counted), or an ID longer than
  1,024 characters, is refused: recording stops, and the session is deleted from the device and uploads nothing more but
  a request that was already being sent (what it uploaded before stays); when 100 sessions already wait for that
  deletion, or the session cannot be stored as one waiting for it, all of the SDK's local data is erased instead. It
  now returns a `Future` that completes once the native
  `Retrec.setUserId` has returned, which takes the ID (or refuses the call). Await it before presenting a new user's
  information, and await `setUserId(null)` before showing the signed-out state: data shown earlier is already recorded
  and can end up in a session that never carries the ID, which a request to erase that user's data cannot find. The SDK
  does not enforce this order: awaiting creates no capture boundary, and nothing is held back, dropped or re-attributed
  around the call.
* New `Retrec.eraseAllData()`, the Android `eraseAllData`: cancels recording for the rest of the process and deletes the
  SDK's local data; completes with `true` once the erasure is scheduled (an erase-pending flag is written), before the
  data is deleted. An upload already in flight can still reach the server, and a deletion that does not finish is
  tried again at the next app start.
* UI captures carry `isOvermasked` when Flutter masked more than the app hides (platform views, snapshots, overlay
  portals of a hidden `RetrecHide`, the magnifier of a masked field).
* Fixed: read-backs invalidated by stop, restart, pause, surface or root changes are discarded before sending; a capture
  that fails during such a change no longer counts as healthy; `stopRecording` stops UI work at once, before the native
  reply; invalid backend capture rates leave the running schedule unchanged.
* Breaking: `RetrecHide` is a `StatelessWidget` instead of a `SingleChildRenderObjectWidget`. Compose it as a widget;
  `createRenderObject` and `updateRenderObject` are gone. It puts a transparent `Material` inside itself, so ink of
  Material widgets below it (`Ink` decorations, `InkWell` splashes and highlights) is painted inside the hidden layer
  and masked with it: the ink is cut at its bounds and painted above what lies between the enclosing `Material` and
  `RetrecHide`. That `Material` takes the enclosing one's colour when `RetrecHide` builds or the theme changes. On
  platforms where Retrec records nothing (`Retrec.isSupported` is `false`) it returns its child unchanged.
* Privacy: Flutter's own selection handles, toolbar and magnifier of text inside a hidden `RetrecHide` are left out or
  masked also for a `SelectableRegion` (`SelectionArea`) that contains or lies below a hidden `RetrecHide`, and what
  such a toolbar shows through an `OverlayPortal` is masked. A text field or selection area once captured hidden is
  remembered while it stays mounted: its handles and toolbar stay out of captures and Flutter's own magnifiers mask the
  repaint boundary of their Overlay (usually the whole screen), also after `hide` is switched off. After an enabled
  hide is removed or disabled, the same applies to every text field and selection area present at the next capture. A
  custom magnifier configuration masks its Overlay only while its field or selection area is hidden.
* Documented where `RetrecHide` goes for content that another widget paints again elsewhere or shows in a route or the
  Overlay, which a `RetrecHide` around the original does not hide: inside a `Hero`, inside each row of a reorderable
  list, inside `CupertinoContextMenu.child`, around the content passed to dialogs, sheets, menus and
  `Draggable.feedback`, and in overlay entries and custom painters that show the same data.
* A `RetrecRoot` placed inside hidden content (for example in an `OverlayPortal` child of a hidden `RetrecHide`) is
  captured black as a whole.
* Breaking: `RetrecScreenRegistration.retryAfterInit()` is removed, and the SDK no longer tolerates calls made before
  init: `Retrec.init` (or `RetrecFlutter.init` in `Application.onCreate`) must be called before any call that needs
  native initialisation, as in the Android SDK (`debugStats` does not; state providers only register in Dart).
  Screens are not sent again after init or before a start, and a stop or erase stops recording in Dart for the rest of
  the process as soon as it is requested.
* Breaking: the static `RetrecScreenRegistration.register` is removed; use `Retrec.registerScreen`. The SDK's
  bookkeeping is no longer reachable on the registration, which has `name`, `isDialog`, `recordingConfiguration`,
  `isUnregistered`, `isAcknowledged`, `acknowledged` and `unregister()`.
* `Retrec.startRecording`: `onRecordingStarted` is dropped when the plugin attach fails or there is no plugin; it hears
  a session that the plugin's attach reports also when a stop is requested while it attaches.
* A screen change restarts UI capture only when it changes whether UI captures are allowed, not at every registration.
* `RetrecApiRequestBuilder.isWholeGzip` tells whether a response may have been decompressed by `dart:io` (exactly one
  `gzip` coding, not a range). A URL whose parts cannot be read (a port too large for an `int`) is recorded with the
  endpoint `RetrecApiRequestBuilder.invalidUrlEndpoint` (`<invalid URL>`). `isPreviewableBody` requires every one of
  several comma-separated content types to be textual. A query with a percent escape that is not UTF-8 is recorded
  without URL parameters and marked truncated.
* States: a provider that replaces another under the same id (a `RetrecStateScope` given a new provider in `build`, or
  `Retrec.provideState`) keeps the id's sampling state: a provider whose reads fail is read again only when the id's
  backoff ends, a repeated `getState` failure already sent is not sent again, and the app's error handler hears of the
  id's failures once per unbroken registration of the id. Before, a scope rebuilt on every frame read a throwing
  provider on every tick and reported it to `FlutterError.onError` up to ten times a second. After
  `Retrec.removeState`, Dart's bookkeeping for the id starts afresh.
* States: `RetrecStateScope`s that give one id the same provider share its registration until the last of them leaves.
  Before, the old page of a `pushReplacement` leaving removed the state that the new page still provided.
* States: after a rejected or failed state batch, its keys are sent again even when the value equals one native
  acknowledged earlier (native may have applied part of the batch). State providers removed before the first state
  batch was sent (`RetrecStateScope`s that left before the first recording, for example) no longer queue removals,
  which kept every such id for the life of an app that never records. One whose value the first batch already holds
  while it is being written (removed from app code that batch runs, such as an error handler) is sent with it and
  its removal is queued for a later batch. Nothing is sent once recording stopped while a batch was being written.
* Documented: the previous `PlatformDispatcher.onError` handler is called in the zone in which `Retrec.init` ran, so
  call `init` in the zone where that handler was set or bind the handler to its zone;
  `RetrecConfiguration.isPreEraseEnabled` erases data of earlier runs while recording goes on and holds uploads until it
  has finished, which a completed `init` does not mean; `memoryLeakCodePackages` has no effect in a Flutter app; native
  initialisation in a Flutter app is `RetrecFlutter.init` (the Android SDK's `Retrec.init` is rejected there).
* A UI capture whose pixels (byte for byte) and header (except `timePassedMs`) equal the last frame native accepted is
  not sent again while native answers that it needs no resend. An equal frame is never skipped once 5 seconds have
  passed since the start of the last capture that was really sent, so while identical frames keep coming a real one goes
  out at the first capture slot after that (normal capture pacing applies), and a screen that goes quiet after skips
  gets one real send; after a successful send, the deadline stops forcing captures until another skip.
  `Retrec.captureStats` reports `skippedUnchanged`, `avgCompareMs` and `maxCompareMs`; the walk and read-back totals
  and averages include the skipped captures, and the encode, send and capture averages count only sent frames.
* The byte comparison of an equal frame uses the C library's `memcmp` instead of a Dart loop, about a fifth of the UI
  thread time.
* UI capture asks for no frames while `RetrecRoot` is laid out but not painted (inside `Offstage`, below an opaque route)
  or has no physical width or height, and no health messages vouch for its last capture then (as after a failed
  capture), also when a capture taken before is accepted afterwards; once it is painted again its frames are eligible
  for capture under the usual gates and health resumes. A lifecycle or surface report that changes nothing no longer
  forces a capture, and a geometry change while capture is stopped, paused, without a surface or while the root is not
  painted no longer asks for a frame.
* Fixed: a screen shown again after another page covered it no longer becomes the recorded screen above the nested
  Navigator pages and `RetrecScreen`s it shows: the live screens that were above it when it was covered are sent again
  right after it, in their current order, each new copy applied before the old one is removed. Screens registered
  while it was covered stay below it. Likewise a `RetrecScreen` registered again because its name, arguments or flags
  changed keeps the screens above it (a `RetrecScreen` inside it, for example) above it.
* Breaking: screen arguments are a Bundle-like `RetrecScreenArguments`, filled with `putString`, `putInt`,
  `putDouble` and `putBoolean` (for example `RetrecScreenArguments()..putString('orderId', '42')`).
  `Retrec.registerScreen(arguments:)`, `RetrecScreen.arguments` and `RetrecNavigatorObserver.screenArguments` take it
  instead of `Map<String, Object>` checked when registering, so an unsupported value no longer compiles (an observer
  could throw inside the Navigator's update). Its contents are copied when the screen is registered. A `RetrecScreen`
  compares its arguments with those it registered: equal ones (NaN equal to NaN) rebuilt in `build` do not register it
  again, and a bundle changed after it was passed does. A double that is not finite reaches
  native unchanged, which records the arguments as unreadable, as Android does for its own screens.
* After a terminal stop, `Retrec.addEvent`, `Retrec.addApiRequest` and the error hooks send nothing (native drops them);
  `Retrec.showToast` still shows the toast.
* Fixed: `Retrec.addApiRequest` copies the request's header and parameter maps and their value lists when it is called,
  so a caller that reuses them for its next request no longer changes the report it already made.
* Documented: a state nested deeper than 64 levels is recorded as a provider failure by the Android SDK, without a debug
  report.

## 0.2.0

* Requires Retrec Android SDK 1.1.134; all native Retrec modules must resolve to the same version.
* Breaking: `RetrecRecordingConfiguration.isUiCapturingEnabled` is replaced by `uiCapturing` with
  `RetrecUiCapturing.disabled` (the new default), `onlyText` and `textAndVisuals`. Hide private content with `RetrecHide`
  before enabling screen text or visuals.
* Visible Flutter screen text is recorded in text-only and text-and-visuals modes, excluding hidden, obscured, clipped,
  ellipsized, transparent, filtered or blended text. It is read only while the `FlutterView` renders into its default
  surface view and is fully on screen; texture-mode views and hybrid platform views record no screen text.
* Flutter touches are recorded with visuals. Touches in `RetrecHide` are suppressed unless `allowTouchRecording: true`;
  initialise Retrec before `runApp` so touch privacy covers every submitted frame.
* `Retrec.setUserId` associates recordings with an internal account ID; pass `null` on sign-out. Device retention is
  enforced by the native SDK using the backend TTL (7 days by default).
* Breaking: `RetrecCaptureOptions.minCaptureInterval` is removed. The UI capture rate comes only from the backend
  (`capturingFps` in the project's feature flags), which the native SDK passes to Dart, also when refreshed flags
  change it during a recording. Native readiness also limits the rate.
* Privacy: the selection handles and toolbar of an obscured text field, or of a field inside a hidden `RetrecHide`, are
  no longer recorded. They are drawn in the Overlay where the text ends, so they revealed the text's length. While
  such a field is on screen, a selection magnifier masks its whole Overlay (usually the whole screen) for the same
  reason.
* Breaking: screens carry `isDialog`. `Retrec.registerScreen(name, isDialog: ...)` and `RetrecScreen(isDialog: ...)`
  require it. The pinned Android SDK records the flag in the screen state.
* `RetrecNavigatorObserver` records named dialogs and sheets (`PopupRoute`) as screens of their own, with
  `isDialog: true`, as the Android SDK does. The page and named popups below stay registered under them, so closing
  one returns to the screen the user sees again, also a nested Navigator's page or a `RetrecScreen` inside the screen
  below. Unnamed popup routes
  are no screens and leave the route below them as the screen.
* Breaking: `Retrec.init` records uncaught Dart errors itself; `RetrecErrorReporter` is removed. Use
  `RetrecConfiguration(includeErrorMessages: true)` instead of `RetrecErrorReporter.install(includeMessages: true)`.
* App callback failures that Retrec catches and presents (state providers, session listeners, HTTP transforms and
  conversions) are no longer recorded as `FlutterError` events, and an app that set `FlutterError.onError` to `null`
  stays silent after `Retrec.init`.
* At most 10 uncaught Dart errors are recorded in each one-second window, so an error repeated every frame stays
  cheap; every error still reaches the previous handlers.

## 0.1.0

* First release: Android session recording through the Retrec Android SDK, with UI capture masking (`RetrecHide`),
  screens, states, events, API requests, toasts and uncaught Dart errors. Other platforms are no-ops.
