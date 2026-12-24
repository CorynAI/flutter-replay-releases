import 'retrec_default_redaction_rules.dart';

/// Internal service detecting and stripping URL authority user information (including escaped and split-query logins).
abstract final class RetrecUrlUserInfoSanitizerService {
  // Headers may contain relative references, joined fields or nested URLs, not just a single URI.
  static final _userInfo = RegExp(r'//[^/?#\s<>"]*@');
  static final _whitespace = RegExp(r'\s');

  static final _backslash = RegExp(r'\\|%(?:25)*5C', caseSensitive: false);
  static final _escapedBackslash = RegExp('%(?:25)*5C', caseSensitive: false);
  // The lookbehinds keep a long run of backslashes linear: only its first one starts an attempt.
  static final _unicodeAt = RegExp(r'(?<!\\)\\+u0040', caseSensitive: false);
  static final _unicodeSlash = RegExp(r'(?<!\\)\\+u002F', caseSensitive: false);
  static final _mixedAuthority = RegExp(r'(?<=[a-z0-9]{2}):/*\\[\\/]*', caseSensitive: false);
  static final _escapedSlash = RegExp(r'(?<!\\)\\+/');

  /// An `@` as written or escaped to any depth (`%40`, `%2540`), which a decoding pass can turn into an `@`, or an
  /// escaped `%` followed by an escape, directly or after one hex digit, which [_splitEscape] checks further. A query
  /// with neither, as most are, skips both checks.
  static final _atOrSplitEscape = RegExp('@|%(?:25)*40|%25(?:25)*[0-9A-Fa-f]?%');
  static const String _escapedHexDigit = '%(?:25)*(?:3[0-9]|4[1-6]|6[1-6])';

  /// An escape whose hex digits are escaped themselves, so that only a later decoding pass forms it: an escaped `%`
  /// followed by two hex digits, one or both escaped (`%2525%2534%2530` decodes to `%25%34%30`, then `%40`, then `@`).
  /// Read one character at a time, as the other checks read escapes, it hides any delimiter. Standard encoders never
  /// escape digits or letters and `Uri` decodes such escapes as it parses, so only an unusual encoder between two
  /// others writes one.
  static final _splitEscape = RegExp(
    '%25(?:25)*(?:$_escapedHexDigit(?:[0-9A-Fa-f]|$_escapedHexDigit)|[0-9A-Fa-f]$_escapedHexDigit)',
  );
  static const int _invalidPort = 4;

  static bool hasAtOrSplitEscape(String query) => _atOrSplitEscape.hasMatch(query);
  static bool hasSplitEscape(String query) => _splitEscape.hasMatch(query);

  /// Recognize a login before decoding loses the distinction between a literal path and an escape in
  /// the authority. A space can split the login, and a numeric prefix before an escaped slash can look
  /// like a port. A fully encoded URL has its own encoded path delimiters. Scan each spelling once.
  /// An escaped space is any character that ends user information ([_endsUserInfo]), also one whose UTF-8 bytes
  /// are escaped (U+2003 `%E2%80%83`, U+3000 `%E3%80%80`), at any depth.
  static bool hasAmbiguousLogin(String value) {
    if (!value.contains('%40') && !value.contains('%25') && !value.contains('@') && !value.contains('u0040')) {
      return false;
    }
    if (_backslash.hasMatch(value)) {
      final slashes = _withSlashes(value);
      if (slashes != value) {
        if (withoutUserInfo(slashes) != slashes) return true;
        value = slashes;
      }
    }
    var slash = false;
    var authority = -1;
    var literalAuthority = false;
    var special = false;
    var hasPort = false;
    var numericPort = false;
    var literalCut = false;
    for (var i = 0; i < value.length; i++) {
      var unit = value.codeUnitAt(i);
      var escaped = false;
      if (unit == 0x25 && i + 2 < value.length) {
        // A delimiter can be escaped one level deeper than the slash it follows.
        while (value.startsWith('25', i + 1) && i + 4 < value.length) {
          i += 2;
        }
        final high = RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(i + 1));
        final low = RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(i + 2));
        if (high >= 0 && low >= 0) {
          unit = high * 16 + low;
          escaped = true;
          i += 2;
          // Only an authority reads spaces. Any other sequence is still read byte by byte, as before.
          if (authority >= 0 && unit >= 0xC0 && unit < 0xF0) {
            final end = _escapedSpaceEnd(value, unit, i + 1);
            if (end >= 0) {
              unit = 0x20;
              i = end;
            }
          }
        }
      }
      if (authority >= 0) {
        if (unit == 0x40) {
          if (special && (escaped || !literalAuthority || literalCut)) return true;
          authority = -1;
        } else if (unit == 0x2F || unit == 0x3F || unit == 0x23) {
          if (special || (escaped && literalAuthority) || (hasPort && !numericPort)) {
            // A second escaped slash still belongs to the login. Starting a new URL here loses its prefix.
            if (numericPort || slash) special = true;
            if (!escaped) literalCut = true;
          } else {
            authority = -1;
          }
        } else if (!escaped && _endsUserInfo(unit)) {
          // A complete host (optionally with a port) followed by prose or another Link is public.
          if (!special && !_hasInvalidPort(value, authority, i)) authority = -1;
          special = true;
          literalCut = true;
        } else if (unit == 0x3A) {
          hasPort = true;
          numericPort = true;
        } else if (unit == 0x5D) {
          // Colons inside an IPv6 literal are part of the address.
          hasPort = numericPort = false;
        } else {
          if (unit < 0x30 || unit > 0x39) numericPort = false;
          if (_endsUserInfo(unit) || (unit == 0x2B && !escaped)) special = true;
        }
      } else if (slash && unit == 0x2F) {
        authority = i + 1;
        literalAuthority = !escaped && value.codeUnitAt(i - 1) == 0x2F;
        special = false;
        hasPort = numericPort = literalCut = false;
      }
      slash = unit == 0x2F;
    }
    return false;
  }

  /// [value] with the slashes and `@` that JSON escapes once or more (`https:\/\/`, `https:\\/\\/`, `\u002F`) as plain
  /// ones, also slashes written as backslashes after a scheme (`https:\\`, `https:/\`), which browsers read as `//`.
  static String _withSlashes(String value) => value
      .replaceAll(_escapedBackslash, r'\')
      .replaceAll(_unicodeAt, '@')
      .replaceAll(_unicodeSlash, '/')
      .replaceAll(_mixedAuthority, '://')
      .replaceAll(_escapedSlash, '/');

  /// [value] without URL user information. [_userInfo] stops at the first `/`, `?` or `#`, which a password written
  /// into a URL without escaping (or decoded from a query value) can hold. The authority before it then has a port that
  /// is not a number (`//user:pass/word@host`), so such user information runs to the last `@` before whitespace, `<`,
  /// `>` or `"`. A host with a numeric port or none keeps an address in its path (`//host:8443/u/me@example.com`).
  /// Null when removing any of it could cut a URL parameter ([_cutCheck]). Every character is scanned a bounded number
  /// of times.
  static String? withoutUserInfo(String value) {
    var checked = 0;
    final stripped = value.replaceAllMapped(_userInfo, (Match match) {
      if (checked >= 0) checked = _cutCheck(value, match.start + 2, match.end - 1, checked);
      return '//';
    });
    if (checked < 0) return null;
    if (!stripped.contains('@')) return stripped;
    StringBuffer? output;
    var copied = 0;
    var from = 0;
    var segmentEnd = 0;
    var lastAt = -1;
    checked = 0;
    for (var slashes = stripped.indexOf('//'); slashes >= 0; slashes = stripped.indexOf('//', from)) {
      final authority = slashes + 2;
      var end = authority;
      while (end < stripped.length && !_endsAuthority(stripped.codeUnitAt(end))) {
        end++;
      }
      from = end;
      final delimiter = end < stripped.length ? stripped.codeUnitAt(end) : 0;
      final isCut = delimiter == 0x2F || delimiter == 0x3F || delimiter == 0x23;
      if (!isCut || !_hasInvalidPort(stripped, authority, end)) continue;
      // The last '@' of the segment is found once for all authorities in it, which keeps the scan linear.
      if (end >= segmentEnd) {
        lastAt = -1;
        for (segmentEnd = end; segmentEnd < stripped.length; segmentEnd++) {
          final unit = stripped.codeUnitAt(segmentEnd);
          if (_endsUserInfo(unit)) break;
          if (unit == 0x40) lastAt = segmentEnd;
        }
      }
      if (lastAt < end) continue;
      checked = _cutCheck(stripped, authority, lastAt, checked);
      if (checked < 0) return null;
      (output ??= StringBuffer()).write(stripped.substring(copied, authority));
      copied = from = lastAt + 1;
    }
    if (output == null) return stripped;
    output.write(stripped.substring(copied));
    return output.toString();
  }

  /// [query] without user information that a raw `&` in its password splits over several entries. Each character is
  /// read whole, as repeated decoding passes read it ([_escapedUnit]): user information starts after a `//` as written
  /// or escaped (`%2F%2F`) and runs to the last `@` before whitespace, `<`, `>`, `"` or a `/`, `?` or `#` escaped no
  /// deeper than that `//`. Before any `@`, a port that is not a number keeps such a delimiter in the password
  /// (`//u:p/a&b%40host`). It ends at the last `@` escaped no deeper than the `//` (a shallow one), else at the last
  /// `@` (`//user:a&b%40host`). It is removed when it crosses a `&` before any shallow `@` and either its text before
  /// the first `&` has a port that is not a number (also after an escaped `:`) or its `@` lies in a key (no `=` after
  /// the last `&`). Removing it joins those entries, so the report is marked truncated. Any other user information is
  /// left to each entry: it can be a URL followed by an address (`next=https://host&to=me%40example.com`), also one
  /// whose user information already ended at a shallow `@` before the first `&` (`https://user:pass@host&to=me@x`);
  /// the entries from that first `&` are then read again for user information escaped deeper
  /// (`next=https://host&to=https%3A%2F%2Fuser%3Aa&b%40host`). If before its first `&` it has a shallow `@`, or any `@`
  /// after an `=`, its position in the result after the `//` is added to [logins], so that an entry whose key holds
  /// that `//` is left out (`?https://user:a=b%40host`). A deeper `@` in the key alone is left to the decoded key's
  /// check. If the last entry that removed user information reaches assigns a value, before or after the `@`
  /// (`&token=abc@host`, `&list[a@b]=c`), the joined entry would show the rest of that value: its position in the
  /// result is added to [omitted] to leave it out. The removed text is still decoded, so an escape in it that is not
  /// UTF-8 fails the query as anywhere else. Linear: each character is read a bounded number of times.
  static ({String query, bool truncated}) withoutSplitQueryUserInfo(String query, List<int> omitted, List<int> logins) {
    StringBuffer? output;
    var truncated = false;
    var copied = 0;
    var slashEnd = -1;
    var slashDepth = 0;
    // The user information being read starts at [authority] (-1 for none), after a '//' escaped [depth] times.
    var authority = -1;
    var depth = 0;
    var firstAmpersand = -1;
    var lastAmpersand = -1;
    var isAssigned = false;
    var hasEarlyShallowAt = false;
    var hasEarlyLogin = false;
    var port = 0;
    // The end of the '@' it ends at so far, the last '&' before that '@' and whether an '=' follows that '&'.
    var atEnd = -1;
    var isAtShallow = false;
    var atAmpersand = -1;
    var isAtAssigned = false;
    for (var index = 0; ;) {
      final isEnd = index == query.length;
      var unit = isEnd ? -1 : query.codeUnitAt(index);
      var unitDepth = 0;
      var next = index + 1;
      // As [_escapedUnit] reads it, then past the whole escape: '%2540' is an '@' escaped twice. Deeper escapes count as
      // three, the most that the query's decoding and the value checks read; this bounds how often text is read again.
      while (unit == 0x25 && next + 1 < query.length) {
        final high = RetrecDefaultRedactionRules.hexDigit(query.codeUnitAt(next));
        final low = high < 0 ? -1 : RetrecDefaultRedactionRules.hexDigit(query.codeUnitAt(next + 1));
        if (low < 0) break;
        unit = high * 16 + low;
        if (unitDepth < 3) unitDepth++;
        next += 2;
      }
      if (authority >= 0) {
        final isShallow = unitDepth <= depth;
        final isDelimiter =
            isShallow && (unit == 0x2F || unit == 0x3F || unit == 0x23) && (atEnd >= 0 || port != _invalidPort);
        if (!isEnd && !isDelimiter && (unitDepth > 0 || !_endsUserInfo(unit))) {
          if (unitDepth == 0 && unit == 0x26) {
            if (firstAmpersand < 0) firstAmpersand = index;
            lastAmpersand = index;
            isAssigned = false;
          } else if (unitDepth == 0 && unit == 0x3D) {
            isAssigned = true;
          } else if (unit == 0x40) {
            if (firstAmpersand < 0) {
              if (isShallow) hasEarlyShallowAt = true;
              if (isShallow || isAssigned) hasEarlyLogin = true;
            }
            if (atEnd < 0 || isShallow || !isAtShallow) {
              atEnd = next;
              isAtShallow = isShallow;
              atAmpersand = lastAmpersand;
              isAtAssigned = isAssigned;
            }
          }
          if (firstAmpersand < 0) port = _portState(port, unit, unitDepth);
          index = next;
          continue;
        }
        // The entries after the first '&' of kept user information, or the text after removed user information, are
        // read again: they can hold user information escaped deeper, which a deeper '/' ends. No '/' read again is
        // escaped as shallow as this '//', so with depths capped each character is read a bounded number of times.
        // A shallow '/' read past before any '@' precedes all text read again: without an '@', text that no delimiter
        // ended is not read again, as all user information in it ended there too, without an '@'.
        var resume = firstAmpersand < 0 || (atEnd < 0 && !isDelimiter) ? index : firstAmpersand;
        if (atEnd >= 0) {
          final crosses = firstAmpersand >= 0 && atEnd > firstAmpersand && !hasEarlyShallowAt;
          if (crosses && (!isAtAssigned || port == _invalidPort)) {
            // Only removed ranges pay this decoding. They do not overlap and hold whole escapes, as the scan reads them.
            Uri.decodeQueryComponent(query.substring(authority, atEnd));
            truncated = true;
            final buffer = (output ??= StringBuffer())..write(query.substring(copied, authority));
            copied = resume = atEnd;
            // The last entry, up to its '&', also with an escaped '=' (`&token%3Dabc@host`). A later removal holds a
            // '&' after that one, so these scans never overlap.
            final rest = RetrecDefaultRedactionRules.findCodeUnit(query, 0x26, atEnd, query.length);
            if (_assigns(query, atAmpersand + 1, rest)) omitted.add(buffer.length);
          } else if (hasEarlyLogin) {
            logins.add(output == null ? authority : output.length + authority - copied);
          }
        }
        authority = -1;
        index = resume;
        continue;
      }
      if (isEnd) break;
      if (unit == 0x2F) {
        // A '/' right after the one before it starts user information, also after an empty one (`///`).
        if (slashEnd == index) {
          authority = next;
          depth = unitDepth > slashDepth ? unitDepth : slashDepth;
          firstAmpersand = lastAmpersand = atEnd = -1;
          isAssigned = hasEarlyShallowAt = hasEarlyLogin = false;
          port = 0;
        }
        slashEnd = next;
        slashDepth = unitDepth;
      }
      index = next;
    }
    if (output == null) return (query: query, truncated: truncated);
    output.write(query.substring(copied));
    return (query: output.toString(), truncated: truncated);
  }

  /// The index of the last digit of the escaped UTF-8 continuation bytes that start at [from] and complete the two- or
  /// three-byte sequence led by [lead], when the character they encode ends user information ([_endsUserInfo]);
  /// otherwise -1. Each byte may be escaped at any depth (`%25E2%2580%2583`), as [hasAmbiguousLogin] reads it. Every
  /// such character is in the BMP, so four-byte sequences are not read. An overlong sequence counts too, which only
  /// adds redaction. Reads at most two escapes, so the scan stays linear.
  static int _escapedSpaceEnd(String value, int lead, int from) {
    final count = lead >= 0xE0 ? 2 : 1;
    var codePoint = lead & (count == 2 ? 0x0F : 0x1F);
    var index = from;
    for (var read = 0; read < count; read++) {
      if (index + 2 >= value.length || value.codeUnitAt(index) != 0x25) return -1;
      while (value.startsWith('25', index + 1) && index + 4 < value.length) {
        index += 2;
      }
      final high = RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(index + 1));
      final low = high < 0 ? -1 : RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(index + 2));
      final byte = low < 0 ? -1 : high * 16 + low;
      if (byte < 0x80 || byte > 0xBF) return -1;
      codePoint = (codePoint << 6) | (byte & 0x3F);
      index += 3;
    }
    return _endsUserInfo(codePoint) ? index - 1 : -1;
  }

  /// -1 when removing user information `value[from..at]`, up to its `@` at [at], could cut a URL parameter: a `&`, `?`
  /// or `#` in it is followed by an `=` before the `@`, or after it before the next `&` or `#` (the rest of a key such
  /// as `&list[a@b]=c`). Inside the user information these also count when escaped, and an `=` also after the `@`
  /// ([_escapedUnit]), as a later decoding pass reads them (`&token%3Dabc@x`). Removing it would show the rest of that
  /// parameter's value. Otherwise the end of the checked text after an `@`: none of it before [checked] holds an `=`,
  /// so calls in order scan each character a bounded number of times.
  static int _cutCheck(String value, int from, int at, int checked) {
    var hasDelimiter = false;
    for (var index = from; index < at; index++) {
      final unit = _escapedUnit(value, index, at);
      if (hasDelimiter && (unit == 0x3D || unit < 0)) return -1;
      if (unit == 0x26 || unit == 0x3F || unit == 0x23 || unit < 0) hasDelimiter = true;
    }
    if (!hasDelimiter || at < checked) return checked;
    var end = at + 1;
    while (end < value.length && value.codeUnitAt(end) != 0x26 && value.codeUnitAt(end) != 0x23) {
      end++;
    }
    return _assigns(value, at + 1, end) ? -1 : end;
  }

  /// Whether `value[from..to)` holds an `=`, also escaped ([_escapedUnit]).
  static bool _assigns(String value, int from, int to) {
    for (var index = from; index < to; index++) {
      final unit = _escapedUnit(value, index, to);
      if (unit == 0x3D || unit < 0) return true;
    }
    return false;
  }

  /// The character at [index] as repeated decoding passes read it: `%3D` and `%253D` are `=`. -1 for an escaped `%` that
  /// starts no escape (`%25%33D`), which a later pass can still turn into a delimiter. The `2` and `5` digits that one
  /// call reads hold no `%`, so a scan that calls this at every index stays linear.
  static int _escapedUnit(String value, int index, int to) {
    var unit = value.codeUnitAt(index);
    var isEscaped = false;
    while (unit == 0x25 && index + 2 < to) {
      final high = RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(index + 1));
      final low = high < 0 ? -1 : RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(index + 2));
      if (low < 0) break;
      unit = high * 16 + low;
      isEscaped = true;
      index += 2;
    }
    return unit == 0x25 && isEscaped ? -1 : unit;
  }

  /// Whether `value[from..to)`, the text after `//`, has a port that is not a number: something other than digits
  /// after the first `:` that follows the host, which for an IP literal ends at its `]` (also escaped, `%5D`). An
  /// escaped `:` (`%3A`) never starts a port, so whatever follows it is part of a login (`//user%3A1234/word@host`).
  static bool _hasInvalidPort(String value, int from, int to) {
    var index = from;
    if (_isCharacter(value, index, to, 0x5B)) {
      while (index < to && !_isCharacter(value, index, to, 0x5D)) {
        index++;
      }
    }
    while (index < to && !_isCharacter(value, index, to, 0x3A)) {
      index++;
    }
    if (index < to && value.codeUnitAt(index) == 0x25) return true;
    for (index++; index < to; index++) {
      final unit = value.codeUnitAt(index);
      if (unit < 0x30 || unit > 0x39) return true;
    }
    return false;
  }

  static bool _endsAuthority(int unit) =>
      unit == 0x2F || unit == 0x3F || unit == 0x23 || unit == 0x40 || _endsUserInfo(unit);

  /// A character that [_userInfo] does not match apart from `/`, `?` and `#`: whitespace (as `\s` matches it), `<`,
  /// `>` or `"`.
  static bool _endsUserInfo(int unit) {
    if (unit < 0x80) {
      return unit == 0x20 || (unit >= 0x09 && unit <= 0x0D) || unit == 0x3C || unit == 0x3E || unit == 0x22;
    }
    return _whitespace.hasMatch(String.fromCharCode(unit));
  }

  /// Whether [value] has [unit] at [index], as it is or as a percent escape, before [to].
  static bool _isCharacter(String value, int index, int to, int unit) {
    if (index >= to) return false;
    if (value.codeUnitAt(index) == unit) return true;
    return index + 2 < to &&
        value.codeUnitAt(index) == 0x25 &&
        RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(index + 1)) * 16 +
                RetrecDefaultRedactionRules.hexDigit(value.codeUnitAt(index + 2)) ==
            unit;
  }

  /// The state of reading a host and port as [_hasInvalidPort] reads them, after [unit] escaped [depth] times: 0 at the
  /// start, 1 in an IP literal, 2 in the host, 3 in the port and [_invalidPort] once the port holds anything but digits
  /// as written. An escaped `:` also starts the port, as a later decoding pass reads it.
  static int _portState(int state, int unit, int depth) => switch (state) {
    0 when unit == 0x5B => 1,
    1 => unit == 0x5D ? 2 : 1,
    0 || 2 => unit == 0x3A ? 3 : 2,
    3 => depth == 0 && unit >= 0x30 && unit <= 0x39 ? 3 : _invalidPort,
    _ => _invalidPort,
  };
}
