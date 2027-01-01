import 'package:ft_engage_core/src/error_report.dart';
import 'package:test/test.dart';

void main() {
  test('a long message travels in parts and stays masked', () {
    final text =
        'The key was used twice because of card 4111111111111111. ' * 9;
    final props = ErrorReport.from(StateError(text), null).props;
    final parts = [
      for (final k in ['message', 'message_2', 'message_3'])
        ?props[k] as String?,
    ];
    expect(parts.length, 3);
    expect(parts.every((p) => p.length <= 256), isTrue);
    expect(parts.join(' '), contains('because of card ••••'));
    expect(parts.join(' '), isNot(contains('4111')));
    expect(
      ErrorReport.from(StateError('short'), null).props['message_2'],
      isNull,
    );
  });
}
