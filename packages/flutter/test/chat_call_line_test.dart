import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:ft_engage_flutter/src/chat/chat_text.dart';

ChatMessage _line(Map<String, dynamic> meta) => ChatMessage.fromJson({
  'id': 'm1',
  'seq': 4,
  'kind': 'system',
  'author': 'system',
  'body': 'Call · 1:30',
  'at': '2026-12-17T10:00:00Z',
  'meta': {'event': 'call', ...meta},
});

void main() {
  test('a call the customer made reads as theirs, with how long it lasted', () {
    final m = _line({
      'by': 'customer',
      'seconds': 90,
      'callId': 'c1',
      'callStatus': 'ended',
    });
    expect(m.meta?.callId, 'c1');
    expect(systemText(m), 'You called · 1:30');
  });

  test('a call from support reads as support, and a missed one says so', () {
    expect(
      systemText(_line({'by': 'agent', 'seconds': 45, 'callStatus': 'ended'})),
      'Support called · 0:45',
    );
    expect(
      systemText(_line({'by': 'agent', 'callStatus': 'missed'})),
      'Missed call from support',
    );
    expect(
      systemText(_line({'by': 'customer', 'callStatus': 'missed'})),
      'Call not answered',
    );
  });

  test('older apps that do not know the event still show the server text', () {
    final m = ChatMessage.fromJson({
      'id': 'm2',
      'seq': 5,
      'kind': 'system',
      'author': 'system',
      'body': 'Call · 2:00',
      'at': '2026-12-17T10:00:00Z',
      'meta': {'event': 'something_new'},
    });
    expect(systemText(m), 'Call · 2:00');
  });

  test('the call card reads from the customer side', () {
    String title(String status, String by, [String? reason]) => callCardTitle(
      _line({'by': by, 'callStatus': status, 'callReason': ?reason}).meta,
    );
    expect(title('ended', 'agent', 'completed'), 'Voice call');
    expect(title('missed', 'agent', 'no_answer'), 'Missed call');
    expect(title('missed', 'customer', 'no_answer'), 'Call not answered');
    expect(title('missed', 'customer', 'cancelled'), 'Call cancelled');
    expect(title('missed', 'agent', 'declined'), 'Call declined');
    expect(
      callCardMissed(
        _line({
          'by': 'agent',
          'callStatus': 'missed',
          'callReason': 'declined',
        }).meta,
      ),
      isFalse,
    );
  });
}
