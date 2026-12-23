import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

List<String> covered(String text) => [
  for (final (a, b) in sensitiveSpans(text)) text.substring(a, b),
];

void main() {
  test('identity, account, card, phone and email are covered', () {
    expect(covered('BVN 22345678901'), ['22345678901']);
    expect(covered('SSN 123-45-6789'), ['123-45-6789']);
    expect(covered('Card 4111 1111 1111 1111'), ['4111 1111 1111 1111']);
    expect(covered('Call +234 803 123 4567 today'), ['+234 803 123 4567']);
    expect(covered('Signed in as ada@example.com'), ['ada@example.com']);
  });

  test('amounts, dates and ordinary numbers stay readable', () {
    for (final text in [
      'Balance ₦250,000.00',
      'NGN 1500000',
      'You get 1,250,000.50',
      'Paid on 2026-12-23',
      'Due 23/12/2026',
      'Step 2 of 3',
      'Rate 1580',
    ]) {
      expect(covered(text), isEmpty, reason: text);
    }
  });

  test('fields are judged by what they ask for', () {
    expect(hideField(value: '1234', label: 'Enter your PIN'), isTrue);
    expect(hideField(value: 'x', label: 'Password'), isTrue);
    expect(hideField(value: '9', label: 'BVN'), isTrue);
    expect(hideField(value: '123456', label: ''), isTrue);
    expect(hideField(value: '5000', label: 'Amount'), isFalse);
    expect(hideField(value: 'Ada', label: 'First name'), isFalse);
    expect(hideField(value: 'Lagos', label: 'City'), isFalse);
    expect(hideField(value: 'NG', label: 'Country code'), isFalse);
    expect(secretText('Create your transaction PIN'), isTrue);
    expect(secretText('Send money'), isFalse);
  });
}
