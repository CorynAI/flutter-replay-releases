import '../../model/retrec_redaction_rule.dart';
import 'retrec_default_redaction_rules.dart';
import 'retrec_url_userinfo_sanitizer_service.dart';

/// Internal service applying parameter/header redaction, nested URL sanitization, and form-body privacy classification.
final class RetrecParameterRedactorService {
  RetrecParameterRedactorService(this._skippedParameters, this._redactedParameters);

  static final _encodedDelimiter = RegExp(r'%(?:23|25|26|2[fF]|3[dDfF]|40)');
  static final _literalBoundary = RegExp(r'[/?=:@]');
  static final _escapedBoundary = RegExp(r'%(?:23|26|3[dDfF])');

  /// Control, zero-width, text direction and other invisible characters, which a name can carry unseen from a copied link.
  static final _invisible = RegExp(
    '[\u0000-\u001F\u007F-\u009F\u00AD\u180E\u034F\u115F\u1160\u3164\uFFA0\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFE00-\uFE0F\uFEFF]',
  );

  /// Where a URL embedded in a path or a query written into it starts, as written or escaped.
  static final _embeddedUrl = RegExp(
    r'https?(?::|%(?:25)*3a)(?:[/\\]|%(?:25)*(?:2f|5c))|(?:/|%(?:25)*2f)(?:/|%(?:25)*2f)|(?:\\|%(?:25)*5c)|'
    '[?&#]|%(?:25)*(?:3f|26|23)',
    caseSensitive: false,
  );

  /// An escape that the end of a cut text leaves incomplete.
  static final _cutEscape = RegExp(r'%[0-9A-Fa-f]?$');

  final Set<String> _skippedParameters;
  final Set<String> _redactedParameters;

  // Inspect encoded redirects without ever sending their decoded form or guessing which
  // encoded substring to replace. Limit work even for deeply nested or malformed escapes.
  String sanitize(String value, {bool query = false}) {
    final literal = redactLiteral(value, query: query);
    var candidate = literal;
    for (var depth = 0; _encodedDelimiter.hasMatch(candidate); depth++) {
      if (depth == 2) return RetrecDefaultRedactionRules.redactedValue;
      try {
        candidate = Uri.decodeComponent(candidate);
      } on FormatException {
        return RetrecDefaultRedactionRules.redactedValue;
      } on ArgumentError {
        return RetrecDefaultRedactionRules.redactedValue;
      }
      if (redactLiteral(candidate, query: query) != candidate) return RetrecDefaultRedactionRules.redactedValue;
    }
    return literal;
  }

  /// A URL [path] as sent, which can hold a whole URL (image and CORS proxies) or a query whose `?` was escaped. If that
  /// has a private parameter or user information, or cannot be decoded, the path is cut where it starts. Any other path
  /// stays as it is.
  String sanitizePath(String path) {
    if (sanitize(path) == path) return path;
    final start = path.indexOf(_embeddedUrl);
    return '${start <= 0 ? '/' : path.substring(0, start)}${RetrecDefaultRedactionRules.redactedValue}';
  }

  String redactLiteral(String value, {required bool query}) {
    if (RetrecUrlUserInfoSanitizerService.hasAmbiguousLogin(value)) return RetrecDefaultRedactionRules.redactedValue;
    final stripped = value.contains('@') ? RetrecUrlUserInfoSanitizerService.withoutUserInfo(value) : value;
    if (stripped == null) return RetrecDefaultRedactionRules.redactedValue;
    final equals = stripped.indexOf('=');
    if (equals < 0) return stripped;
    if (query && equals > 0 && _rule(stripped.substring(0, equals)) != RetrecRedactionRule.keep) {
      return RetrecDefaultRedactionRules.redactedValue;
    }
    final rewritten = _redactUrlParameters(stripped);
    // A redirect value can itself be a form without a leading '?'. Inspect the first key
    // after each '=' on every decoding pass. Never copy a partly redacted nested form.
    final start = query ? 0 : _nextDelimiter(rewritten, 0, isQuestionMark: true);
    if (start < 0) return rewritten;
    var separator = rewritten.indexOf('=', start);
    while (separator >= 0) {
      final next = rewritten.indexOf('=', separator + 1);
      if (next < 0) break;
      if (next > separator + 1) {
        final name = rewritten.substring(separator + 1, next);
        if (_nextDelimiter(name, 0, isQuestionMark: true) < 0 && _rule(name) != RetrecRedactionRule.keep) {
          return RetrecDefaultRedactionRules.redactedValue;
        }
      }
      separator = next;
    }
    return rewritten;
  }

  /// [decoded], or `RetrecApiRequestBuilder.redactedValue` when it holds a redacted or skipped parameter and [rawValue]
  /// writes URL delimiters both as they are and escaped (`/cb?password%3Da%23b`, `/cb?q=1%26token=a%23b`). Neither
  /// spelling then shows where that parameter ends, and a secret can run past the end its decoded form gives it, so no
  /// part is kept. A fully escaped value keeps its public siblings. URL user information alone is no parameter: the
  /// check compares against [decoded] without it, which the later check strips. Linear: a bounded number of scans.
  String unambiguous(String rawValue, String decoded) {
    final isMixed = _escapedBoundary.hasMatch(rawValue) && _literalBoundary.hasMatch(rawValue);
    if (!isMixed) return decoded;
    final withoutUserInfo = decoded.contains('@')
        ? RetrecUrlUserInfoSanitizerService.withoutUserInfo(decoded)
        : decoded;
    if (redactLiteral(decoded, query: true) == withoutUserInfo) return decoded;
    return RetrecDefaultRedactionRules.redactedValue;
  }

  // Inspect up to two further encodings without recording the decoded spelling.
  // Apply the original rule too, including a literal plus in an already decoded name.
  // A redact is latched so that a skip found in a later pass still takes precedence.
  // A request query key ([isKey]) is checked on each pass with [_keyRule].
  RetrecRedactionRule queryRule(String name, {bool isKey = false}) {
    var rule = RetrecRedactionRule.keep;
    for (var depth = 0; ; depth++) {
      final nameRule = isKey ? _keyRule(name) : _nameRule(name);
      if (nameRule == RetrecRedactionRule.skip) return RetrecRedactionRule.skip;
      if (nameRule == RetrecRedactionRule.redact) rule = RetrecRedactionRule.redact;
      if (!name.contains('%')) return rule;
      final decoded = RetrecDefaultRedactionRules.decodeUrlComponent(name, lenient: true);
      if (decoded == name) return rule;
      if (decoded == null || depth == 2) return RetrecRedactionRule.redact;
      name = decoded;
    }
  }

  /// The URL-encoded form [body] with its fields redacted and skipped by the rules of a query. Fields are split at `&`,
  /// a name ends at its first `=`. A redacted field, one whose name cannot be read (an escape that is not two hex digits
  /// or not UTF-8), and one whose decoded value holds a private parameter or URL user information keeps its name and
  /// loses its whole value. A skipped field is left out, and so is one whose name itself holds such a parameter or user
  /// information. With [isTruncated], a last field cut before its `=` has only a part of its name and is left out, and
  /// one whose value would be a login if an `@` followed is redacted: the cut may have removed that `@`.
  /// `null` when user information runs across fields, so no field can be told to be public. Linear in the length.
  String? redactForm(String body, {required bool isTruncated}) {
    if (_hasSplitUserInfo(body)) return null;
    final fields = <String>[];
    var start = 0;
    while (start <= body.length) {
      var end = body.indexOf('&', start);
      if (end < 0) end = body.length;
      final nameEnd = RetrecDefaultRedactionRules.findCodeUnit(body, 0x3D, start, end);
      final isNameCut = isTruncated && end == body.length && nameEnd == end;
      var field = isNameCut ? null : _redactedField(body, start, nameEnd, end);
      if (field != null && isTruncated && end == body.length) {
        final continued = '${body.substring(start).replaceFirst(_cutEscape, '')}%40x';
        final redacted = _redactedField(continued, 0, nameEnd - start, continued.length);
        if (redacted != continued) field = redacted;
      }
      if (field != null) fields.add(field);
      start = end + 1;
    }
    return fields.join('&');
  }

  static bool _hasSplitUserInfo(String body) {
    if (!RetrecUrlUserInfoSanitizerService.hasAtOrSplitEscape(body)) return false;
    if (RetrecUrlUserInfoSanitizerService.hasSplitEscape(body)) return true;
    return RetrecUrlUserInfoSanitizerService.withoutSplitQueryUserInfo(body, <int>[], <int>[]).truncated;
  }

  String? _redactedField(String body, int start, int nameEnd, int end) {
    final encodedName = body.substring(start, nameEnd);
    final redacted = '$encodedName=${RetrecDefaultRedactionRules.redactedValue}';
    if (RetrecUrlUserInfoSanitizerService.hasAmbiguousLogin(encodedName)) return null;
    final name = RetrecDefaultRedactionRules.decodeUrlComponent(encodedName);
    if (name == null) return redacted;
    final rule = queryRule(name, isKey: true);
    if (rule == RetrecRedactionRule.skip || sanitize(name, query: true) != name) return null;
    if (rule == RetrecRedactionRule.redact || RetrecDefaultRedactionRules.hasMalformedEscape(encodedName)) {
      return redacted;
    }
    if (nameEnd == end) return encodedName;
    final encodedValue = body.substring(nameEnd + 1, end);
    final value = RetrecDefaultRedactionRules.decodeUrlComponent(encodedValue, lenient: true);
    final isPrivate =
        value == null ||
        redactLiteral(encodedValue, query: true) != encodedValue ||
        sanitize(value, query: true) != value;
    return isPrivate ? redacted : body.substring(start, end);
  }

  /// The value is cut into pairs at `&` and `#`, the first starting after the first `?`, `&` or `#`; the part before
  /// it is kept. A redacted pair is masked whole, as on Android. A pair that is kept is also checked after each `?` in
  /// it, so a value joined from several header fields or a URL nested in a parameter cannot hide a parameter. A
  /// dropped pair takes the `&` before it, or, directly after a `?` or `#`, the `&` after it, so a single URL gives the
  /// Android output. Every character is scanned a bounded number of times, so header values cost linear time.
  String _redactUrlParameters(String value) {
    var start = _nextDelimiter(value, 0, isQuestionMark: true);
    if (start < 0) return value;
    final output = _Rewrite(value)..copy(0, start);
    var hasPair = true;
    while (start >= 0) {
      final next = _nextDelimiter(value, start + 1, isQuestionMark: false);
      final end = next < 0 ? value.length : next;
      final isAmpersand = value.codeUnitAt(start) == 0x26;
      if (!isAmpersand) {
        output.copy(start, start + 1);
        hasPair = false;
      }
      final nameEnd = RetrecDefaultRedactionRules.findCodeUnit(value, 0x3D, start + 1, end);
      final rule = _rule(value.substring(start + 1, nameEnd));
      if (rule != RetrecRedactionRule.skip) {
        if (isAmpersand && hasPair) output.copy(start, start + 1);
        hasPair = true;
        if (rule == RetrecRedactionRule.redact) {
          output
            ..copy(start + 1, nameEnd)
            ..write('=${RetrecDefaultRedactionRules.redactedValue}');
        } else {
          _keepPair(value, start + 1, end, output);
        }
      }
      start = next;
    }
    return output.result;
  }

  static int _nextDelimiter(String value, int from, {required bool isQuestionMark}) {
    for (var index = from; index < value.length; index++) {
      final unit = value.codeUnitAt(index);
      if (unit == 0x26 || unit == 0x23 || (isQuestionMark && unit == 0x3F)) return index;
    }
    return -1;
  }

  /// A candidate's name after a `?` runs to the next `=` or `?`. A skipped candidate drops the rest of the pair, a
  /// redacted one masks it.
  void _keepPair(String value, int from, int end, _Rewrite output) {
    var mark = RetrecDefaultRedactionRules.findCodeUnit(value, 0x3F, from, end);
    while (mark < end) {
      var nameEnd = mark + 1;
      while (nameEnd < end && value.codeUnitAt(nameEnd) != 0x3D && value.codeUnitAt(nameEnd) != 0x3F) {
        nameEnd++;
      }
      final rule = _rule(value.substring(mark + 1, nameEnd));
      if (rule == RetrecRedactionRule.skip) {
        output.copy(from, mark + 1);
        return;
      }
      if (rule == RetrecRedactionRule.redact) {
        output
          ..copy(from, nameEnd)
          ..write('=${RetrecDefaultRedactionRules.redactedValue}');
        return;
      }
      mark = RetrecDefaultRedactionRules.findCodeUnit(value, 0x3F, nameEnd, end);
    }
    output.copy(from, end);
  }

  /// A name whose percent escapes are not UTF-8 is redacted.
  RetrecRedactionRule _rule(String encodedName) {
    final decoded = RetrecDefaultRedactionRules.decodeUrlComponent(encodedName);
    if (decoded == null) return RetrecRedactionRule.redact;
    return queryRule(decoded);
  }

  /// The rule of a request query key, which holds a URL when a whole URL is the query and is split at its first `=`:
  /// `?https://host/cb?token=value` has the key `https://host/cb?token`, whose value is the token. The key takes its
  /// own rule and that of each name after a `?`, `&` or `#` in it (decoding can add `&` and `#`), as [_keepPair] checks
  /// a pair in a header value; a skipped name wins. Each character is scanned a bounded number of times.
  RetrecRedactionRule _keyRule(String key) {
    var rule = _nameRule(key);
    var start = _nextDelimiter(key, 0, isQuestionMark: true);
    while (start >= 0 && rule != RetrecRedactionRule.skip) {
      final next = _nextDelimiter(key, start + 1, isQuestionMark: true);
      final end = next < 0 ? key.length : next;
      final nameRule = end > start + 1 ? _nameRule(key.substring(start + 1, end)) : RetrecRedactionRule.keep;
      if (nameRule != RetrecRedactionRule.keep) rule = nameRule;
      start = next;
    }
    return rule;
  }

  // Every checked name passes here, so this stays linear in the name's length. Dots split a key path
  // (`auth.password`, `items.0.token`) like brackets, but not a name with `/`, `:` or `@`: the first
  // name of a nested form can be a URL, host and port or address (`https://auth.token.example/cb?x`).
  // A `;` splits too, and the text after the last one is also a whole name: an HTML-escaped ampersand (`&amp;`,
  // `&#38;`, `&#x26;`) leaves `amp;` before the name that a browser reads. Names and parts also count without
  // whitespace at either end (`& token=`): PHP ignores it before a name. Two neighbouring parts also count joined, with
  // and without an underscore: `card[number]` is `card_number`, though `number` alone is public. Only the rule changes;
  // the name is recorded as written.
  RetrecRedactionRule _nameRule(String name) {
    final folded = RetrecDefaultRedactionRules.foldName(name).replaceAll(_invisible, '');
    final semicolon = folded.lastIndexOf(';');
    var rule = RetrecRedactionRule.keep;
    for (final whole in <String>[folded, folded.trim(), if (semicolon >= 0) folded.substring(semicolon + 1).trim()]) {
      if (_skippedParameters.contains(whole)) return RetrecRedactionRule.skip;
      if (_isRedacted(whole) || RetrecDefaultRedactionRules.isDefaultWholeParameter(whole)) {
        rule = RetrecRedactionRule.redact;
      }
    }
    final splitsDots = folded.contains('.') && !folded.contains('/') && !folded.contains(':') && !folded.contains('@');
    if (!splitsDots && semicolon < 0 && !folded.contains('[') && !folded.contains(']')) return rule;
    var start = 0;
    String? previous;
    for (var index = 0; index <= folded.length; index++) {
      if (index < folded.length) {
        final unit = folded.codeUnitAt(index);
        if (unit != 0x5B && unit != 0x5D && unit != 0x3B && (unit != 0x2E || !splitsDots)) continue;
      }
      if (index > start) {
        final part = folded.substring(start, index).trim();
        for (final name in <String>[
          part,
          if (previous != null) ...<String>['${previous}_$part', '$previous$part'],
        ]) {
          if (_skippedParameters.contains(name)) return RetrecRedactionRule.skip;
          if (_isRedacted(name)) rule = RetrecRedactionRule.redact;
        }
        previous = part;
      }
      start = index + 1;
    }
    return rule;
  }

  bool _isRedacted(String foldedName) =>
      _redactedParameters.contains(foldedName) || RetrecDefaultRedactionRules.isDefaultPartParameter(foldedName);
}

/// The rewritten header value: the original string itself while the output only copies it in order.
final class _Rewrite {
  _Rewrite(this._value);

  final String _value;
  StringBuffer? _buffer;
  int _end = 0;

  void copy(int from, int to) {
    if (_buffer == null && from == _end) {
      _end = to;
      return;
    }
    write(_value.substring(from, to));
  }

  void write(String text) => (_buffer ??= StringBuffer(_value.substring(0, _end))).write(text);

  String get result => _buffer?.toString() ?? (_end == _value.length ? _value : _value.substring(0, _end));
}
