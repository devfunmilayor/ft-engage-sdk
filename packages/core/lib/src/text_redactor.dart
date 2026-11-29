final _email = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
final _money = RegExp(
  r'(?:[₦$€£¥₵]|\b(?:NGN|USD|EUR|GBP|GHS|KES|ZAR)\b)\s?\d[\d,.]*(?:\s\d[\d,.]*)*',
  caseSensitive: false,
);
final _moneyDigits = RegExp(r'\d[\d,.\s]*');
final _digits = RegExp(r'\d(?:[\d\s,.\-/]*\d)?');
final _space = RegExp(r'\s+');
final _anyDigit = RegExp(r'\d');

/// Masks what should never leave the device in screen text: email
/// addresses, amounts of money and any run of four or more digits (account
/// and card numbers, phone numbers, codes). Short numbers such as "Step 2 of
/// 3" stay readable. Returns `null` for blank text.
String? redactText(String value, {int max = 120}) {
  final trimmed = value.replaceAll(_space, ' ').trim();
  if (trimmed.isEmpty) return null;
  final masked = trimmed
      .replaceAll(_email, '•••@•••')
      .replaceAllMapped(
        _money,
        (m) => m.group(0)!.replaceFirst(_moneyDigits, '•••'),
      )
      .replaceAllMapped(_digits, (m) {
        final run = m.group(0)!;
        return _anyDigit.allMatches(run).length >= 4
            ? run.replaceAll(_anyDigit, '•')
            : run;
      });
  final runes = masked.runes.toList();
  return runes.length <= max ? masked : String.fromCharCodes(runes.take(max));
}
