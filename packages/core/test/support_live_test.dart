import 'dart:async';
import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Channel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  final toClient = StreamController<dynamic>();
  final fromClient = <Map<String, dynamic>>[];
  bool closed = false;
  late final _sink = _Sink(this);
  @override
  Stream<dynamic> get stream => toClient.stream;
  @override
  WebSocketSink get sink => _sink;
  @override
  Future<void> get ready => Future.value();
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

class _Sink implements WebSocketSink {
  _Sink(this.c);
  final _Channel c;
  @override
  void add(dynamic data) {
    final m = jsonDecode(data as String) as Map<String, dynamic>;
    c.fromClient.add(m);
    if (m['type'] == 'connection_init') {
      c.toClient.add(jsonEncode({'type': 'connection_ack'}));
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async =>
      c.closed = true;
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) async {}
  @override
  Future<void> get done => Future.value();
}

void main() {
  test(
    'the live chat connects with the public key and install id, pushes changes, and closes when left',
    () async {
      final ch = _Channel();
      final pushes = <SupportChat?>[];
      final sub = liveSupportChat(
        url: Uri.parse('wss://live.test/v1/graphql/ws'),
        publicKey: 'pk_test_x',
        installId: 'inst_1',
        connect: (_) => ch,
      ).listen(pushes.add);
      await pumpEventQueue();
      expect(ch.fromClient.first['payload'], {
        'authorization': 'Bearer pk_test_x',
        'installId': 'inst_1',
      });
      expect(ch.fromClient[1]['payload']['query'], contains('myChat'));
      ch.toClient.add(
        jsonEncode({
          'id': '1',
          'type': 'next',
          'payload': {
            'data': {'myChat': null},
          },
        }),
      );
      ch.toClient.add(
        jsonEncode({
          'id': '1',
          'type': 'next',
          'payload': {
            'data': {
              'myChat': {
                'id': 'c1',
                'status': 'assigned',
                'messages': [
                  {
                    'id': 'm1',
                    'author': 'agent',
                    'body': 'Hi, I am Tolu.',
                    'at': '2026-12-08T10:00:00Z',
                  },
                ],
              },
            },
          },
        }),
      );
      await pumpEventQueue();
      expect(pushes.first, isNull);
      expect(pushes.last!.withPerson, isTrue);
      expect(pushes.last!.messages.single.body, 'Hi, I am Tolu.');
      await sub.cancel();
      expect(ch.closed, isTrue);
    },
  );
}
