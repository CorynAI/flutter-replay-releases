import 'coryn_api_request.dart';
import 'main/coryn_api_request_builder_impl.dart';
import 'service/content/coryn_http_content_classifier_service.dart';
import 'service/redaction/coryn_default_redaction_rules.dart';

/// Builds [CorynApiRequest] reports like the Android OkHttp interceptor: default credential redaction, skipped and
/// redacted names (case-insensitive), endpoint without query, and the native metadata limits. Header values are also
/// checked for URL parameter names (see below). Bodies are copied as passed: the caller decides whether a body may be
/// recorded ([isPreviewableBody]) and passes a bounded response preview ([preview]) with its `isTruncated` as
/// `isResponseBodyTruncated`. The builder does not check body sizes and has no such flag for a request body: the caller
/// leaves out a request body longer than [maxFieldSize], as the integrations do before calling [build].
///
/// The names in [defaultRedactedHeaders] and [defaultRedactedUrlParameters] are always redacted (or left out when
/// skipped), because their values carry credentials: no option lets their values through. The `redactedHeaders` and
/// `redactedUrlParameters` passed in are added to them. A redacted name is recorded with the value [redactedValue]; a
/// name in `skippedHeaders` or `skippedUrlParameters` is left out with its value, and skipping wins over redaction,
/// also for a default name. Names match case-insensitively, exactly so for ASCII.
///
/// A URL parameter name with brackets or dots, such as `accounts[0][password]`, `filters[email]`, `token[]`,
/// `auth.password` or `items.0.token` (the nested forms of PHP, Rails, `qs`, Dio's query maps and Spring binding), also
/// takes the rule of each part between or around its brackets and dots: a skipped part skips it, otherwise a redacted
/// part redacts it, so `filters[page]` is kept while `filters[email]` is skipped, and `sort[key]` and `sort.key` are
/// redacted like `key`. Dots do not split a name containing `/`, `:` or `@` (a URL, host and port, or address). A
/// configured name with brackets or dots matches the whole name only. The default `auth` also matches only a whole
/// name, so `auth.user` and `auth[public]` keep their values; an `auth` passed in `redactedUrlParameters` or
/// `skippedUrlParameters` also matches parts, like any other configured name. This holds wherever a name is checked,
/// also for encoded brackets and dots (`client%5Baccess_token%5D`). A `;` splits a name too, and the text after its
/// last `;` also counts as a whole name: an HTML-escaped ampersand (`&amp;token=`, `&#38;token=`) leaves the name
/// `amp;token`, which is redacted like `token`, and `amp;auth` is redacted like `auth`. A name and each part also count
/// without whitespace at either end (`& token=`, `?token%20=`). Names are recorded as written.
///
/// URL user information is stripped from headers and decoded query values, also when a password holds an unescaped
/// `/`, `?` or `#` that ends the authority early: an authority whose port is not a number (`//user:pass/word@host`)
/// runs to the last `@` before whitespace, `<`, `>` or `"`. If that text could instead cut a parameter, with a `&`,
/// `?` or `#` followed by an `=` before its `@`, or after it before the next `&` or `#` (`//host&token=abc@example`),
/// stripping it would show the rest of that value, so the whole value is redacted. Both kinds of values containing `=`
/// are also checked for redacted and skipped URL parameter names. The text before the
/// first `?`, `&` or `#` is kept as it is for headers. Decoded query entries also check an initial
/// `name=value` pair. A nested form such as `?next=token=value` redacts the enclosing value.
/// The rest is split into parameters at `&` and `#`, in a query and in a
/// fragment. A redacted name's value is replaced by [redactedValue] up to the next `&` or `#`, and a skipped name's
/// parameter is dropped. Kept parameters are checked again for a nested URL after a literal `?`.
/// Encoded URL delimiters trigger up to two additional decoding passes for inspection. A credential,
/// skipped parameter, failed decode or deeper nesting redacts the enclosing value. A parameter name whose escapes do not
/// decode as UTF-8 is redacted. This masks at least what the Android interceptor masks in header values.
///
/// The request URL's own query is decoded once before these checks. If it cannot be decoded (a percent escape
/// that is not UTF-8), no URL parameters are recorded and the report is marked truncated. The same holds for a query
/// with an escape whose hex digits are escaped themselves (`%2525%2534%2530`), which only a later decoding pass forms.
/// A query key that holds a URL,
/// such as `https://host/cb?token` when a whole URL is the query and is split at its first `=`, also takes the rule of
/// each name after a `?`, `&` or `#` in it, and a skipped one wins. Each query value is also
/// checked as written, before that decoding: a redirect put into a query without escaping keeps its own escapes, so in
/// `?next=/cb?password=a%23b%26c` the password is all of `a#b&c`. A redacted parameter there is masked to the end of
/// the query value and a skipped one is dropped with all of it. URL user information is also looked for in each query
/// parameter before decoding, where an escaped `/`, `?`, `#` or space (also a Unicode space such as `%E3%80%80`) in a
/// login still belongs to it: a value is decoded without it, and a key with it is left out and marks the report
/// truncated. User information that a raw `&`
/// in its password splits over several entries is removed before the query is split, which joins those entries and
/// marks the report truncated. It is recognised by a port that is not a number before the first `&`, or by an `@` in a
/// key, so a URL followed by an address (`next=https://host&to=me@example.com`) is kept. If the last of those entries
/// assigns a value, before or after the `@` (`&token=abc@host`), the joined entry is left out instead. Its `//`, `:`
/// and `@` also count escaped, as a later decoding pass reads them (`https%3A%2F%2Fuser%3Aa&b@host`,
/// `https://user:a&b%40host`, also `%2540`), and a query key that starts user information ending in its value
/// (`?https://user:a=b%40host`) is left out with its value.
///
/// Bodies are not redacted. A captured request body is left out whole, without a truncation mark, when a
/// `Content-Type` value in `requestHeaders` (as passed in, also when the report redacts or skips that header) has a
/// media type with the subtype `x-www-form-urlencoded`, or one that does not parse and mentions it, and the form has a
/// field name that is redacted or skipped by the URL parameter rules, as a query key of the request URL is checked:
/// split at `&` and at its first `=`, in any field, also when repeated,
/// nested (`user[password]`, `auth.token`) or encoded. A name with an escape that is not two hex digits or not UTF-8, or
/// one that is redacted only without its surrounding whitespace, leaves the body out too. A form of public names is
/// recorded as passed. Field values are not checked, and other bodies, such as JSON, are recorded as passed. A
/// [CorynApiRequest] built without this class and passed to `Coryn.addApiRequest` bypasses the builder's redaction; the
/// native recorder still applies its size limits.
///
/// Used by `coryn_replay_http` and `coryn_replay_dio`; other HTTP stacks can use it directly.
final class CorynApiRequestBuilder {
  CorynApiRequestBuilder({
    this.captureRequestBody = false,
    this.captureResponseBody = false,
    Set<String> redactedHeaders = const <String>{},
    Set<String> skippedHeaders = const <String>{},
    Set<String> redactedUrlParameters = const <String>{},
    Set<String> skippedUrlParameters = const <String>{},
  }) : _impl = CorynApiRequestBuilderImpl(
         captureRequestBody: captureRequestBody,
         captureResponseBody: captureResponseBody,
         redactedHeaders: redactedHeaders,
         skippedHeaders: skippedHeaders,
         redactedUrlParameters: redactedUrlParameters,
         skippedUrlParameters: skippedUrlParameters,
       );

  /// Header names always redacted. Flutter adds token, API key, session token and CSRF token headers, the Firebase
  /// App Check token and the FCM registration token that Firebase callable functions accept, AWS session tokens, Google
  /// API keys and customer-provided encryption keys for S3 and Google Cloud Storage, including copy requests. It also
  /// adds `X-Authorization`, which some APIs read in place of `Authorization`, and the dedicated credential headers of
  /// GitLab (`Private-Token`), Parse (`X-Parse-Session-Token`), Hasura (`X-Hasura-Admin-Secret`), Azure Functions
  /// (`X-Functions-Key`), Algolia (`X-Algolia-API-Key`) and the Shopify Admin API (`X-Shopify-Access-Token`).
  /// `Token` and `X-Token` are redacted, and so are `Api-Token`, `Auth-Token`, `Refresh-Token`, `Id-Token` and
  /// `Session-Token` with or without `X-`, as in the URL parameter defaults. The same token names with an underscore or
  /// without a separator (`access_token`, `accesstoken`, `refresh_token`, `id_token`, `auth_token`, `api_token`,
  /// `session_token`, `private_token` and their joined forms) are redacted too, and so are `api_key`, `password`, the
  /// client secret (`client_secret`, `clientsecret`, `client-secret`, `X-Client-Secret`, IBM's `X-IBM-Client-Secret`),
  /// Cloudflare's `X-Auth-Key` and `X-RapidAPI-Key`. Other spellings of the API key, auth token and access token
  /// headers (`X-ApiKey`, `x_api_key`, `X-AuthToken`, `x_auth_token`, `X-AccessToken`, `x_access_token`) are redacted
  /// too, and so are `Authentication`, `CSRF-Token`, `XSRF-TOKEN`, `X-JWT`, `X-User-Token`, `X-Api-Secret`,
  /// `X-Secret-Key` and the dedicated headers of HashiCorp Vault (`X-Vault-Token`), Amazon's Selling Partner API
  /// (`X-Amz-Access-Token`), Datadog (`DD-API-KEY`) and ElevenLabs (`xi-api-key`). Only whole names match, so
  /// `Token-Type` stays visible. Algorithm and key digest headers remain visible, and so do client IDs (`Client-Id`,
  /// `X-Client-Id`), application IDs and roles (`X-Parse-Application-Id`, `X-Algolia-Application-Id`, `X-Hasura-Role`),
  /// `X-Amz-Credential`, `X-Amz-Date` and generic names such as `X-Session-Id`, `Secret`, `Key`, `Auth` or `Code`.
  static const Set<String> defaultRedactedHeaders = CorynDefaultRedactionRules.defaultRedactedHeaders;

  /// URL parameter names always redacted. Flutter adds OAuth 2 and OAuth 1.0a credentials, the PKCE verifier (the
  /// OAuth 2 names and the verifier also in camelCase, `accessToken`, and kebab-case, `access-token`), the OpenID
  /// Connect logout `id_token_hint`, the client secrets that Stripe adds to return links,
  /// `payment_intent_client_secret` and `setup_intent_client_secret`, the Firebase email action code `oobCode`, S3 and
  /// Google Cloud Storage V4 signatures, AWS session tokens, Google API keys and the Firebase Realtime Database REST
  /// `auth` token. It also adds dedicated API, auth, session and private tokens (`api_token`, `auth_token`,
  /// `session_token`, `private_token`), the tokens of password reset, email confirmation, unlock and invitation links
  /// (`reset_password_token`, `confirmation_token`, `unlock_token`, `invitation_token`), `new_password` and the
  /// dedicated companions of password change and sign-up forms, as Rails, Laravel, Django and Spring forms name them
  /// (`current_password`, `old_password`, `password_confirmation`, `confirm_password`, `password_confirm`,
  /// `new_password_confirmation`, also as parts such as `user[password_confirmation]`), each also in camelCase and
  /// kebab-case, and Django's paired fields `password1` and `password2` (sign-up) and `new_password1` and
  /// `new_password2` (password change and reset), the latter also as `newPassword1` and `new-password1`. It also adds
  /// `x-api-key` (also `x_api_key`, `x-apikey` and `xapikey`, as the header defaults spell it), the OAuth client
  /// assertion (`client_assertion`, `assertion`), the token exchange and device flow
  /// credentials (`subject_token`, `actor_token`, `device_code`), `jwt`, `pwd` (the WordPress login field), `passwd`,
  /// `passphrase`, `secret_key`, `api_secret`, `private_key`, `reset_token`, `verification_token` and the password
  /// companions `confirm_new_password`, `new_password_confirm`, `repeat_password`, `password_repeat` and
  /// `user_password`, each name with an underscore also in camelCase and kebab-case. These match
  /// exactly like every other name, so `password_changed_at`, `confirm` and `password3` stay visible. `auth`
  /// matches only a whole name, not a part of a bracketed or dotted name. Signing
  /// identities, OAuth 1.0a consumer keys, nonces and timestamps, PKCE challenges, expiry fields and the Stripe
  /// `payment_intent` and `setup_intent` IDs remain visible, and so do the `user_code` that the device flow shows on
  /// screen, `grant_type`, `token_type`, `client_assertion_type`, `subject_token_type`, `actor_token_type`,
  /// `client_id`, `session_id`, `sid`, `kid`, `key_id`, `X-Amz-Credential`, `X-Amz-Date` and `otp`. Generic names such
  /// as `code` and pagination cursors such as `pageToken` are not defaults; for other signing schemes, add names such
  /// as `Signature`, `Policy` or `sig` to `redactedUrlParameters`.
  static const Set<String> defaultRedactedUrlParameters = CorynDefaultRedactionRules.defaultRedactedUrlParameters;

  /// Native limits (`CorynApiRequestConstants`).
  static const int maxFieldSize = CorynDefaultRedactionRules.maxFieldSize;
  static const int maxTotalCharacters = CorynDefaultRedactionRules.maxTotalCharacters;
  static const int maxEntries = CorynDefaultRedactionRules.maxEntries;
  static const int maxValues = CorynDefaultRedactionRules.maxValues;
  static const String redactedValue = CorynDefaultRedactionRules.redactedValue;

  /// The endpoint recorded for a URL whose parts cannot be read, for example a port too large for an `int`.
  static const String invalidUrlEndpoint = CorynDefaultRedactionRules.invalidUrlEndpoint;

  final bool captureRequestBody;
  final bool captureResponseBody;
  final CorynApiRequestBuilderImpl _impl;

  /// Whether a body with [contentType] and [contentEncodings] may be previewed: textual, not streaming, not
  /// content-coded. Several comma-separated content types must all be textual.
  static bool isPreviewableBody(String? contentType, List<String> contentEncodings) =>
      CorynHttpContentClassifierService.isPreviewableBody(contentType, contentEncodings);

  /// The value of the first parameter named `charset` (in any case) of the comma-separated media types in
  /// [contentType], or `null`, also when one of them does not parse as [isPreviewableBody] parses it. As OkHttp 4.12
  /// reads it: without its double quotes, and without the apostrophes around a single-quoted token longer than two
  /// characters (`charset='latin1'`).
  static String? charset(String contentType) => CorynHttpContentClassifierService.charset(contentType);

  /// Whether a response body may have been decompressed by `dart:io`, which removes a single `gzip` coding of a whole
  /// body but keeps the header: [contentEncodings] is exactly `gzip` and the response is not a range (status 206 or a
  /// `Content-Range` header), which can start inside the compressed data. Such a body is previewed only when it
  /// provably is not gzip data.
  static bool isWholeGzip(int statusCode, List<String> contentEncodings, {required bool hasContentRange}) =>
      CorynHttpContentClassifierService.isWholeGzip(statusCode, contentEncodings, hasContentRange: hasContentRange);

  /// The first [maxFieldSize] characters of [text], never splitting a surrogate pair, and whether text was cut.
  static ({String text, bool isTruncated}) preview(String text) => CorynHttpContentClassifierService.preview(text);

  /// Creates the report. [requestBody] and [responseBody] must already be limited to [maxFieldSize] characters;
  /// pass [isResponseBodyTruncated] when the response had more data than the preview.
  CorynApiRequest build({
    required Uri url,
    required String method,
    required Duration duration,
    required DateTime startedAt,
    required List<MapEntry<String, String>> requestHeaders,
    String? requestBody,
    int? responseCode,
    List<MapEntry<String, String>> responseHeaders = const <MapEntry<String, String>>[],
    String? responseBody,
    bool isResponseBodyTruncated = false,
    bool isResponseBodyTruncationUnknown = false,
    Object? error,
  }) => _impl.build(
    url: url,
    method: method,
    duration: duration,
    startedAt: startedAt,
    requestHeaders: requestHeaders,
    requestBody: requestBody,
    responseCode: responseCode,
    responseHeaders: responseHeaders,
    responseBody: responseBody,
    isResponseBodyTruncated: isResponseBodyTruncated,
    isResponseBodyTruncationUnknown: isResponseBodyTruncationUnknown,
    error: error,
  );
}

/// For Coryn's own integrations: exported by `coryn_replay_internal.dart` only, not a public API.
///
/// [body], or `null` when [builder] would leave it out of a report as a URL-encoded form with a private field name
/// (see [CorynApiRequestBuilder]), decided by [contentType], the request's `Content-Type` values joined with commas,
/// with the same rules and the builder's configured names. An integration calls this when it takes a request body,
/// with the `Content-Type` the body is sent with, before it keeps the body for the response: a header changed or
/// removed later (by an inner client or a later Dio interceptor) then cannot get a private form recorded.
/// [CorynApiRequestBuilder.build] still checks the `Content-Type` it is given.
String? corynRecordableRequestBody(CorynApiRequestBuilder builder, String body, {required String? contentType}) =>
    builder._impl.recordableRequestBody(body, contentType: contentType);
