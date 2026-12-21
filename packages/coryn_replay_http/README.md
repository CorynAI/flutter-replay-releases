# coryn_replay_http

Records [`package:http`](https://pub.dev/packages/http) requests as Coryn API request events, redacting credentials as
the Coryn Android OkHttp interceptor does, with header values also checked for URL parameters. Needs
[`coryn_replay`](../coryn_replay).

Use the same release tag for both packages:

```yaml
dependencies:
  coryn_replay:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/coryn_replay
      ref: v0.3.0
  coryn_replay_http:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/coryn_replay_http
      ref: v0.3.0
```

```dart
final client = CorynHttpClient(); // wraps http.Client(), or pass inner: yourClient
final response = await client.get(Uri.parse('https://api.example.com/items'));
```

To suppress the `ApiError` UX issue for a request, mark it before sending.

```dart
final request = http.Request('GET', Uri.parse('https://api.example.com/optional-profile'))
  ..corynIgnoreApiError();
final response = await http.Response.fromStream(await client.send(request));
```

The client's `ignoreApiError` predicate callback applies to requests without a marker. Passing `false` to
`corynIgnoreApiError(false)` overrides that predicate for one request. The resolved result is sent as the Boolean
`CorynApiRequest.ignoreApiErrorEvent`. A transform can also opt out by returning
`report.withIgnoreApiErrorEvent()`, for example only on an expected 404. Returning a replacement report
keeps an existing request opt-out. The SDK still records the request, including its response code or error.
Without an opt-out, a real 404 still counts as an `ApiError` even though its report's `error` is `null`.
Recording, front screen and request exclusions combine with OR. An explicit `false` cannot undo
`CorynRecordingUxIssue.apiError` on the recording or on the front screen.
Supported by the pinned Android SDK 1.1.149 (older bridges such as 1.1.140 ignore the flag).

On Android versions with the UX bridge, returning `null` from `transform` also skips the request fingerprint used
for `ExcessiveApiCalls`. A returned report with `ignoreExcessiveApiCalls: true` still records the API request and
skips its fingerprint. If the ignore predicate throws, the SDK skips the fingerprint and keeps normal API
reporting. For eligible requests, the fingerprint uses the original URL and headers, even after a transform.
A random key limits matching to the current Dart isolate. In-flight tracking for spinners is independent.
The fingerprint is computed at the response headers. When a transform is present, it is sent only with the report,
including any body preview. For the default unfiltered client, repeat-call tracking still runs at the response
headers even if the body stays unread.

Credentials in standard authentication and cookie headers and common secret URL parameters are always redacted (or left
out when you skip them) (`CorynApiRequestBuilder.defaultRedactedHeaders` and `defaultRedactedUrlParameters`); no option
lets the value of a default name through. Add your own names with `redactedHeaders`, `skippedHeaders`,
`redactedUrlParameters` and `skippedUrlParameters`, or rewrite or drop the redacted report with `transform` (what it
returns bypasses the builder's redaction). The builder strips URL user information from header values and decoded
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
redacted too, so a Django sign-up or password change form body is left out when captured; other numbered names such as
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
requests. Signing identities, OAuth consumer keys, nonces and timestamps, PKCE
challenges, expiry fields and the Stripe `payment_intent` and `setup_intent` IDs remain visible, and so do the generic
`code` and `X-Session-Id`.

The header defaults also cover other spellings of the API key, auth token and access token headers (`X-ApiKey`,
`x_api_key`, `X-AuthToken`, `x_auth_token`, `X-AccessToken`, `x_access_token`), `Authentication`, `CSRF-Token`,
`XSRF-TOKEN`, `X-JWT`, `X-User-Token`, `X-Api-Secret`, `X-Secret-Key`, `X-Vault-Token`, `X-Amz-Access-Token`,
`DD-API-KEY` and `xi-api-key`. The URL parameter defaults also cover `x-api-key` (also `x_api_key`, `x-apikey` and
`xapikey`), `client_assertion`, `assertion`, `subject_token`, `actor_token`, `device_code`, `jwt`, `pwd`, `passwd`,
`passphrase`, `secret_key`, `api_secret`, `private_key`, `reset_token`, `verification_token`, `confirm_new_password`,
`new_password_confirm`, `repeat_password`, `password_repeat` and `user_password`, each name with an underscore also in
camelCase and kebab-case. A captured
OAuth token exchange, device flow poll or WordPress login form body is therefore left out. `user_code` (shown on
screen in the device flow), `grant_type`, `token_type`, `client_assertion_type`, `subject_token_type`,
`actor_token_type`, `client_id`, `session_id`, `sid`, `kid`, `key_id`, `X-Amz-Credential`, `X-Amz-Date` and `otp`
stay visible.

For schemes with generic parameter names, add those names to `redactedUrlParameters`. Examples include
CloudFront's `Signature` and `Policy` and Azure's `sig`. An app-specific secret in an endpoint path needs a
`transform` that rewrites it or drops the report. Include redirect headers in that review. For GraphQL GET
requests with sensitive JSON in `variables`, add `variables` to `skippedUrlParameters`. Leave body capture off
for login, token exchange and password reset requests and responses.

The builder checks encoded redirects in up to two extra
decoding passes and redacts the entire value if it finds credentials, skipped parameters, malformed encoding
or deeper nesting. Skip or redact enclosing names for sensitive paths. Captured bodies are not redacted: a captured
`application/x-www-form-urlencoded` request body is instead left out whole when any field name is redacted or skipped
by the URL parameter rules (`password`, `refresh_token`, `user[password]`, also repeated or encoded) or has malformed
escapes. Its `Content-Type` is checked both before the body is kept and when the report is built, so an inner client
that changes or removes that header cannot get such a form recorded. A form of public names, a JSON body and any other
body are recorded as captured, and field values are not checked. A `CorynApiRequest` passed to `Coryn.addApiRequest`
by hand bypasses the builder's redaction; the native recorder still applies its size limits. Request headers are copied
when the response arrives. Bodies are opt-in (`captureRequestBody`,
`captureResponseBody`); a response is reported when the inner client returns it, unless it is selected for a body
preview. Request bodies are recorded only for `http.Request` with a textual content type and at most 8,192 UTF-16 code
units; a response preview records up to 8,192 UTF-16 code units, decoded from at most the first 32,768 bytes the app
consumes (as Latin-1 when the content type's first `charset` parameter names Latin-1 in a form Dart's
`Encoding.getByName` knows, otherwise as UTF-8, so a body in another charset such as UTF-16 or Windows-1252 gets a
garbled preview), and the report is emitted when those bytes are collected or the body completes or fails, whichever
comes first, or, for an eligible whole `gzip` response, at its first non-empty chunk when that still starts with 0x1F
(without a preview), so leave `captureResponseBody` off for streams. A body the app listens to and cancels before then
is reported without a response body when the cancellation triggers the report (package:http's `RetryClient` cancels the
responses it retries), unless the preview's copy of a chunk of that body failed: then a cancellation reports nothing, as
before. Such a report is marked truncated only when its metadata was cut. A response selected for a preview whose body
the app never listens to, or whose socket it detaches first, is not reported. A whole `gzip` response (not a range) that
the inner client already decompressed (`IOClient` does) is previewed; one whose first byte is still 0x1F, the start of
gzip data, is not. A `101 Switching Protocols` response, or a 2xx response to `CONNECT`, is reported at once and
returned unchanged. A previewed `IOClient` response is still an `IOStreamedResponse`, and its `detachSocket` detaches
the original connection. Any other `StreamedResponse` subclass that the inner client returns is replaced by a plain
`StreamedResponse` with the same fields and final URL when its body is previewed, so a cast to that subclass fails and
its own fields and methods are gone, unless a `responseBuilder` builds it again:

```dart
final client = CorynHttpClient(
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
when `CorynHttpClient` is called, before the inner client runs: a request whose `finalize()`, or an inner client that
removes or rewrites fields before sending, has them recorded as they were, so such clients must leave
`captureRequestBody` off. The `report` and `transform` callbacks must not cancel, pause or otherwise drive the response
they are called for. When a cancellation triggers the report (the body was cancelled before its report), they run inside
that `cancel()` call: before an app data handler that cancels returns, and before the future of a helper such as `first`
completes. A report the chunk itself triggered (the preview became full) is emitted after that chunk's handler returns,
also when the handler cancels. UI hiding does not mask these fields. Nothing is recorded while no session records.

A report that waits for a body preview is redacted when the response arrives, and only its redacted fields wait. While
the app has not read the body or pauses it, the client keeps only what the report records, not the raw URL and headers
with their credentials and skipped values. With the UX bridge, only the request's keyed fingerprint waits with it.

When recording ends through `Coryn.stopRecording`, `Coryn.eraseAllData` or a native stop, the client at once drops what
it copied for pending exchanges: the request body of a request still waiting for its response, and a response preview
with its redacted report (and the request body kept for it), also while the app pauses the body, the body is quiet or
the app never reads it. The garbage collector frees them later; nothing is overwritten. The app can still read, cancel
or detach such a response, and its bytes pass through unchanged. An app pause or a native capture stop drops nothing.
The app's own request, response and chunks, and what the inner client or the app's `report` and `transform` callbacks
keep, are not the client's copies.
