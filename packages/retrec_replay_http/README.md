# retrec_replay_http

Records [`package:http`](https://pub.dev/packages/http) requests as Retrec API request events, redacting credentials as
the Retrec Android OkHttp interceptor does, with header values also checked for URL parameters. Needs
[`retrec_replay`](../retrec_replay).

Use the same release tag for both packages:

```yaml
dependencies:
  retrec_replay:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/retrec_replay
      ref: v1.0.3
  retrec_replay_http:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/retrec_replay_http
      ref: v1.0.3
```

```dart
final client = RetrecHttpClient(); // wraps http.Client(), or pass inner: yourClient
final response = await client.get(Uri.parse('https://api.example.com/items'));
```

To suppress the `ApiError` UX issue for a request, mark it before sending.

```dart
final request = http.Request('GET', Uri.parse('https://api.example.com/optional-profile'))
  ..retrecIgnoreApiError();
final response = await http.Response.fromStream(await client.send(request));
```

The client's `ignoreApiError` predicate callback applies to requests without a marker. Passing `false` to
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
The fingerprint is computed at the response headers. When a transform is present, it is sent only with the report,
including any body preview. For the default unfiltered client, repeat-call tracking still runs at the response
headers even if the body stays unread.

Credentials in standard authentication and cookie headers and common secret URL parameters are always redacted (or left
out when you skip them) (`RetrecApiRequestBuilder.defaultRedactedHeaders` and `defaultRedactedUrlParameters`); no option
lets the value of a default name through. Add your own names with `redactedHeaders`, `skippedHeaders`,
`redactedUrlParameters` and `skippedUrlParameters`, or rewrite or drop the redacted report with `transform` (what it
returns is redacted again). The builder strips URL user information from header values and decoded
query values. It checks both for literal URL parameters, including `refresh_token`, `id_token` and `client_secret`.
It also checks nested assignments such as `?return=access_token=...`, the first name-value pair in a
decoded query entry and up to two further encodings of a parameter name. It omits query keys that
contain embedded credentials and marks the report as truncated.
Bracketed names, the nested forms of PHP, Rails and `qs` (`accounts[0][password]`, `filters[email]`, `token[]`), and
dotted key paths, as `qs` with `allowDots` and Spring binding write them (`auth.password`, `items.0.token`), also
take the rule of each part between brackets or dots, in the query, in header values and in nested forms, also when
encoded (`client%5Baccess_token%5D`, as `Uri.https` writes them): a skipped part leaves the parameter out, otherwise a
redacted part redacts it. With `skippedUrlParameters: {'email'}`, `filters[email]` and `user.email` are left out and
`filters[page]` kept; `sort[key]` and `sort.key` are redacted like `key`. Dots do not split a name containing `/`, `:`
or `@`. A name you configure with brackets or dots matches only that whole name. The default `auth` (below) also
matches only a whole name, so `auth.user` and `auth[public]` stay visible; an `auth` you add to `redactedUrlParameters`
or `skippedUrlParameters` also matches parts, like any name you configure. A name also takes the rule of the name
without whitespace at either end (`& token=`, `?token%20=`) and of each part after a `;`, and the text after its last
`;` counts as a whole name: an HTML-escaped ampersand (`&amp;token=`, `&#38;token=`) leaves the name `amp;token`, which
is redacted like `token`, and `amp;auth` is redacted like `auth`. Names are recorded as written. In the request URL's
query, user information is also looked for before decoding, so a raw redirect such as
`?next=https://user:p%2Fss@host/cb` records `https://host/cb`; a URL with an address in its path, such as
`https://host/u/me@example.com`, is kept. User
information is also removed when an unescaped `/`, `?` or `#` in the password leaves a port that is not a number
(`https://user:p/ss@host/cb`), and when a raw `&` in the password splits the query
(`?next=https://user:p&ss@host/cb`, which also marks the report truncated). A redirect written into the query without
escaping has its parameters checked before the query is decoded. In `?next=/cb?password=a%23b` the whole password
`a#b` is redacted. A query key that holds a URL, as when a whole URL is the query (`?https://host/cb?token=...` has
the key `https://host/cb?token`), also takes the rule of each name after a `?`, `&` or `#` in it, and a skipped name
wins. URLs with ambiguous or mixed separators may be masked conservatively. A simple query such as
`?token=abc&page=2` keeps the public `page=2`.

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
part of a nested name, so `user[password_confirmation]` in a query, a redirect or a URL in a header is redacted like
`user[password]`, while names such as `password_changed_at` stay visible. Django's paired fields `password1`,
`password2`, `new_password1` and `new_password2` (also `newPassword1`, `new-password1` and their `2` forms) are
redacted too, also in a captured sign-up or password change form body; other numbered names such as
`password3` stay visible.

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
paths. A captured `application/x-www-form-urlencoded` request or response body gets the URL parameter rules field by
field: a redacted field keeps its name and loses its value, a skipped one is left out, and a field whose value holds a
login or a nested private parameter, or whose name has malformed escapes, loses its whole value. A body whose login
runs across several fields is left out whole, and a response preview cut inside a field name leaves that field out. A
request's `Content-Type` is checked both before the body is kept and when the report is built, so an inner client that
changes or removes that header cannot get a private field recorded. JSON and any other body are recorded as captured.
What `transform` returns gets the same rules again, but its `endpoint` and `error` are recorded as returned, and a form
body only gets them while the headers keep its `Content-Type`. A request aborted through `http.Abortable` is marked as
cancelled and is no `ApiError`. A request with a body is never counted for `ExcessiveApiCalls`, because its body is not
compared. A failed response selected for a body preview counts as an `ApiError` when its headers arrive, also when the
app never reads the body, unless the client has a `transform`, a `report` or a subclass, or the native SDK is older. A
request counts as running until its response headers arrive, while the Android interceptor counts it until the body is
read. A `RetrecApiRequest` passed to `Retrec.addApiRequest` by hand bypasses the builder's redaction; the native
recorder still applies its size limits. Request headers are copied when the response arrives. Bodies are opt-in
(`captureRequestBody`, `captureResponseBody`); a response is reported when the inner client returns it, unless it is
selected for a body preview. Request bodies are recorded only for `http.Request` with a textual content type and at
most 8,192 UTF-16 code units; a response preview records up to 8,192 UTF-16 code units, decoded from at most the first
32,768 bytes the app consumes (as Latin-1 when the content type's first `charset` parameter names Latin-1 in a form
Dart's `Encoding.getByName` knows, otherwise as UTF-8, so a body in another charset such as UTF-16 or Windows-1252 gets
a garbled preview), and the report is emitted when those bytes are collected or the body completes or fails, whichever
comes first, or, for an eligible whole `gzip` response, at its first non-empty chunk when that still starts with 0x1F
(without a preview), so leave `captureResponseBody` off for streams. A body the app listens to and cancels before then
is reported without a response body when the cancellation triggers the report (package:http's `RetryClient` cancels the
responses it retries), unless the preview's copy of a chunk of that body failed: then a cancellation reports nothing,
as before. Such a report is marked truncated only when its metadata was cut. A response selected for a preview whose
body the app never listens to, or whose socket it detaches first, is not reported. A whole `gzip` response (not a
range) that the inner client already decompressed (`IOClient` does) is previewed; one whose first byte is still 0x1F,
the start of gzip data, is not. A `101 Switching Protocols` response, or a 2xx response to `CONNECT`, is reported at
once and returned unchanged. A previewed `IOClient` response is still an `IOStreamedResponse`, and its `detachSocket`
detaches the original connection. Any other `StreamedResponse` subclass that the inner client returns is replaced by a
plain `StreamedResponse` with the same fields and final URL when its body is previewed, so a cast to that subclass
fails and its own fields and methods are gone, unless a `responseBuilder` builds it again:

```dart
final client = RetrecHttpClient(
  inner: platformClient,
  captureResponseBody: true,
  // Only for a previewed body: the app's own type again, made from the original's fields and the given stream.
  responseBuilder: (original, stream) => original is PlatformResponse
      ? PlatformResponse(
          stream,
          original.statusCode,
          channel: original.channel,
          request: original.request,
          headers: original.headers,
          contentLength: original.contentLength,
          reasonPhrase: original.reasonPhrase,
        )
      : null, // A type it does not know: the client's own previewed response.
);
```

The builder is called only when a body is previewed: with `captureResponseBody` on, for a previewable body, while a
session records. It gets the inner client's response as it returned it, never what the report records, and a stream of
the original bytes that the client copies for the preview as the app reads them. Build the response around that stream,
which the app listens to once through the returned response, and never read `original.stream`, which the stream
already reads. Returning `original` itself keeps that response and its body unchanged; the exchange is then reported at
once, without a response body. A builder that throws makes the client return `original`, unrecorded, and report the
error once to `FlutterError.reportError`; one that listened to the stream before throwing has taken that body, which the
app can then no longer read. An `IOStreamedResponse` subclass that the builder returns detaches the socket with its own
`detachSocket`, which the client does not see: a detached response's exchange is then not reported, and its redacted
report waits until the app releases the response or recording ends.

The client reads status and headers once after receiving a response. If a custom request or response getter
throws during inspection, the client returns the original response with its body unread. It skips that report
and sends the error to `FlutterError.reportError` once per client.

With request body capture on, an `http.Request` is read through its `bodyBytes` and `body`
(with its `encoding`) before it is sent; requests or encodings whose accessors throw, have side effects or return a
different value on each read are not supported with capture on. The recorded body is the request's `body` text as it is
when `RetrecHttpClient` is called, before the inner client runs: a request whose `finalize()`, or an inner client that
removes or rewrites fields before sending, has them recorded as they were, so such clients must leave
`captureRequestBody` off. The `report` and `transform` callbacks must not cancel, pause or otherwise drive the response
they are called for. When a cancellation triggers the report (the body was cancelled before its report), they run inside
that `cancel()` call: before an app data handler that cancels returns, and before the future of a helper such as `first`
completes. A report the chunk itself triggered (the preview became full) is emitted after that chunk's handler returns,
also when the handler cancels. UI hiding does not mask these fields. Nothing is recorded while no session records.

A report that waits for a body preview is redacted when the response arrives, and only its redacted fields wait. While
the app has not read the body or pauses it, the client keeps only what the report records, not the raw URL and headers
with their credentials and skipped values. With the UX bridge, only the request's keyed fingerprint waits with it.

When recording ends through `Retrec.stopRecording`, `Retrec.eraseAllData` or a native stop, the client at once drops what
it copied for pending exchanges: the request body of a request still waiting for its response, and a response preview
with its redacted report (and the request body kept for it), also while the app pauses the body, the body is quiet or
the app never reads it. The garbage collector frees them later; nothing is overwritten. The app can still read, cancel
or detach such a response, and its bytes pass through unchanged. An app pause or a native capture stop drops nothing.
The app's own request, response and chunks, and what the inner client or the app's `report` and `transform` callbacks
keep, are not the client's copies.
