import '../../model/coryn_redaction_rule.dart';
import 'coryn_default_redaction_rules.dart';
import 'coryn_url_userinfo_sanitizer_service.dart';

/// Internal service applying parameter/header redaction, nested URL sanitization, and form-body privacy classification.
final class CorynParameterRedactorService {
  CorynParameterRedactorService(this._skippedParameters, this._redactedParameters);

  static final _encodedDelimiter = RegExp(r'%(?:23|25|26|2[fF]|3[dDfF]|40)');
  static final _literalBoundary = RegExp(r'[/?=:@]');
  static final _escapedBoundary = RegExp(r'%(?:23|26|3[dDfF])');

  final Set<String> _skippedParameters;
  final Set<String> _redactedParameters;

  // Inspect encoded redirects without ever sending their decoded form or guessing which
  // encoded substring to replace. Limit work even for deeply nested or malformed escapes.
  String sanitize(String value, {bool query = false}) {
    final literal = redactLiteral(value, query: query);
    var candidate = literal;
    for (var depth = 0; _encodedDelimiter.hasMatch(candidate); depth++) {
      if (depth == 2) return CorynDefaultRedactionRules.redactedValue;
      try {
        candidate = Uri.decodeComponent(candidate);
      } on FormatException {
        return CorynDefaultRedactionRules.redactedValue;
      } on ArgumentError {
        return CorynDefaultRedactionRules.redactedValue;
      }
      if (redactLiteral(candidate, query: query) != candidate) return CorynDefaultRedactionRules.redactedValue;
    }
    return literal;
  }

  String redactLiteral(String value, {required bool query}) {
    if (CorynUrlUserInfoSanitizerService.hasAmbiguousLogin(value)) return CorynDefaultRedactionRules.redactedValue;
    final stripped = value.contains('@') ? CorynUrlUserInfoSanitizerService.withoutUserInfo(value) : value;
    if (stripped == null) return CorynDefaultRedactionRules.redactedValue;
    final equals = stripped.indexOf('=');
    if (equals < 0) return stripped;
    if (query && equals > 0 && _rule(stripped.substring(0, equals)) != CorynRedactionRule.keep) {
      return CorynDefaultRedactionRules.redactedValue;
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
        if (_nextDelimiter(name, 0, isQuestionMark: true) < 0 && _rule(name) != CorynRedactionRule.keep) {
          return CorynDefaultRedactionRules.redactedValue;
        }
      }
      separator = next;
    }
    return rewritten;
  }

  /// [decoded], or `CorynApiRequestBuilder.redactedValue` when it holds a redacted or skipped parameter and [rawValue]
  /// writes URL delimiters both as they are and escaped (`/cb?password%3Da%23b`, `/cb?q=1%26token=a%23b`). Neither
  /// spelling then shows where that parameter ends, and a secret can run past the end its decoded form gives it, so no
  /// part is kept. A fully escaped value keeps its public siblings. URL user information alone is no parameter: the
  /// check compares against [decoded] without it, which the later check strips. Linear: a bounded number of scans.
  String unambiguous(String rawValue, String decoded) {
    final isMixed = _escapedBoundary.hasMatch(rawValue) && _literalBoundary.hasMatch(rawValue);
    if (!isMixed) return decoded;
    final withoutUserInfo = decoded.contains('@') ? CorynUrlUserInfoSanitizerService.withoutUserInfo(decoded) : decoded;
    if (redactLiteral(decoded, query: true) == withoutUserInfo) return decoded;
    return CorynDefaultRedactionRules.redactedValue;
  }

  // Inspect up to two further encodings without recording the decoded spelling.
  // Apply the original rule too, including a literal plus in an already decoded name.
  // A redact is latched so that a skip found in a later pass still takes precedence.
  // A request query key ([isKey]) is checked on each pass with [_keyRule].
  CorynRedactionRule queryRule(String name, {bool isKey = false}) {
    var rule = CorynRedactionRule.keep;
    for (var depth = 0; ; depth++) {
      final nameRule = isKey ? _keyRule(name) : _nameRule(name);
      if (nameRule == CorynRedactionRule.skip) return CorynRedactionRule.skip;
      if (nameRule == CorynRedactionRule.redact) rule = CorynRedactionRule.redact;
      if (!name.contains('%')) return rule;
      final decoded = CorynDefaultRedactionRules.decodeUrlComponent(name, lenient: true);
      if (decoded == name) return rule;
      if (decoded == null || depth == 2) return CorynRedactionRule.redact;
      name = decoded;
    }
  }

  /// Whether the URL-encoded form [body] has a field name that `parameters` would not keep as a query key: one that
  /// [CorynUrlUserInfoSanitizerService.hasAmbiguousLogin] reads, that [sanitize] changes or that [queryRule] redacts
  /// or skips, once decoded as a form decodes it. A name whose escapes are not two hex digits or not UTF-8 counts too,
  /// and so does one that is redacted or skipped only without its surrounding whitespace. Fields are split at `&`, a
  /// name ends at its first `=`. Changes no state of the report. Linear: each name is read a bounded number of times.
  bool isPrivateForm(String body) {
    var start = 0;
    while (start < body.length) {
      var end = body.indexOf('&', start);
      if (end < 0) end = body.length;
      final nameEnd = CorynDefaultRedactionRules.findCodeUnit(body, 0x3D, start, end);
      if (nameEnd > start && _isPrivateFormName(body.substring(start, nameEnd))) return true;
      start = end + 1;
    }
    return false;
  }

  bool _isPrivateFormName(String encodedName) {
    if (CorynDefaultRedactionRules.hasMalformedEscape(encodedName) ||
        CorynUrlUserInfoSanitizerService.hasAmbiguousLogin(encodedName)) {
      return true;
    }
    final name = CorynDefaultRedactionRules.decodeUrlComponent(encodedName);
    if (name == null) return true;
    // [_nameRule] also reads each name without whitespace at either end.
    return sanitize(name, query: true) != name || queryRule(name, isKey: true) != CorynRedactionRule.keep;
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
      final nameEnd = CorynDefaultRedactionRules.findCodeUnit(value, 0x3D, start + 1, end);
      final rule = _rule(value.substring(start + 1, nameEnd));
      if (rule != CorynRedactionRule.skip) {
        if (isAmpersand && hasPair) output.copy(start, start + 1);
        hasPair = true;
        if (rule == CorynRedactionRule.redact) {
          output
            ..copy(start + 1, nameEnd)
            ..write('=${CorynDefaultRedactionRules.redactedValue}');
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
    var mark = CorynDefaultRedactionRules.findCodeUnit(value, 0x3F, from, end);
    while (mark < end) {
      var nameEnd = mark + 1;
      while (nameEnd < end && value.codeUnitAt(nameEnd) != 0x3D && value.codeUnitAt(nameEnd) != 0x3F) {
        nameEnd++;
      }
      final rule = _rule(value.substring(mark + 1, nameEnd));
      if (rule == CorynRedactionRule.skip) {
        output.copy(from, mark + 1);
        return;
      }
      if (rule == CorynRedactionRule.redact) {
        output
          ..copy(from, nameEnd)
          ..write('=${CorynDefaultRedactionRules.redactedValue}');
        return;
      }
      mark = CorynDefaultRedactionRules.findCodeUnit(value, 0x3F, nameEnd, end);
    }
    output.copy(from, end);
  }

  /// A name whose percent escapes are not UTF-8 is redacted.
  CorynRedactionRule _rule(String encodedName) {
    final decoded = CorynDefaultRedactionRules.decodeUrlComponent(encodedName);
    if (decoded == null) return CorynRedactionRule.redact;
    return queryRule(decoded);
  }

  /// The rule of a request query key, which holds a URL when a whole URL is the query and is split at its first `=`:
  /// `?https://host/cb?token=value` has the key `https://host/cb?token`, whose value is the token. The key takes its
  /// own rule and that of each name after a `?`, `&` or `#` in it (decoding can add `&` and `#`), as [_keepPair] checks
  /// a pair in a header value; a skipped name wins. Each character is scanned a bounded number of times.
  CorynRedactionRule _keyRule(String key) {
    var rule = _nameRule(key);
    var start = _nextDelimiter(key, 0, isQuestionMark: true);
    while (start >= 0 && rule != CorynRedactionRule.skip) {
      final next = _nextDelimiter(key, start + 1, isQuestionMark: true);
      final end = next < 0 ? key.length : next;
      final nameRule = end > start + 1 ? _nameRule(key.substring(start + 1, end)) : CorynRedactionRule.keep;
      if (nameRule != CorynRedactionRule.keep) rule = nameRule;
      start = next;
    }
    return rule;
  }

  // Every checked name passes here, so this stays linear in the name's length. Dots split a key path
  // (`auth.password`, `items.0.token`) like brackets, but not a name with `/`, `:` or `@`: the first
  // name of a nested form can be a URL, host and port or address (`https://auth.token.example/cb?x`).
  // A `;` splits too, and the text after the last one is also a whole name: an HTML-escaped ampersand (`&amp;`,
  // `&#38;`, `&#x26;`) leaves `amp;` before the name that a browser reads. Names and parts also count without
  // whitespace at either end (`& token=`): PHP ignores it before a name. Only the rule changes; the name is recorded as
  // written.
  CorynRedactionRule _nameRule(String name) {
    final folded = CorynDefaultRedactionRules.foldName(name);
    final semicolon = folded.lastIndexOf(';');
    var rule = CorynRedactionRule.keep;
    for (final whole in <String>[folded, folded.trim(), if (semicolon >= 0) folded.substring(semicolon + 1).trim()]) {
      if (_skippedParameters.contains(whole)) return CorynRedactionRule.skip;
      if (_redactedParameters.contains(whole) ||
          CorynDefaultRedactionRules.wholeNameDefaultUrlParameters.contains(whole)) {
        rule = CorynRedactionRule.redact;
      }
    }
    final splitsDots = folded.contains('.') && !folded.contains('/') && !folded.contains(':') && !folded.contains('@');
    if (!splitsDots && semicolon < 0 && !folded.contains('[') && !folded.contains(']')) return rule;
    var start = 0;
    for (var index = 0; index <= folded.length; index++) {
      if (index < folded.length) {
        final unit = folded.codeUnitAt(index);
        if (unit != 0x5B && unit != 0x5D && unit != 0x3B && (unit != 0x2E || !splitsDots)) continue;
      }
      if (index > start) {
        final part = folded.substring(start, index).trim();
        if (_skippedParameters.contains(part)) return CorynRedactionRule.skip;
        if (_redactedParameters.contains(part)) rule = CorynRedactionRule.redact;
      }
      start = index + 1;
    }
    return rule;
  }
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
