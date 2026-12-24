# retrec_replay_dio

Records [Dio](https://pub.dev/packages/dio) requests as Retrec API request events, redacting credentials as the Retrec
Android OkHttp interceptor does, with header values also checked for URL parameters. Needs
[`retrec_replay`](../retrec_replay).

Use the same release tag for both packages:

```yaml
dependencies:
  retrec_replay:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/retrec_replay
      ref: v1.0.3
  retrec_replay_dio:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/retrec_replay_dio
      ref: v1.0.3
```

```dart
final dio = Dio();
dio.interceptors.add(RetrecDioInterceptor()); // add it last
```

Added last, it takes the request body and start time after the other interceptors changed the request. It records an
exchange when its `onResponse` or `onError` runs. Dio skips the interceptors after one that completes an exchange, so
such an exchange is not recorded: one that an earlier interceptor completes in `onResponse` or `onError` with
`handler.resolve(response)` or `handler.reject(error)` (an error that a token-refresh or fallback interceptor resolves,
a response or error that it maps to another error), and, wherever this interceptor is, one that an interceptor completes
in `onRequest` (a cache). Where a handler's `resolve` or `reject` has the optional second argument, passing `true`
lets the following response or error interceptors run, and the exchange is then recorded like any other: an earlier
interceptor's `handler.reject(error, true)` in `onResponse`, or `handler.next(error)` in `onError` (which every
supported Dio version has), hands the error to this interceptor's `onError`, and an `onRequest` that runs after this
interceptor took its snapshot can call
`handler.resolve(response, true)` or `handler.reject(error, true)` and have the exchange recorded. A request that such
an interceptor sends again with `dio.fetch` passes through the interceptors again and is recorded as its own request,
unless an interceptor completes it before this one sees it. Dio still runs the later error interceptors for an error of
type `DioExceptionType.cancel`, even one an earlier interceptor rejects with the default arguments, so such an error
reaches this interceptor's `onError`; it is recorded only if it matches a pending request. Added before interceptors
that complete exchanges in `onResponse` or `onError`, it records those exchanges, but takes the request body and start
time before the interceptors after it change the request, and does not record a request whose options an interceptor
after it replaces (for example `handler.next(options.copyWith())`). An interceptor after it that changes the base URL,
path or method of the same options object before the exchange completes makes the exchange unrecorded; one that clears
its `data`, or replaces it with a different string or another object, gets it recorded without the request body: strings
are compared by content, byte arrays, maps and lists by live object identity. An options object used for overlapping
requests (sent again while a request of it is pending), whose route changed while a request of it was pending, sent
while no session recorded, or sent with data or headers this interceptor could not read while taking its snapshot before
sending (with request body capture on; that exchange included), is recorded with the endpoint and method only (and the
error type) from then on, for as long as it is reused, also for sequential retries: which request a completion of it
belongs to is not knowable. URL, query and request headers are read from the options when the exchange completes, so
values the app changes after sending are recorded as changed; a value that cannot be read then gets that exchange
recorded with endpoint and method only, without affecting later requests. A request whose URL cannot be parsed is
recorded with the endpoint `<invalid URL>`, its method and its error type only; when only the endpoint cannot be
formatted (a port too large for an `int`), just the endpoint is `<invalid URL>` and the rest of the report is recorded
as usual. When earlier interceptors can complete or reject exchanges without this interceptor seeing them, send retries
with fresh options (`options.copyWith()`): a reused options object is matched by base URL, path and method only, and its
saved request body is recorded only while its data is still the same object, also when that object is changed in place.
At most eight request snapshots are kept per options object, the oldest dropped first; which of more than eight
concurrent exchanges of one options object goes unrecorded depends on their completion order. A recorded response that a
later interceptor rejects to the error interceptors is recorded once only when the error carries that same response: a
rejection without it is recorded as the error of another pending request of the same options, if there is one. Apart
from cancellations (below), an error another interceptor forwards is recorded for its request only when it keeps that
request's options object, not a copy (`copyWith`). A response is attributed to the request it was first seen with: an
interceptor that hands it to another request (reassigning its `requestOptions`) gets that request recorded without the
response. A response object this interceptor never saw before is recorded as Dio presents it, unless it carries the
`Headers` object (or, for a stream, the `ResponseBody`) of a response first seen with another request: then its request
is recorded without it. This includes a response first seen in an error recorded as a cancellation (an HTTP error that
reaches this interceptor after its token was cancelled), and its parts. Interceptors that fabricate or re-point
responses are the app's responsibility.

A request cancelled with a `CancelToken` is recorded with its endpoint and method only, with the error `DioException`,
at the time this interceptor's `onError` observes the cancellation (two reports of one shared cancellation can carry
different times). An error that is a token's cancellation, or whose options identify a cancelled token (also a copy of
the cancellation, or an HTTP error queued before it), is recorded as that cancellation for a pending request of the
token; a cancel-type error for which no cancelled token is identified uses only a pending request of its own options.
Dio gives every request a token cancels the same exception, which names one of them or none, so attribution among
requests sharing a token or an options object is best effort, and cancellation reports carry the endpoint and method
only. A request sent with the token whose exchange an earlier interceptor completed (not recorded) stays pending, so a
cancellation can be recorded for it instead of for a cancelled request, and a cancelled request then goes unrecorded.
Cancellation is recorded only for a token set on the options before this interceptor's `onRequest`: add it after
interceptors that assign or replace `options.cancelToken`.

To suppress the `ApiError` UX issue for a request, mark its options. Dio still delivers the same response or exception.

```dart
await dio.get<void>(
  'https://api.example.com/optional-profile',
  options: Options().retrecIgnoreApiError(),
);
```

The interceptor's `ignoreApiError` predicate callback applies to requests without a marker. Passing `false` to
`retrecIgnoreApiError(false)` overrides that predicate for one request. The resolved result is sent as the Boolean
`RetrecApiRequest.ignoreApiErrorEvent`. A transform can also opt out by returning
`report.withIgnoreApiErrorEvent()`, for example only on an expected 404. Returning a replacement report
keeps an existing request opt-out. The SDK still records the request, including its response code or error.
Without an opt-out, a real 404 still counts as an `ApiError` even though its report's `error` is `null`.
Recording, front screen and request exclusions combine with OR. An explicit `false` cannot undo
`RetrecRecordingUxIssue.apiError` on the recording or on the front screen.

On Android versions with the UX bridge, returning `null` from `transform` also skips the request fingerprint used
for `ExcessiveApiCalls`. A returned report with `ignoreExcessiveApiCalls: true` still records the API request and
skips its fingerprint. If the ignore predicate throws, the SDK skips the fingerprint and keeps normal API
reporting. For eligible requests, the fingerprint uses the original URL and headers, even after a transform.
A random key limits matching to the current Dart isolate. In-flight tracking for spinners is independent.

Credentials in standard authentication and cookie headers and common secret URL parameters are always redacted (or left
out when you skip them) (`RetrecApiRequestBuilder.defaultRedactedHeaders` and `defaultRedactedUrlParameters`); no option
lets the value of a default name through. Add your own names with `redactedHeaders`, `skippedHeaders`,
`redactedUrlParameters` and `skippedUrlParameters`, or rewrite or drop the redacted report with `transform` (what it
returns is redacted again). The builder strips URL user information from header values and decoded
query values. It checks both for literal URL parameters, including `refresh_token`, `id_token` and `client_secret`.
It also checks nested assignments such as `?return=access_token=...`, the first name-value pair in a
decoded query entry and up to two further encodings of a parameter name. It omits query keys that
contain embedded credentials and marks the report as truncated.
Bracketed names, as Dio writes nested query maps and lists (`accounts[0][password]`, `filters[email]`, and `token[]`
with `ListFormat.multiCompatible`), and dotted key paths, as `qs` with `allowDots` and Spring binding write them
(`auth.password`, `items.0.token`), also take the rule of each part between brackets or dots, in the query, in header
values and in nested forms, also when encoded (`client%5Baccess_token%5D`): a skipped part leaves the parameter out,
otherwise a redacted part redacts it. With `skippedUrlParameters: {'email'}`, `filters[email]` and `user.email` are
left out and `filters[page]` kept; `sort[key]` and `sort.key` are redacted like `key`. Dots do not split a name
containing `/`, `:` or `@`. A name you configure with brackets or dots matches only that whole name. The default `auth`
(below) also matches only a whole name, so `auth.user` and `auth[public]` stay visible; an `auth` you add to
`redactedUrlParameters` or `skippedUrlParameters` also matches parts, like any name you configure. A name also takes
the rule of the name without whitespace at either end (`& token=`, `?token%20=`) and of each part after a `;`, and the
text after its last `;` counts as a whole name: an HTML-escaped ampersand (`&amp;token=`, `&#38;token=`) leaves the
name `amp;token`, which is redacted like `token`, and `amp;auth` is redacted like `auth`. Names are recorded as
written. In the request URL's query, user information is also looked for before decoding, so a raw redirect such as
`?next=https://user:p%2Fss@host/cb` records `https://host/cb`; a URL with an address in its path, such as
`https://host/u/me@example.com`, is kept. User information is also removed when an unescaped `/`, `?` or `#` in the
password leaves a port that is not a number (`https://user:p/ss@host/cb`), and when a raw `&` in the password splits
the query (`?next=https://user:p&ss@host/cb`, which also marks the report truncated). A redirect written into the
query without escaping has its parameters checked before the query is decoded. In `?next=/cb?password=a%23b` the
whole password `a#b` is redacted. A query key that holds a URL, as when a whole URL is the query
(`?https://host/cb?token=...` has the key `https://host/cb?token`), also takes the rule of each name after a `?`, `&`
or `#` in it, and a skipped name wins. URLs with ambiguous or mixed separators may be masked conservatively. A simple
query such as `?token=abc&page=2` keeps the public `page=2`.

A split login can include an encoded separator, as in `?next=https://user:p&ss%40host/cb`. If a value could
continue a password, the SDK can drop a neighboring field such as an email address and mark the report truncated.
If an unusual encoder separately escapes the digits of a percent escape, the SDK drops all query parameters
and marks the report truncated. Encode each redirect as one query value. Avoid placing credentials in URLs
even when the replay masks them.

The builder masks `X-Authorization`, `Private-Token`, `X-Parse-Session-Token`, `X-Hasura-Admin-Secret`,
`X-Functions-Key`, `X-Algolia-API-Key`, `X-Shopify-Access-Token`, `X-Client-Secret`, `X-IBM-Client-Secret`,
`X-Auth-Key` and `X-RapidAPI-Key` headers. It also masks headers named like the token parameters with an underscore
or without a separator (`access_token`, `accesstoken`, `refresh_token`, `id_token`, `auth_token`, `api_token`,
`session_token`, `private_token` and their joined forms), and `api_key`, `password`, `client_secret`, `clientsecret`
and `client-secret`. Client IDs such as `client_id` and `X-Client-Id` stay visible. The URL parameter defaults cover
`api_token`, `auth_token`, `session_token`, `private_token`, `reset_password_token`, `confirmation_token`,
`unlock_token`, `invitation_token` and `new_password`, and the companions of password change and sign-up forms
`current_password`, `old_password`, `password_confirmation`, `confirm_password`, `password_confirm` and
`new_password_confirmation`, including camelCase and kebab-case versions. Like the other names they also match as a
part of a nested name, so `user[password_confirmation]` (a Dio query map `{'user': {'password_confirmation': ...}}`)
in a query, a redirect or a URL in a header is redacted like `user[password]`, while names such as
`password_changed_at` stay visible. Django's paired fields `password1`, `password2`, `new_password1` and
`new_password2` (also `newPassword1`, `new-password1` and their `2` forms) are redacted too, also in a captured
sign-up or password change form body; other numbered names such as `password3` stay visible.

The builder also masks the `Token`, `X-Token`, `X-Auth-Token`, `Auth-Token`, `X-Access-Token`, `access-token`,
`X-Api-Token`, `Api-Token`, `X-Session-Token`, `Session-Token`, `X-Refresh-Token`, `Refresh-Token`, `X-Id-Token`,
`Id-Token`, `Api-Key`, `apikey`, `Ocp-Apim-Subscription-Key`, `X-CSRF-Token`, `X-XSRF-Token`,
`X-CSRFToken`, `X-Firebase-AppCheck` (a Firebase App Check token sent to your own backend),
`Firebase-Instance-ID-Token` (the FCM registration token a Firebase callable function request may carry),
`X-Amz-Security-Token`, `X-Amz-S3session-Token` and `X-Goog-Api-Key` headers and customer-provided encryption key
headers for S3 and Google Cloud Storage, including copy requests. It redacts the OAuth 2 names and `code_verifier`
also in camelCase and kebab-case (`accessToken`, `refresh-token`, `idToken`, `clientSecret`, `codeVerifier`),
the OpenID Connect logout `id_token_hint`, the `payment_intent_client_secret` and `setup_intent_client_secret` of
Stripe return links, `oobCode` (a Firebase email action code), `api-key`, `subscription-key`, the
OAuth 1.0a `oauth_token`, `oauth_token_secret`, `oauth_signature` and `oauth_verifier`, the PKCE `code_verifier`,
`X-Amz-Signature`, `X-Amz-Security-Token`, `X-Amz-S3session-Token`, `X-Goog-Signature` and `X-Goog-Api-Key` in the
query and in URLs in headers such as `Location`, and also `auth`, the ID token of Firebase Realtime Database REST
requests. As on Android it also redacts `code` (an OAuth authorization code), `pin`, `sig` and `signature` (Azure's and
CloudFront's signatures) and the signing identities `X-Amz-Credential` and `X-Goog-Credential`. OAuth consumer keys,
nonces and timestamps, PKCE challenges, expiry fields and the Stripe `payment_intent` and `setup_intent` IDs remain
visible, and so does `X-Session-Id`. A default name matches with other or no `_` and `-`; a name you add matches as
written, apart from case.

The header defaults also cover other spellings of the API key, token and client secret headers (`X-ApiKey`,
`x_api_key`, `X-AuthToken`, `x_auth_token`, `X-AccessToken`, `x_access_token`, and likewise `X-RefreshToken`,
`X-IdToken`, `X-ApiToken`, `X-SessionToken`, `X-PrivateToken` and `X-ClientSecret` with their `x_` forms such as
`x_refresh_token`), `X-Private-Token`, `Authentication`, `CSRF-Token`, `XSRF-TOKEN`, `X-JWT`, `X-User-Token`, `X-Api-Secret`, `X-Secret-Key`, `X-Vault-Token`, `X-Amz-Access-Token`,
`DD-API-KEY` and `xi-api-key`. The URL parameter defaults also cover `x-api-key` (also `x_api_key`, `x-apikey` and
`xapikey`), `client_assertion`, `assertion`, `subject_token`, `actor_token`, `device_code`, `jwt`, `pwd`, `passwd`,
`passphrase`, `secret_key`, `api_secret`, `private_key`, `reset_token`, `verification_token`, `confirm_new_password`,
`new_password_confirm`, `repeat_password`, `password_repeat` and `user_password`, each name with an underscore also in
camelCase and kebab-case. `user_code` (shown on
screen in the device flow), `grant_type`, `token_type`, `client_assertion_type`, `subject_token_type`,
`actor_token_type`, `client_id`, `session_id`, `sid`, `kid`, `key_id` and `X-Amz-Date` stay visible.

The defaults also cover credentials that gateways, identity proxies and hosted services put in headers:
`X-Original-Authorization`, `X-Forwarded-Authorization`, `X-Forwarded-Access-Token`, `Bearer`, `X-Bearer-Token`,
`Bearer-Token`, `X-Firebase-Auth`, `DPoP`, `X-Password`, `Set-Cookie2`, `X-Security-Token`, `X-GitHub-Token`,
`X-Figma-Token`, `X-Plex-Token`, `JOB-TOKEN`, `X-Shopify-Storefront-Access-Token`, `X-Amzn-Oidc-Accesstoken`,
`X-Amzn-Oidc-Data`, `X-Goog-IAP-JWT-Assertion`, `CF-Access-Client-Secret`, `CF-Access-Jwt-Assertion`,
`X-Appwrite-Key`, `X-Appwrite-JWT`, `X-Appwrite-Session`, `X-Parse-Master-Key` and `X-Parse-REST-API-Key`. In URLs and
forms they cover `authorization`, `bearer`, `bearer_token`, `csrf_token`, `xsrf_token`, `_csrf`,
`csrfmiddlewaretoken`, `authenticity_token`, `magic_token`, `invite_token`, `personal_access_token`, `logout_token`,
`fcm_token`, `registration_token`, `passcode`, `card_number`, `credit_card_number`, `cc_number`, `cvv`, `cvc`, `ssn`,
the one-time login codes `otp`,
`otp_code` and `one_time_password`, `SAMLResponse`, `PHPSESSID` and `JSESSIONID`, each name with an underscore between
words also in camelCase and kebab-case. `bearer` matches only as a whole name, not in `network.bearer`. The generic
`pass` and `ticket` stay visible.

Some APIs take a credential header as a parameter too. The URL and form defaults therefore also cover
`x-access-token`, `x-auth-token`, `x-token`, `x-csrf-token`, `x-xsrf-token`, `x-refresh-token`, `x-id-token`,
`x-session-token`, `x-api-token`, `x-private-token`, `x-bearer-token`, `x-user-token`, `x-jwt`, `x-client-secret`,
`x-api-secret`, `x-secret-key`, `x-password`, `x-authorization`, `x-plex-token` and `x-algolia-api-key`, and every other
default header name except `bearer`, which matches only as a whole name. They also cover `user_token`, `device_token`,
`push_token`, `token_secret`, `access_key`, `secret_access_key`, `auth_key`, `app_secret`, `consumer_secret`,
`rapidapi-key`, `j_password`, `login_password`, `__RequestVerificationToken`, `auth_code`, `authorization_code`,
`verification_code`, `sms_code`, `mfa_code`, `totp`, `security_code` and `cvv2`. The header defaults in turn
cover `JWT`, `User-Token`, `Device-Token`, `FCM-Token`, `Push-Token`, `Registration-Token`, `Personal-Access-Token`,
`Reset-Token`, `Verification-Token`, `Secret-Key`, `Api-Secret`, `App-Secret`, `Private-Key`, `Passphrase`, `Passwd`,
`Passcode` and `OTP`.

A URL or an escaped query inside the endpoint path, as image and CORS proxies take it, is cut to `<redacted>` from where
it starts if it holds a login or a redacted or skipped parameter, or
cannot be decoded. Any other path is recorded as sent.

Any redacted or skipped name also matches two neighbouring parts of a nested name: `card[number]` and
`payment[card][number]` count as `card_number`, while `number` alone stays visible.

For schemes with other generic parameter names, such as CloudFront's `Policy`, add those names to
`redactedUrlParameters`. An app-specific secret in an endpoint path needs a
`transform` that rewrites it or drops the report. So does a session ID written as a path parameter
(`/home;jsessionid=...`), in the endpoint and in redirect headers: the parameter names only cover the query and forms.
Include redirect headers in that review. For GraphQL GET
requests with sensitive JSON in `variables`, add `variables` to `skippedUrlParameters`. Leave body capture off
for login, token exchange and password reset requests and responses.

The builder checks encoded redirects in up to two extra decoding passes and redacts the entire value if it finds
credentials, skipped parameters, malformed encoding or deeper nesting. Skip or redact enclosing names for sensitive
paths. A captured `application/x-www-form-urlencoded` request or response body (a `String` or bytes) gets the URL
parameter rules field by field: a redacted field keeps its name and loses its value, a skipped one is left out, and a
field whose value holds a login or a nested private parameter, or whose name has malformed escapes, loses its whole
value. A body whose login runs across several fields is left out whole, and a response preview cut inside a field name
leaves that field out. A form response that a custom transformer decoded to an object is recorded without its body. A
request's `Content-Type` is checked both before the body is kept and when the exchange completes, so a later
interceptor that changes or removes that header cannot get a private field recorded. JSON and any other body are
recorded as captured. What `transform` returns gets the same rules again, but its `endpoint` and `error` are recorded
as returned, and a form body only gets them while the headers keep its `Content-Type`. A cancelled request is marked as
such and is no `ApiError`. A request with a body is never counted for `ExcessiveApiCalls`, because its body is not
compared. A `RetrecApiRequest` passed to `Retrec.addApiRequest` by hand bypasses the builder's redaction; the native
recorder still applies its size limits. Bodies are opt-in (`captureRequestBody`, `captureResponseBody`) and recorded
only when textual: a request body only when at most 8,192 UTF-16 code units, otherwise not at all, and a response body
up to its first 8,192 UTF-16 code units, marked truncated when longer; streamed responses are never read. A `gzip`
response records no body, because an interceptor cannot see whether a custom Dio `Transformer` or `responseDecoder`
handed the app still-compressed data in another form. Set `previewDecompressedGzipResponses` only when the adapter
decompresses gzip (the default adapter does) and no custom transformer or decoder hands the app still-compressed data;
a whole `gzip` response (not a range) is then previewed when there is no custom `responseDecoder` and its data is a
decoded JSON `Map`, a `List` that is not a `List<int>`, a `String` (also a decoded bare JSON string) not starting with
U+001F, or, with `ResponseType.bytes`, a byte list not starting with 0x1F; numbers, booleans and `null` give no
preview. With `ResponseType.bytes` any `List<int>` is decoded as UTF-8; outside it, without `gzip`, a `Uint8List` is
decoded as UTF-8 and another `List<int>` is recorded as a JSON array. Objects with `toJson` are never converted: Dio
converts them when it sends, and a second conversion could change what it sends. So request data holding such an object
records no request body, and response data holding one records no response body unless the preview is full before the
object is reached (then the text before it, marked truncated). A request body is previewed as Dio's default transformer
and encoding send it: with a custom `requestEncoder` only `Uint8List` data, which Dio sends as is, is recorded. An
interceptor cannot see the Dio's transformer, so a client whose transformer serialises request data differently (a
`SyncTransformer` with its own `jsonEncodeCallback`, or a custom `Transformer` that drops or rewrites fields) can have
fields recorded that it never sends: such clients must leave request body capture off. With request body capture on,
the request data, its collections and its `Content-Type` and `Content-Encoding` header values are read through their
standard interfaces (`List` and `Map` access, `toString()`) before Dio sends them; objects whose accessors throw, have
side effects or return a different value on each read are not supported with capture on. Without it the request data is
read only to see whether there is any, and only when Dio declared no length for it (a stream or no data). When
recording ends through `Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop, the interceptor immediately
releases its request body snapshots, even for requests that never complete. The app keeps its original data and can
still complete or cancel the requests. The `report` and `transform` callbacks must not cancel, pause or otherwise drive
the request or response they are called for. UI hiding does not mask these fields. Nothing is recorded while no session
records.
