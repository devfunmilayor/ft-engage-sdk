/// Money an event earned, kept apart from the event's properties so the
/// platform can total it without ever reading free text.
///
/// [amountMinor] is the smallest unit of the currency (kobo for NGN, cents for
/// USD). [currency] is the three letter ISO code in capitals.
class Revenue {
  const Revenue(this.amountMinor, this.currency);

  final int amountMinor;
  final String currency;

  void validate() {
    if (amountMinor < 0 || amountMinor > 1000000000000) {
      throw ArgumentError.value(
        amountMinor,
        'amountMinor',
        'must be a whole number between 0 and 1,000,000,000,000',
      );
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw ArgumentError.value(
        currency,
        'currency',
        'must be a three letter ISO code in capitals, such as NGN',
      );
    }
  }

  Map<String, Object> toJson() => {'amount': amountMinor, 'currency': currency};
}
