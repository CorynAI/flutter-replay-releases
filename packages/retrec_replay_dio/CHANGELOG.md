## 1.0.3

* **Changed:** the package is now `retrec_replay_dio` (`coryn_replay_dio` before) and needs `retrec_replay` 1.0.3.
* **Changed:** more generic names are redacted by default, as on Android: `code`, `pin`, `sig`, `signature`,
  `X-Amz-Credential` and `X-Goog-Credential`. Default names now match with other or no `_` and `-`.
* **Changed:** a captured URL-encoded form body, request or response, is redacted field by field instead of being left out
  whole: a private field keeps its name and loses its value, a skipped field is left out. This also applies to the fields
  that the entries below describe as leaving the body out.
* Redact more URL parameters and form fields by default: credential headers that some APIs also take as a parameter, such
  as `x-access-token`, `x-auth-token`, `x-token`, `x-csrf-token`, `x-user-token` and `x-client-secret`, and `user_token`
  and `device_token`. They were recorded in clear in URLs, redirect headers and captured forms. The README lists them all.
* Redact credentials that were recorded in clear: those of a URL embedded in the endpoint path (image and CORS proxies),
  headers such as `JWT`, `User-Token`, `Device-Token`, `FCM-Token`, `Secret-Key` and `OTP`, parameters such as
  `access_key`, `app_secret`, `auth_code` and `x-rapidapi-key`, logins in URLs with escaped slashes (`https:\/\/`), names
  with invisible characters, and a login that the end of a response preview cuts.
* What a `transform` returns is redacted again: headers, URL parameters and
  form fields.
* A cancelled request is marked as such and is no `ApiError`. Reports carry the declared body sizes. A request that
  outlives its session is not recorded in the next one. A request with a body no longer counts for `ExcessiveApiCalls`.
* A captured URL-encoded response body with a private field name (`access_token=...`, which GitHub's OAuth token
  endpoint sends by default) is left out of API reports. It was recorded unredacted with `captureResponseBody`. A form response that a custom transformer decoded to an object is recorded
  without its body.
* Redact more credential headers, URL parameters and form fields by default, now also `otp`, `otp_code` and
  `one_time_password`; the README lists them. Nested names such as `card[number]` count as `card_number`.

## 0.3.0

* Redact a parameter name with whitespace at either end (`& token=`, `?token%20=`) and a name after an HTML-escaped
  ampersand (`&amp;access_token=`, also `&#38;` and `&#x26;`) like the name itself, in the query, in URLs in headers
  and in form bodies. The default `auth` is redacted after `amp;` too, while `auth.user` and `auth[public]` stay
  visible. Names are recorded as written, and skipping still wins.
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
* The core SDK reads a `Content-Type` value with a long run of spaces inside in linear time.
* Redact more header names by default: the token names with an underscore or without a separator
  (`access_token`, `accesstoken`, `refresh_token`, `id_token`, `auth_token`, `api_token`, `session_token`,
  `private_token` and their joined forms), `api_key`, `password`, `client_secret`, `clientsecret`, `client-secret`,
  `X-Client-Secret`, `X-IBM-Client-Secret`, `X-Auth-Key` and `X-RapidAPI-Key`. Client IDs stay visible.
* `RequestOptions.retrecIgnoreExcessiveApiCalls()` copies `extra` as `retrecIgnoreApiError()` does, so it works on a
  const map and no longer marks other requests that share the map.
* Use `options.retrecIgnoreApiError()` or the interceptor’s `ignoreApiError` predicate to suppress
  the `ApiError` UX event while keeping the request in the replay. The result is sent as
  `RetrecApiRequest.ignoreApiErrorEvent`; a transform can return `report.withIgnoreApiErrorEvent()`. Requires an
  updated Android bridge.
* Protect credentials in a redirect split across query entries even when the login separator or URL prefix
  is encoded. Redact additional dedicated headers and URL parameters by default, including `Private-Token`,
  `X-Parse-Session-Token`, `X-Hasura-Admin-Secret`, `api_token`, `reset_password_token` and `new_password`.
* The core SDK now protects redirect logins when decoding an escaped `@` also introduces Unicode whitespace
  or another separator inside the login. This covers query keys, values and recorded headers.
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
  and `sig` to `redactedUrlParameters` if your app uses them. An app-specific secret in an endpoint path needs a
  `transform` that rewrites it or drops the report.
* Network reports now redact the Firebase App Check header `X-Firebase-AppCheck`, the FCM registration token header
  `Firebase-Instance-ID-Token` of callable functions and the Firebase Realtime Database REST `auth` query parameter,
  also in nested redirects and header URLs. The request goes out unchanged. The default
  `auth` matches only a whole name, so `auth.user` and `auth[public]` stay visible. An `auth` added to
  `redactedUrlParameters` or `skippedUrlParameters` still matches parts of bracketed and dotted names.
* Network reports now redact the default OAuth 2 names and `code_verifier` also in camelCase and kebab-case
  (`accessToken`, `refresh-token`, `idToken`, `clientSecret`, `codeVerifier`), the Firebase email action code
  `oobCode` and the `X-Api-Token` and `X-Session-Token` headers, also as parts of bracketed and dotted names
  (`auth.idToken`, and `auth[idToken]` from a nested Dio query map) and in header URLs. The OpenID Connect logout
  `id_token_hint` and the Stripe `payment_intent_client_secret` and `setup_intent_client_secret` are also redacted by
  default in URLs and redirects. A query key that holds a URL,
  as when a whole URL is the request query (`?https://host/cb?token=...`), now takes the rule of each name after a
  `?`, `&` or `#` in it: the token is redacted, or the entry left out when a name in it is skipped. The request and
  response pass unchanged.
* If a header conversion, the app's error handler or the interceptor's `transform` getter stops recording
  while a report is being prepared, the interceptor skips the transform callback.
* When recording ends through `Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop, the interceptor now
  immediately releases its request body snapshots, even for requests that never complete.
* The Flutter minimum is now 3.47.0, the first stable release with Dart 3.13, which the packages already required
  (`sdk: ^3.13.0`): with the earlier `flutter: '>=3.38.0'` they did not resolve on Flutter 3.38 to 3.44.
* A `transform` callback that stops recording no longer has its result passed to the `report` callback.
* An http(s) URL with an empty path is recorded with the path `/` (`https://api.example.com/`), as the Android
  interceptor records it.
* Documented that a client whose transformer serialises request data differently (a `SyncTransformer` with its own
  `jsonEncodeCallback`, a custom `Transformer`) must leave request body capture off: the interceptor records the data
  as Dio's default transformer would send it and cannot see the Dio's transformer.
* Every header value that contains `=` is checked for URL parameter names: the text after its first `?`, `&` or `#` is
  split into parameters at `&` and `#` (a `Location` or `Referer` query or fragment, joined header fields); a redacted
  name's value is replaced by `<redacted>` up to the next `&` or `#`, a skipped name's parameter is dropped, and a name
  whose percent escapes do not decode as UTF-8 is redacted. Only a kept parameter is checked again after a literal `?`
  in it (an unencoded nested URL). The text before the first delimiter is kept unchanged, and a value without any `=` is
  kept as it is, also when it holds a bare redacted or skipped name. It masks at least what the Android interceptor
  masks in header values. ASCII parameter and header names match case-insensitively as on Android.
* When an error type is recorded, an error whose `DioException.error` is not an `Exception` or `Error` (the rejected
  certificate of a `badCertificate` error, a String) is recorded with the runtime type of the `DioException` itself
  (`DioException` or its subclass) instead of that object's type.
* `previewDecompressedGzipResponses` (off by default): a `gzip` response records no body unless it is set. Set it only
  when the adapter decompresses gzip and no custom transformer or decoder hands the app still-compressed data; a whole
  `gzip` response (not a range) is then previewed when there is no custom `responseDecoder` and its data is a decoded
  JSON `Map`, a `List` that is not a `List<int>`, a `String` (also a decoded bare JSON string) not starting with U+001F,
  or, with `ResponseType.bytes`, a byte list not starting with 0x1F; numbers, booleans and `null` give no preview.
  Outside `ResponseType.bytes` a runtime `List<int>` gives no preview, also when it is a decoded JSON array of integers.
* In `ResponseType.bytes` a response is previewed only when its data is a byte list, decoded as bytes: a `List<int>`
  that an earlier interceptor made is no longer recorded as a list of numbers.
* A response with two `Content-Type` values is recorded; it is previewed only when all values are textual.
* A request whose query has a percent escape that is not UTF-8 is recorded without URL parameters and marked truncated,
  instead of not at all.
* A request whose URL cannot be parsed is recorded with the endpoint `<invalid URL>`, its method and its error type
  only, instead of not at all; when only the endpoint cannot be formatted (a port too large for an `int`), just the
  endpoint is `<invalid URL>`.
* The interceptor keeps its per-request state outside the request options: the app's `extra` map is no longer replaced
  or written. An options object used for overlapping requests, whose route changed while a request of it was pending,
  sent while no session recorded, or sent with data or headers this interceptor could not read while taking its snapshot
  before sending (with request body capture on; that exchange included), is recorded with the endpoint and method only
  (and the error type) for as long as it is reused; with more than eight pending fetches of one options object (the
  snapshot limit) exchanges can go unreported. A recorded response rejected with the same response is recorded once. A
  response is attributed to the request it was first seen with: a response or error that carries it for another request,
  also after reassigning its `requestOptions`, records that request without the response. This includes a response
  first seen in an error recorded as a cancellation (an HTTP error that reaches the interceptor after its token was
  cancelled), and its `Headers` and `ResponseBody`.
* Requests cancelled by one shared `CancelToken`, or sent with `dio.fetch` and cancelled, are recorded with the error
  `DioException` instead of the type of the app's cancel reason, with their endpoint and method only, at the time the
  interceptor's `onError` observes the cancellation. An error that is a token's cancellation, or whose options identify
  a cancelled token (also a copy of it, or an HTTP error queued before it), is recorded as that cancellation for a
  pending request of the token; a cancel-type error for which no cancelled token is identified uses only a pending
  request of its own options. Attribution among requests sharing a token or an options object is best effort.
  Cancellation needs the token set on the options before the interceptor's `onRequest`.
* Documented which exchanges are not recorded because another interceptor completes them, by interceptor phase and
  placement, and how a token's cancellation is attributed.
* Recording no longer replaces the app's result. A response or error is now handed to Dio unchanged, exactly once,
  even when its objects cannot be read (a `Response` or `Headers` subclass whose getter throws) or a `transform` or
  `report` callback changes or disposes of them. A response whose `requestOptions` cannot be read completes no request:
  that request stays pending, as one that another interceptor completes does. A response whose data or `Headers` object
  cannot be read is left out of its request's report. When the status or header map of an exchange's own response
  cannot be read (or its body preview fails), the exchange is recorded with the endpoint and method only. The
  `ExcessiveApiCalls` call uses the values the report recorded.

## 0.2.0

* Request bodies are previewed in `onRequest`, as Dio's default transformer and encoding send them: data the app
  changes before the response is not recorded.
* A request with a custom `requestEncoder` records no request body unless its data is a `Uint8List`, which Dio sends
  unencoded.
* A request body without a textual content type is not recorded: Dio sends `Uint8List` data untyped unless the app
  sets one.
* Requests whose options have an unmodifiable `extra` map no longer fail while recording, and requests sharing one
  `extra` map are no longer recorded with each other's start time and body.
* Request data holding objects with `toJson` records no request body: the preview no longer converts them, so a
  `toJson` with side effects (a counter, a nonce) runs once, as without the interceptor.

## 0.1.0

* First release: `RetrecDioInterceptor` records Dio requests as Retrec API request events.
