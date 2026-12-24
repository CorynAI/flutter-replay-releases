import 'dart:collection';

import '../../model/retrec_api_metadata.dart';
import '../../model/retrec_redaction_rule.dart';
import '../content/retrec_http_content_classifier_service.dart';
import '../redaction/retrec_default_redaction_rules.dart';
import '../redaction/retrec_parameter_redactor_service.dart';
import '../redaction/retrec_url_userinfo_sanitizer_service.dart';

/// Port of `RetrecApiRequestMetadataCollector`: the character budget is shared by every map of one report.
final class RetrecApiMetadataCollectorService {
  RetrecApiMetadataCollectorService({
    required this._skippedHeaders,
    required this._redactedHeaders,
    required this._redactor,
  });

  final Set<String> _skippedHeaders;
  final Set<String> _redactedHeaders;
  final RetrecParameterRedactorService _redactor;
  int _remaining = RetrecDefaultRedactionRules.maxTotalCharacters;
  bool _truncated = false;

  String? redactForm(String body, {required bool isTruncated}) => _redactor.redactForm(body, isTruncated: isTruncated);

  /// The endpoint of [url], without the credentials of a URL or query embedded in its path.
  ({String value, bool isTruncated}) endpoint(Uri url) =>
      RetrecHttpContentClassifierService.endpoint(url, sanitizePath: _redactor.sanitizePath);

  /// [headers] with the rules of this collector applied again, for a map a `transform` returned. No limit applies:
  /// the native recorder cuts what is too long.
  Map<String, List<String>> redactedHeaders(Map<String, List<String>> headers) => <String, List<String>>{
    for (final MapEntry(:key, :value) in headers.entries)
      if (!_skippedHeaders.contains(RetrecDefaultRedactionRules.foldName(key)))
        key: _isRedactedHeader(RetrecDefaultRedactionRules.foldName(key))
            ? _redactedValues
            : <String>[for (final text in value) _redactor.sanitize(text)],
  };

  /// As [redactedHeaders], for URL parameters.
  Map<String, List<String>> redactedParameters(Map<String, List<String>> parameters) {
    final result = <String, List<String>>{};
    for (final MapEntry(:key, :value) in parameters.entries) {
      final rule = _redactor.queryRule(key, isKey: true);
      if (rule == RetrecRedactionRule.skip || _redactor.sanitize(key, query: true) != key) continue;
      result[key] = rule == RetrecRedactionRule.redact
          ? _redactedValues
          : <String>[for (final text in value) _redactor.sanitize(text, query: true)];
    }
    return result;
  }

  static List<String> get _redactedValues => <String>[RetrecDefaultRedactionRules.redactedValue];

  bool _isRedactedHeader(String foldedName) =>
      _redactedHeaders.contains(foldedName) || RetrecDefaultRedactionRules.isDefaultHeader(foldedName);

  RetrecApiMetadata headers(List<MapEntry<String, String>> headers) {
    _truncated = false;
    // Keyed by each name's toLowerCase, computed once per header: compared as they are, the keys give the order and
    // merging of comparing lowercase names. An entry keeps its first spelling.
    final entries = SplayTreeMap<String, _MetadataEntry>();
    for (final header in headers) {
      // [RetrecDefaultRedactionRules.foldName] returns this key for an ASCII name. Any other name keeps its own
      // lowercase as key, so `ſ` stays apart from `s` although `foldName` redacts and skips them alike.
      final key = header.key.toLowerCase();
      final name = RetrecDefaultRedactionRules.foldName(header.key, lowercase: key);
      if (_skippedHeaders.contains(name)) continue;
      final shouldContinue = _add(entries, header.key, header.value, key: key, redact: _isRedactedHeader(name));
      if (!shouldContinue) break;
    }
    return _result(entries);
  }

  RetrecApiMetadata parameters(Uri url) {
    _truncated = false;
    final Map<String, List<String>> parameters;
    // Created on first use, so a URL without a query allocates none of the parsing collections.
    late final keysWithUserInfo = <String>{};
    try {
      final query = url.query;
      // Most requests have no query. The result is still a new map, which a `transform` may change.
      if (query.isEmpty) return RetrecApiMetadata(<String, List<String>>{}, false);
      final parsed = _queryParameters(query, keysWithUserInfo);
      // An escape that only a later decoding pass forms (`hasSplitEscape`): as for a query that cannot be decoded.
      if (parsed == null) return RetrecApiMetadata(<String, List<String>>{}, true);
      parameters = parsed;
    } on FormatException {
      // A percent escape that is not UTF-8: no lenient decoding, which could record a redacted value.
      return RetrecApiMetadata(<String, List<String>>{}, true);
    } on ArgumentError {
      // A query that a custom `Uri` did not normalise (a bare '%' or a non-ASCII character), as above.
      return RetrecApiMetadata(<String, List<String>>{}, true);
    }
    final entries = <String, _MetadataEntry>{};
    for (final parameter in parameters.entries) {
      // An encoded URL can also be the entire key of a valueless query entry.
      if (keysWithUserInfo.contains(parameter.key) || _redactor.sanitize(parameter.key, query: true) != parameter.key) {
        _truncated = true;
        continue;
      }
      final rule = _redactor.queryRule(parameter.key, isKey: true);
      if (rule == RetrecRedactionRule.skip) continue;
      var shouldContinue = true;
      for (final value in parameter.value) {
        shouldContinue = _add(entries, parameter.key, value, query: true, redact: rule == RetrecRedactionRule.redact);
        if (!shouldContinue) break;
      }
      if (!shouldContinue) break;
    }
    return _result(entries);
  }

  /// [Uri.queryParametersAll] of [query], with the same errors, where each value is first checked as written. A
  /// redirect put into the query without escaping keeps its own escapes, which decoding would turn into delimiters
  /// (`next=/cb?token=a%26b` holds the token `a&b`): its parameters are redacted or dropped before decoding, where no
  /// raw `&` or `#` can end them, and the decoded value is checked again later. Before decoding, an escaped `/`, `?`,
  /// `#` or space in a password also still lies inside its user information: a value is decoded without it, and a key
  /// holding it, or user information that runs from a key into its value, is added to [keysWithUserInfo]: one that
  /// [RetrecUrlUserInfoSanitizerService.withoutSplitQueryUserInfo] finds starting in a key, also with escapes, or one
  /// that [RetrecUrlUserInfoSanitizerService.hasAmbiguousLogin] reads in a key. An entry that
  /// `withoutSplitQueryUserInfo` joined across a value is left out once its escapes are decoded.
  /// A query without an `@` in any spelling ([RetrecUrlUserInfoSanitizerService.hasAtOrSplitEscape]) holds no user
  /// information and skips that scan. Null for a query with a split escape
  /// ([RetrecUrlUserInfoSanitizerService.hasSplitEscape]), whose delimiters these checks cannot see.
  Map<String, List<String>>? _queryParameters(String query, Set<String> keysWithUserInfo) {
    final omitted = <int>[];
    final logins = <int>[];
    var joined = query;
    if (RetrecUrlUserInfoSanitizerService.hasAtOrSplitEscape(query)) {
      if (RetrecUrlUserInfoSanitizerService.hasSplitEscape(query)) return null;
      final stripped = RetrecUrlUserInfoSanitizerService.withoutSplitQueryUserInfo(query, omitted, logins);
      joined = stripped.query;
      if (stripped.truncated) _truncated = true;
    }
    final result = <String, List<String>>{};
    var nextOmitted = 0;
    var nextLogin = 0;
    var start = 0;
    while (start <= joined.length) {
      var end = joined.indexOf('&', start);
      if (end < 0) end = joined.length;
      if (end > start) {
        final equals = RetrecDefaultRedactionRules.findCodeUnit(joined, 0x3D, start, end);
        final rawKey = joined.substring(start, equals);
        final key = Uri.decodeQueryComponent(rawKey);
        final rawValue = equals < end ? joined.substring(equals + 1, end) : '';
        // Decoded as written first, so an escape that is not UTF-8 fails the query also where the check removes it.
        final value = Uri.decodeQueryComponent(rawValue);
        final isOmitted = nextOmitted < omitted.length && omitted[nextOmitted] <= end;
        while (nextOmitted < omitted.length && omitted[nextOmitted] <= end) {
          nextOmitted++;
        }
        // User information whose '//' lies in the key: the key holds it, or it runs into the value.
        var hasKeyLogin = false;
        while (nextLogin < logins.length && logins[nextLogin] <= end) {
          if (logins[nextLogin] <= equals) hasKeyLogin = true;
          nextLogin++;
        }
        if (!isOmitted) {
          if (hasKeyLogin || RetrecUrlUserInfoSanitizerService.hasAmbiguousLogin(rawKey)) keysWithUserInfo.add(key);
          // The check strips user information from the value and only removes text at ASCII delimiters, so its
          // result keeps every escape whole.
          final checked = _redactor.redactLiteral(rawValue, query: true);
          final decoded = checked == rawValue ? value : Uri.decodeQueryComponent(checked);
          result.putIfAbsent(key, () => <String>[]).add(_redactor.unambiguous(rawValue, decoded));
        }
      }
      start = end + 1;
    }
    return result;
  }

  RetrecApiMetadata _result(Map<String, _MetadataEntry> entries) {
    final values = <String, List<String>>{for (final entry in entries.values) entry.name: entry.values};
    return RetrecApiMetadata(values, _truncated);
  }

  /// Adds [value] to the entry stored under [key], or [name] when [key] is null. A new entry is recorded as [name].
  bool _add(
    Map<String, _MetadataEntry> entries,
    String name,
    String value, {
    String? key,
    bool query = false,
    required bool redact,
  }) {
    final entryKey = key ?? name;
    final existing = entries[entryKey];
    if (existing != null) return _addValue(existing, value, query: query);
    final isFull = entries.length == RetrecDefaultRedactionRules.maxEntries || _remaining == 0;
    if (isFull) {
      _truncated = true;
      return false;
    }
    final entry = _MetadataEntry(_text(name), redact);
    entries[entryKey] = entry;
    if (_remaining == 0) {
      _truncated = true;
      return false;
    }
    entry.values.add(
      _text(redact ? RetrecDefaultRedactionRules.redactedValue : _redactor.sanitize(value, query: query)),
    );
    return true;
  }

  bool _addValue(_MetadataEntry entry, String value, {required bool query}) {
    if (entry.isRedacted) return true;
    final isFull = entry.values.length == RetrecDefaultRedactionRules.maxValues;
    if (isFull) {
      _truncated = true;
      return true;
    }
    if (_remaining == 0) {
      _truncated = true;
      return false;
    }
    entry.values.add(_text(_redactor.sanitize(value, query: query)));
    return true;
  }

  String _text(String value) {
    var count = value.length;
    if (_remaining < count) count = _remaining;
    if (RetrecDefaultRedactionRules.maxFieldSize < count) count = RetrecDefaultRedactionRules.maxFieldSize;
    final isTruncated = count < value.length;
    if (isTruncated) _truncated = true;
    _remaining -= count;
    return RetrecDefaultRedactionRules.safePrefix(value, count);
  }
}

final class _MetadataEntry {
  _MetadataEntry(this.name, this.isRedacted);

  final String name;
  final bool isRedacted;
  final List<String> values = <String>[];
}
