import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_calls/ft_engage_calls.dart';
import 'package:stream_channel/stream_channel.dart';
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
    'one socket carries call signals both ways and closes when nothing is left',
    () async {
      final ch = _Channel();
      final link = LiveLink(
        Uri.parse('wss://live.test'),
        'pk_test_x',
        'inst_1',
        connect: (_) => ch,
      );
      final got = <Map<String, dynamic>>[];
      final stop = link.subscribe(
        'subscription { callSignals(callId: "k1") { kind data } }',
        {'c': 'k1'},
        got.add,
      );
      await pumpEventQueue();
      expect(ch.fromClient.first['payload'], {
        'authorization': 'Bearer pk_test_x',
        'installId': 'inst_1',
      });
      final subId = ch.fromClient[1]['id'];
      final sending = link.request('mutation { sendCallSignal }', {});
      await pumpEventQueue();
      final reqId = ch.fromClient[2]['id'];
      ch.toClient.add(
        jsonEncode({
          'id': reqId,
          'type': 'next',
          'payload': {
            'data': {'sendCallSignal': true},
          },
        }),
      );
      expect(await sending, {'sendCallSignal': true});
      ch.toClient.add(
        jsonEncode({
          'id': subId,
          'type': 'next',
          'payload': {
            'data': {
              'callSignals': {'kind': 'answer', 'data': '{}'},
            },
          },
        }),
      );
      await pumpEventQueue();
      expect(got.single['callSignals']['kind'], 'answer');
      expect(ch.closed, isFalse);
      stop();
      expect(ch.closed, isTrue);
    },
  );
}
