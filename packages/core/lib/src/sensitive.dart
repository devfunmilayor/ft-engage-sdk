/// What counts as sensitive on a recorded screen. Everything else is shown as
/// it was, so these rules are deliberately about secrets and identity only:
/// passwords, PINs, one-time codes, card, account and identity numbers (BVN,
/// NIN, SSN, SIN, passport), email addresses and phone numbers.
library;

final _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
final _run = RegExp(r'\+?\(?\d(?:(?:[\d ()\-/.]|,(?=\d{3}))*\d)?');
final _between = RegExp(r'\s+(?:[-–]\s+)?');
final _grouped = RegExp(r'^(?:\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+\.\d{1,2})$');
final _clock = RegExp(r'^\d{1,2}$');
final _date = RegExp(
  r'^(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4})$',
);
final _money = RegExp(
  r'(?:[₦$€£¥₵]|\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\b)\s?$',
  caseSensitive: false,
);
final _amount = RegExp(r'^\d{1,3}(?:,\d{3})+(?:\.\d+)?$|^\d+\.\d{1,2}$');
final _ssn = RegExp(r'^\d{3}[- ]\d{2}[- ]\d{4}$');
final _digit = RegExp(r'\d');

final _label = RegExp(
  r'pass\s?(?:word|code|phrase)|\bpin\b|\botp\b|one.?time|'
  r'(?:verification|security|auth\w*|sms|reset|confirm\w*)\s?code|\bcode sent|'
  r'\bcvv\b|\bcvc\b|card\s?(?:number|no\b)|expiry|expiration|'
  r'account\s?(?:number|no\b)|\biban\b|routing|sort code|'
  r'\bbvn\b|\bnin\b|\bssn\b|social\s(?:security|insurance)|\bsin\b|'
  r'national\s?(?:id|identity|insurance)|identi(?:ty|fication)\s?(?:number|no\b)|'
  r'\bid\s?(?:number|no\b)|passport|licen[cs]e\s?(?:number|no\b)|'
  r'\btax\s?id|\btin\b|voter|date of birth|\bdob\b|secret|'
  r'e-?mail|phone|mobile\s?(?:number|no\b)',
  caseSensitive: false,
);

final _secretScreen = RegExp(
  r'\bpin\b|passcode|password|\botp\b|one.?time|\bcvv\b|verification code',
  caseSensitive: false,
);

/// A run that is only dates, the hour after a date, and grouped amounts.
bool _harmless(String run) {
  final parts = run.split(_between);
  if (parts.length < 2) return false;
  for (var i = 0; i < parts.length; i++) {
    final hour = i > 0 && _date.hasMatch(parts[i - 1]);
    if (_date.hasMatch(parts[i]) || _grouped.hasMatch(parts[i])) continue;
    if (hour && _clock.hasMatch(parts[i])) continue;
    return false;
  }
  return true;
}

/// The parts of [text] to cover, as start and end offsets. Amounts of money,
/// dates and short numbers stay readable.
List<(int, int)> sensitiveSpans(String text) {
  final spans = <(int, int)>[
    for (final m in _email.allMatches(text)) (m.start, m.end),
  ];
  for (final m in _run.allMatches(text)) {
    final run = m.group(0)!;
    final digits = _digit.allMatches(run).length;
    if (_ssn.hasMatch(run)) {
      spans.add((m.start, m.end));
      continue;
    }
    if (digits < 6 || _date.hasMatch(run) || _amount.hasMatch(run)) continue;
    if (_harmless(run) || _money.hasMatch(text.substring(0, m.start))) continue;
    spans.add((m.start, m.end));
  }
  return spans;
}

/// Whether a field or heading with these words asks for something sensitive.
bool sensitiveLabel(String label) => _label.hasMatch(label);

/// Whether the screen asks for a secret. Single digits are covered there, for
/// PIN boxes, and tap positions are not recorded, so a keypad gives nothing away.
bool secretText(String text) => _secretScreen.hasMatch(text);

final _secretEntry = RegExp(
  r'pass\s?(?:word|code|phrase)|\bpin\b|\botp\b|one.?time|'
  r'(?:verification|security|auth\w*|sms|reset|confirm\w*)\s?code|\bcvv\b|\bcvc\b',
  caseSensitive: false,
);

/// Whether a field with these words takes a secret that is typed: a password,
/// PIN or one-time code. Touches on it are kept as the whole field only.
bool secretEntry(String label) => _secretEntry.hasMatch(label);

/// Whether a text field's value must be covered. A field with no label that
/// holds only digits is covered, because it cannot be told apart from a code.
bool hideField({
  required String value,
  required String label,
  bool obscured = false,
  bool secretKind = false,
}) {
  if (obscured || secretKind || sensitiveLabel(label)) return true;
  if (sensitiveSpans(value).isNotEmpty) return true;
  final bare = value.replaceAll(' ', '');
  return label.trim().isEmpty && RegExp(r'^\d{3,}$').hasMatch(bare);
}
