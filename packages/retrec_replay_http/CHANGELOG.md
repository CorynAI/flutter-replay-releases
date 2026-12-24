## 1.0.3

* **Changed:** the package is now `retrec_replay_http` (`coryn_replay_http` before) and needs `retrec_replay` 1.0.3.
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
* A failed response selected for a body preview counts as an `ApiError` when its headers arrive, also when the app never
  reads the body.
* A captured URL-encoded response body with a private field name (`access_token=...`, which GitHub's OAuth token
  endpoint sends by default) is left out of API reports. It was recorded unredacted with `captureResponseBody`.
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
* `RetrecHttpClient` takes an optional `responseBuilder` (`RetrecResponseBuilder`). When a body preview replaces a
  response, it builds the inner client's own `StreamedResponse` subclass again from the original's fields and a stream
  of the original bytes, so a cast to that type and its own fields keep working. Without it, or when it returns `null`
  for a type it does not know, a previewed response is a plain `StreamedResponse` as before (still an
  `IOStreamedResponse` for one from `IOClient`). Returning the original keeps it and its body, and the exchange is
  reported at once without a response body. A builder that throws leaves the original response, unrecorded.
* Redact more header names by default: the token names with an underscore or without a separator
  (`access_token`, `accesstoken`, `refresh_token`, `id_token`, `auth_token`, `api_token`, `session_token`,
  `private_token` and their joined forms), `api_key`, `password`, `client_secret`, `clientsecret`, `client-secret`,
  `X-Client-Secret`, `X-IBM-Client-Secret`, `X-Auth-Key` and `X-RapidAPI-Key`. Client IDs stay visible.
* Use `request.retrecIgnoreApiError()` or the client’s `ignoreApiError` predicate to suppress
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
  (`auth.idToken`) and in header URLs. The OpenID Connect logout `id_token_hint` and the Stripe
  `payment_intent_client_secret` and `setup_intent_client_secret` are also redacted by default in URLs and
  redirects. A query key that holds a URL, as when a whole URL is the request query
  (`?https://host/cb?token=...`), now takes the rule of each name after a `?`, `&` or `#` in it: the token is
  redacted, or the entry left out when a name in it is skipped. The request and response pass unchanged.
* If a metadata getter throws or stops recording after the transport succeeds, the client returns
  the original response with the body unread. It drops the preview and skips the report and repeat-call
  notification. A preview reuses the response status and headers read for the report.
* The opt-in response preview now makes fewer byte copies. It is still protected against an inner client that reuses
  its chunk buffers.
* If a request getter or the client's `transform` getter stops recording while a report is being
  prepared, the client skips the transform callback.
* When recording ends through `Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop, the client now at once
  drops the request body of a request still waiting for its response, and a response preview with the URL, headers and
  request body kept for its report, also while the body is paused, quiet or unread. Before, the body stayed until the
  inner client answered, and the preview until the body's next chunk, end, error, cancellation or detach, or until the
  app let go of the response. Nothing was reported after the stop, before or now.
* An `ignoreExcessiveApiCalls` predicate, or the app's error handler for it, that stops recording no longer lets the
  client read or copy the request body; the request is still sent unchanged by the inner client.
* A subclass whose `ignoreExcessiveApiCalls` getter throws no longer makes the request fail before it reaches the inner
  client. The error is reported like a failing predicate, the call is left out of `ExcessiveApiCalls`, the request is
  sent unchanged and its in-flight UX tracking ends with it.
* The Flutter minimum is now 3.47.0, the first stable release with Dart 3.13, which the packages already required
  (`sdk: ^3.13.0`): with the earlier `flutter: '>=3.38.0'` they did not resolve on Flutter 3.38 to 3.44.
* Documented that response previews decode only Latin-1 and UTF-8: any other declared charset, or a Latin-1 alias
  Dart's `Encoding.getByName` does not know, is decoded as UTF-8.
* Every header value that contains `=` is checked for URL parameter names: the text after its first `?`, `&` or `#` is
  split into parameters at `&` and `#` (a `Location` or `Referer` query or fragment, joined header fields); a redacted
  name's value is replaced by `<redacted>` up to the next `&` or `#`, a skipped name's parameter is dropped, and a name
  whose percent escapes do not decode as UTF-8 is redacted. Only a kept parameter is checked again after a literal `?`
  in it (an unencoded nested URL). The text before the first delimiter is kept unchanged, and a value without any `=` is
  kept as it is, also when it holds a bare redacted or skipped name. It masks at least what the Android interceptor
  masks in header values. ASCII parameter and header names match case-insensitively as on Android.
* A whole `gzip` response that the inner client already decompressed (`IOClient` keeps the `Content-Encoding` header)
  is previewed; a body whose first byte is still 0x1F, the start of gzip data, and a range (status 206 or
  `Content-Range`) are not.
* Response headers that decide the preview (`Content-Type`, `Content-Encoding`, `Content-Range`) are read whatever the
  case of their names, every spelling an inner client keeps.
* A previewed `IOClient` response is still an `IOStreamedResponse`: its `detachSocket` detaches the original
  connection. A `101 Switching Protocols` response, or a 2xx response to `CONNECT`, is reported at once and returned
  unchanged.
* A response with several content types is previewed only when all are textual.
* A request whose query has a percent escape that is not UTF-8 is recorded without URL parameters and marked truncated,
  instead of not at all.
* A previewable response whose body the app listens to and cancels is reported without a response body when the
  cancellation triggers the report (package:http's `RetryClient` cancels every response it retries), marked truncated
  only when its metadata was cut; before, it was not reported at all. After the preview's copy of a chunk of that body
  failed, a cancellation still reports nothing. With `captureResponseBody: true`, a response selected for a preview
  whose body the app never listens to, or whose socket it detaches first, is still not reported.
* A `transform` callback that stops recording no longer has its result passed to the `report` callback.
* An http(s) URL with an empty path is recorded with the path `/` (`https://api.example.com/`), as the Android
  interceptor records it.
* A response preview is decoded with the media type's own `charset` parameter: a parameter whose name only ends in
  `charset` (`x-charset=latin1`), or `charset=` text inside another parameter's quoted value, no longer decides it.
* Documented that the request body is recorded before the inner client runs: a client whose request `finalize()` or
  inner client removes or rewrites fields must leave `captureRequestBody` off.

## 0.2.0

* A response chunk that the app changes in place no longer changes the recorded body preview.
* Response previews decode every Latin-1 charset name that `package:http` accepts (`latin1`, `ISO_8859-1`, `cp819`),
  not only `iso-8859-1`.
* Request headers are copied when the response arrives and response headers when they are received: headers the app
  changes afterwards (for example before reading a previewed body) no longer change the report. A request header
  changed while the response is pending is recorded as changed.

## 0.1.0

* First release: `RetrecHttpClient` records `package:http` requests as Retrec API request events.
