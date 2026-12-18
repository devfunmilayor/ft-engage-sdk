import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_calls/src/hand_signal.dart';

void main() {
  test('raising a hand sends a hand signal and remembers it', () async {
    final sent = <(String, String)>[];
    final hand = HandSignal((k, d) async => sent.add((k, d)));
    await hand.raise(true);
    expect(hand.up, isTrue);
    expect(sent.single, ('hand', '{"on":true}'));
    await hand.raise(false);
    expect(hand.up, isFalse);
    expect(sent.last.$2, '{"on":false}');
  });

  test(
    'the team raising and lowering a hand is heard, junk is ignored',
    () async {
      final hand = HandSignal((k, d) async {});
      final heard = <bool>[];
      hand.team.listen(heard.add);
      hand
        ..heard('{"on":true}')
        ..heard('not json')
        ..heard('{"on":false}');
      await Future<void>.delayed(Duration.zero);
      expect(heard, [true, false]);
      await hand.close();
      hand.heard('{"on":true}');
    },
  );
}
