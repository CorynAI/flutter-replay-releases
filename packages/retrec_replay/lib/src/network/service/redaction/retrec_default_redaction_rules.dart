import 'dart:convert';

/// Default sensitive header/parameter rules and shared low-level text/encoding primitives for API request redaction.
abstract final class RetrecDefaultRedactionRules {
  static const int maxFieldSize = 8192;
  static const int maxTotalCharacters = 16384;
  static const int maxEntries = 64;
  static const int maxValues = 16;
  static const String redactedValue = '<redacted>';
  static const String invalidUrlEndpoint = '<invalid URL>';

  static const Set<String> defaultRedactedHeaders = <String>{
    'authorization',
    'proxy-authorization',
    'x-authorization',
    'authentication',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-apikey',
    'x_api_key',
    'api-key',
    'apikey',
    'api_key',
    'x-rapidapi-key',
    'x-auth-key',
    'password',
    'client_secret',
    'clientsecret',
    'client-secret',
    'x-client-secret',
    'x-clientsecret',
    'x_client_secret',
    'x-ibm-client-secret',
    'x-api-secret',
    'x-secret-key',
    'token',
    'x-token',
    'x-jwt',
    'x-user-token',
    'x-api-token',
    'x-apitoken',
    'x_api_token',
    'api-token',
    'api_token',
    'apitoken',
    'x-auth-token',
    'x-authtoken',
    'x_auth_token',
    'auth-token',
    'auth_token',
    'authtoken',
    'x-access-token',
    'x-accesstoken',
    'x_access_token',
    'access-token',
    'access_token',
    'accesstoken',
    'x-private-token',
    'x-privatetoken',
    'x_private_token',
    'private-token',
    'private_token',
    'privatetoken',
    'x-refresh-token',
    'x-refreshtoken',
    'x_refresh_token',
    'refresh-token',
    'refresh_token',
    'refreshtoken',
    'x-id-token',
    'x-idtoken',
    'x_id_token',
    'id-token',
    'id_token',
    'idtoken',
    'x-session-token',
    'x-sessiontoken',
    'x_session_token',
    'session-token',
    'session_token',
    'sessiontoken',
    'x-csrf-token',
    'x-xsrf-token',
    'x-csrftoken',
    'csrf-token',
    'xsrf-token',
    'x-firebase-appcheck',
    'firebase-instance-id-token',
    'x-amz-security-token',
    'x-amz-s3session-token',
    'x-amz-access-token',
    'x-goog-api-key',
    'ocp-apim-subscription-key',
    'x-parse-session-token',
    'x-hasura-admin-secret',
    'x-functions-key',
    'x-algolia-api-key',
    'x-shopify-access-token',
    'x-vault-token',
    'dd-api-key',
    'xi-api-key',
    'x-amz-server-side-encryption-customer-key',
    'x-amz-copy-source-server-side-encryption-customer-key',
    'x-goog-encryption-key',
    'x-goog-copy-source-encryption-key',
    'x-original-authorization',
    'x-forwarded-authorization',
    'x-forwarded-access-token',
    'bearer',
    'x-bearer-token',
    'x-bearertoken',
    'x_bearer_token',
    'bearer-token',
    'bearer_token',
    'bearertoken',
    'x-password',
    'set-cookie2',
    'x-security-token',
    'x-firebase-auth',
    'dpop',
    'x-github-token',
    'x-figma-token',
    'x-plex-token',
    'job-token',
    'x-shopify-storefront-access-token',
    'x-amzn-oidc-accesstoken',
    'x-amzn-oidc-data',
    'x-goog-iap-jwt-assertion',
    'cf-access-client-secret',
    'cf-access-jwt-assertion',
    'x-appwrite-key',
    'x-appwrite-jwt',
    'x-appwrite-session',
    'x-parse-master-key',
    'x-parse-rest-api-key',
    // Dedicated credential names of the URL parameter defaults that custom backends also take as headers.
    'jwt',
    'user-token',
    'device-token',
    'x-device-token',
    'fcm-token',
    'x-fcm-token',
    'push-token',
    'registration-token',
    'personal-access-token',
    'reset-token',
    'verification-token',
    'secret-key',
    'api-secret',
    'app-secret',
    'x-app-secret',
    'private-key',
    'passphrase',
    'passwd',
    'passcode',
    'otp',
    'x-otp',
    'x-otp-code',
  };

  static const Set<String> defaultRedactedUrlParameters = <String>{
    'auth',
    'access_token',
    'accesstoken',
    'access-token',
    'refresh_token',
    'refreshtoken',
    'refresh-token',
    'id_token',
    'idtoken',
    'id-token',
    'id_token_hint',
    'client_secret',
    'clientsecret',
    'client-secret',
    'client_assertion',
    'clientassertion',
    'client-assertion',
    'assertion',
    'subject_token',
    'subjecttoken',
    'subject-token',
    'actor_token',
    'actortoken',
    'actor-token',
    'device_code',
    'devicecode',
    'device-code',
    'jwt',
    'payment_intent_client_secret',
    'setup_intent_client_secret',
    'code_verifier',
    'codeverifier',
    'code-verifier',
    'oobcode',
    'oauth_token',
    'oauth_token_secret',
    'oauth_signature',
    'oauth_verifier',
    'token',
    'api_token',
    'apitoken',
    'api-token',
    'auth_token',
    'authtoken',
    'auth-token',
    'session_token',
    'sessiontoken',
    'session-token',
    'private_token',
    'privatetoken',
    'private-token',
    'reset_password_token',
    'resetpasswordtoken',
    'reset-password-token',
    'reset_token',
    'resettoken',
    'reset-token',
    'verification_token',
    'verificationtoken',
    'verification-token',
    'confirmation_token',
    'confirmationtoken',
    'confirmation-token',
    'unlock_token',
    'unlocktoken',
    'unlock-token',
    'invitation_token',
    'invitationtoken',
    'invitation-token',
    'api_key',
    'api-key',
    'x-api-key',
    'x_api_key',
    'x-apikey',
    'xapikey',
    'subscription-key',
    'apikey',
    'key',
    'api_secret',
    'apisecret',
    'api-secret',
    'secret_key',
    'secretkey',
    'secret-key',
    'private_key',
    'privatekey',
    'private-key',
    'password',
    'pwd',
    'passwd',
    'passphrase',
    'user_password',
    'userpassword',
    'user-password',
    'password1',
    'password2',
    'new_password',
    'newpassword',
    'new-password',
    'new_password1',
    'newpassword1',
    'new-password1',
    'new_password2',
    'newpassword2',
    'new-password2',
    'current_password',
    'currentpassword',
    'current-password',
    'old_password',
    'oldpassword',
    'old-password',
    'password_confirmation',
    'passwordconfirmation',
    'password-confirmation',
    'confirm_password',
    'confirmpassword',
    'confirm-password',
    'password_confirm',
    'passwordconfirm',
    'password-confirm',
    'new_password_confirmation',
    'newpasswordconfirmation',
    'new-password-confirmation',
    'new_password_confirm',
    'newpasswordconfirm',
    'new-password-confirm',
    'confirm_new_password',
    'confirmnewpassword',
    'confirm-new-password',
    'repeat_password',
    'repeatpassword',
    'repeat-password',
    'password_repeat',
    'passwordrepeat',
    'password-repeat',
    'secret',
    'x-amz-signature',
    'x-amz-security-token',
    'x-amz-s3session-token',
    'x-goog-signature',
    'x-goog-api-key',
    'bearer_token',
    'bearertoken',
    'bearer-token',
    'csrf_token',
    'csrftoken',
    'csrf-token',
    'xsrf_token',
    'xsrftoken',
    'xsrf-token',
    'authenticity_token',
    'authenticitytoken',
    'authenticity-token',
    'magic_token',
    'magictoken',
    'magic-token',
    'invite_token',
    'invitetoken',
    'invite-token',
    'personal_access_token',
    'personalaccesstoken',
    'personal-access-token',
    'logout_token',
    'logouttoken',
    'logout-token',
    'fcm_token',
    'fcmtoken',
    'fcm-token',
    'registration_token',
    'registrationtoken',
    'registration-token',
    'card_number',
    'cardnumber',
    'card-number',
    'credit_card_number',
    'creditcardnumber',
    'credit-card-number',
    'cc_number',
    'ccnumber',
    'cc-number',
    'authorization',
    'bearer',
    '_csrf',
    'csrfmiddlewaretoken',
    'passcode',
    'otp',
    'otp_code',
    'otpcode',
    'otp-code',
    'one_time_password',
    'onetimepassword',
    'one-time-password',
    'cvv',
    'cvc',
    'ssn',
    'samlresponse',
    'phpsessid',
    'jsessionid',
    'pin',
    'code',
    'sig',
    'signature',
    'x-amz-credential',
    'x-goog-credential',
    // Header names that some APIs also accept in a query string or form.
    'x-access-token',
    'x-auth-token',
    'x-token',
    'x-csrf-token',
    'x-xsrf-token',
    'x-refresh-token',
    'x-id-token',
    'x-session-token',
    'x-api-token',
    'x-private-token',
    'x-bearer-token',
    'x-user-token',
    'x-jwt',
    'x-client-secret',
    'x-api-secret',
    'x-secret-key',
    'x-password',
    'x-authorization',
    'x-plex-token',
    'x-algolia-api-key',
    'x-rapidapi-key',
    'x-auth-key',
    'x-device-token',
    'x-fcm-token',
    'x-app-secret',
    'x-otp',
    'x-otp-code',
    'user_token',
    'usertoken',
    'user-token',
    'device_token',
    'devicetoken',
    'device-token',
    'access_key',
    'secret_access_key',
    'app_secret',
    'consumer_secret',
    'token_secret',
    'auth_key',
    'rapidapi-key',
    'push_token',
    'j_password',
    'login_password',
    '__requestverificationtoken',
    'auth_code',
    'authorization_code',
    'verification_code',
    'sms_code',
    'mfa_code',
    'totp',
    'security_code',
    'cvv2',
  };

  /// Default names that are too generic to match parts of bracketed or dotted names (`auth.user`, `auth[public]`, `network.bearer`).
  /// They are redacted only as a whole name, unless the app configures them itself.
  static const Set<String> wholeNameDefaultUrlParameters = <String>{'auth', 'bearer'};

  static final Set<String> _headers = _withoutSeparators(defaultRedactedHeaders);
  static final Set<String> _wholeParameters = _withoutSeparators(wholeNameDefaultUrlParameters);

  /// A default credential header is one in a URL too: some APIs accept it in either place.
  static final Set<String> _partParameters = _withoutSeparators(
    defaultRedactedUrlParameters.union(defaultRedactedHeaders).difference(wholeNameDefaultUrlParameters),
  );

  /// Whether [foldedName] is a default header name. Default names match with other or no `_` and `-`, as on Android, so
  /// a new spelling of a listed name needs no entry of its own.
  static bool isDefaultHeader(String foldedName) => _headers.contains(_removeSeparators(foldedName));

  /// Whether [foldedName] is a default parameter name that matches only a whole name.
  static bool isDefaultWholeParameter(String foldedName) => _wholeParameters.contains(_removeSeparators(foldedName));

  /// Whether [foldedName] is a default parameter name that also matches a part of a bracketed or dotted name.
  static bool isDefaultPartParameter(String foldedName) => _partParameters.contains(_removeSeparators(foldedName));

  static Set<String> _withoutSeparators(Set<String> names) =>
      Set<String>.unmodifiable(names.map((name) => _removeSeparators(foldName(name))));

  static String _removeSeparators(String name) =>
      name.contains('_') || name.contains('-') ? name.replaceAll('_', '').replaceAll('-', '') : name;

  /// [names] folded by [foldName] and added to the already folded [defaults], as a new set that later changes to
  /// [names] do not reach. Without [names], [defaults] itself, which must then be unmodifiable.
  static Set<String> foldedWith(Set<String> defaults, Set<String> names) =>
      names.isEmpty ? defaults : <String>{...defaults, ...names.map(foldName)};

  /// Exact for ASCII as Java's `String.CASE_INSENSITIVE_ORDER`, which the Android name sets use; other names fold upper
  /// then lower (`ſ` matches `s`). An ASCII name that is already lowercase is returned as is, without a copy.
  /// [lowercase], when given, must be `name.toLowerCase()`: an ASCII name returns it instead of lowercasing again.
  static String foldName(String name, {String? lowercase}) {
    for (var index = 0; index < name.length; index++) {
      if (name.codeUnitAt(index) > 0x7F) return name.toUpperCase().toLowerCase();
    }
    return lowercase ?? name.toLowerCase();
  }

  /// Does not split a UTF-16 surrogate pair, like the native `safePrefix`.
  static String safePrefix(String value, int count) {
    if (count >= value.length) return value;
    if (count <= 0) return '';
    final last = value.codeUnitAt(count - 1);
    final next = value.codeUnitAt(count);
    final isSurrogatePair = last >= 0xD800 && last <= 0xDBFF && next >= 0xDC00 && next <= 0xDFFF;
    return value.substring(0, isSurrogatePair ? count - 1 : count);
  }

  static int hexDigit(int unit) {
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30;
    if (unit >= 0x41 && unit <= 0x46) return unit - 0x37;
    if (unit >= 0x61 && unit <= 0x66) return unit - 0x57;
    return -1;
  }

  static int findCodeUnit(String value, int unit, int from, int end) {
    for (var index = from; index < end; index++) {
      if (value.codeUnitAt(index) == unit) return index;
    }
    return end;
  }

  /// `URLDecoder` semantics: `+` is a space, runs of `%XX` are UTF-8, other characters are kept, and a malformed
  /// escape gives the raw name. A [lenient] decode keeps a malformed `%` as it is and still decodes the valid runs, as a
  /// permissive form parser does. Null when the escapes are not valid UTF-8.
  static String? decodeUrlComponent(String encoded, {bool lenient = false}) {
    if (!encoded.contains('%') && !encoded.contains('+')) return encoded;
    final result = StringBuffer();
    var index = 0;
    while (index < encoded.length) {
      final unit = encoded.codeUnitAt(index);
      if (unit != 0x25) {
        result.writeCharCode(unit == 0x2B ? 0x20 : unit);
        index++;
        continue;
      }
      final bytes = <int>[];
      while (index < encoded.length && encoded.codeUnitAt(index) == 0x25) {
        final high = index + 2 < encoded.length ? hexDigit(encoded.codeUnitAt(index + 1)) : -1;
        final low = high < 0 ? -1 : hexDigit(encoded.codeUnitAt(index + 2));
        if (high < 0 || low < 0) {
          if (!lenient) return encoded;
          break;
        }
        bytes.add(high * 16 + low);
        index += 3;
      }
      try {
        result.write(utf8.decode(bytes));
      } on FormatException {
        return null;
      }
      if (index < encoded.length && encoded.codeUnitAt(index) == 0x25) {
        result.writeCharCode(0x25);
        index++;
      }
    }
    return result.toString();
  }

  /// A `%` not followed by two hex digits.
  static bool hasMalformedEscape(String encoded) {
    for (var index = encoded.indexOf('%'); index >= 0; index = encoded.indexOf('%', index + 1)) {
      final isMalformed =
          index + 2 >= encoded.length ||
          hexDigit(encoded.codeUnitAt(index + 1)) < 0 ||
          hexDigit(encoded.codeUnitAt(index + 2)) < 0;
      if (isMalformed) return true;
    }
    return false;
  }
}
