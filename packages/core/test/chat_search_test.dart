import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

ChatMessage _m(String body, {bool deleted = false, String author = 'agent'}) =>
    ChatMessage.fromJson({
      'id': body,
      'seq': 1,
      'author': author,
      'kind': author == 'system' ? 'system' : 'text',
      'body': body,
      'deleted': deleted,
      'at': '2026-12-30T10:00:00.000Z',
    });

void main() {
  test('finds words in what was said, and nothing deleted or system', () {
    final all = [
      _m('Your Transfer is on its way'),
      _m('transfer failed', deleted: true),
      _m('transfer', author: 'system'),
      _m('Thanks'),
    ];
    expect(searchMessages(all, ' transfer ').map((m) => m.id), [
      'Your Transfer is on its way',
    ]);
    expect(searchMessages(all, '  '), all);
    expect(matchRanges('a (b) A (B)', '(b)'), [(2, 5), (8, 11)]);
    expect(matchRanges('abc', ''), isEmpty);
  });
}
