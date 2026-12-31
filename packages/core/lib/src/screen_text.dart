import 'edge_ai.dart';
import 'screen_words.dart';
import 'text_redactor.dart';

final _space = RegExp(r'\s+');
final _word = RegExp(r"\p{L}[\p{L}\p{M}'’]*", unicode: true);
final _cased = RegExp(r'[\p{Lu}\p{Lt}\p{Lo}]', unicode: true);
final _initial = RegExp(r'^[A-Z]$');
final _ending = RegExp(r"'(s|re|ve|ll|d|t|m)$");
final _digit = RegExp(r'\d');
final _street = RegExp(
  r"\b\d+[a-z]?\b[,./-]?\s*(?:[\p{L}\p{M}'’.-]+[\s,]+){0,4}?"
  r'(?:street|str|st|road|rd|avenue|ave|crescent|boulevard|blvd|expressway|highway)\b',
  caseSensitive: false,
  unicode: true,
);
final _namedPlace = RegExp(
  r"\b\d+[A-Za-z]?\b[,./-]?\s*(?:\p{Lu}[\p{L}\p{M}'’.-]*[\s,]+){1,4}"
  r'(?:Close|CLOSE|Lane|LANE|Drive|DRIVE|Way|WAY|Court|COURT|Estate|ESTATE|Layout|LAYOUT|Place|PLACE|Terrace|TERRACE)\b',
  unicode: true,
);
final _unit = RegExp(
  r'\b(?:p\.?\s?o\.?\s?box|pmb)\s*\d|\b(?:plot|flat|block|house|apartment|apt|suite)\s*\d+[a-z]?\b[,\s]+\p{L}',
  caseSensitive: false,
  unicode: true,
);

/// Whether screen text reads like a street or postal address.
bool looksLikeAddress(String value) {
  final text = value.replaceAll(_space, ' ');
  return _street.hasMatch(text) ||
      _namedPlace.hasMatch(text) ||
      _unit.hasMatch(text);
}

String _cover(String text, bool dated) => text.replaceAllMapped(_word, (m) {
  final word = m[0]!;
  if (!_cased.hasMatch(word) || _initial.hasMatch(word)) return word;
  final base = word
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceFirst(_ending, '');
  if (screenWords.contains(base) || dated && screenMonths.contains(base)) {
    return word;
  }
  return '•' * word.runes.length;
});

/// Text read off a screen, ready to leave the device. An address is dropped
/// whole. Any capitalised word that is not a common interface word is covered,
/// so a person's name on its own never leaves. Then the usual masking of
/// names, emails, money and long numbers applies.
String? screenText(
  String value, {
  int max = 120,
  String Function(String) names = hideNames,
}) {
  if (looksLikeAddress(value)) return '•••';
  final masked = redactText(names(value), max: max);
  return masked == null ? null : _cover(masked, _digit.hasMatch(value));
}
