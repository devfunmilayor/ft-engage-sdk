import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(
          File('../contracts/fixtures/valid/$name.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

class MessengerServer implements ChatHttp {
  final requests = <String>[];
  final bodies = <String, Map<String, dynamic>>{};
  final replies = <String, (int, Object)>{};
  bool down = false;

  MessengerServer() {
    final session = fixture('chatsession-messenger');
    session['expiresAt'] = DateTime.now()
        .add(const Duration(hours: 1))
        .toIso8601String();
    replies.addAll({
      'POST /v1/chat/session': (200, session),
      'GET /v1/chat/state': (200, fixture('chatstate-quiet')),
      'GET /v1/chat/history': (200, fixture('chathistory-page')),
      'GET /v1/chat/calls': (200, fixture('chatcalls-page')),
      'GET /v1/chat/inbox': (200, fixture('chatinbox-page')),
      'GET /v1/chat/messages': (
        200,
        {
          'conversation': (session['conversations'] as List).first,
          'messages': <Object>[],
          'more': false,
        },
      ),
    });
  }

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    if (down) throw const SocketException('down');
    final key = '$method ${url.path}';
    requests.add(url.query.isEmpty ? key : '$key?${url.query}');
    if (body != null) bodies[key] = jsonDecode(body) as Map<String, dynamic>;
    final (status, reply) = replies[key] ?? (200, <String, Object>{});
    return (status, jsonEncode(reply));
  }

  @override
  Future<int> put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async => 200;
}

class FakeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  FakeChannel() {
    _out.stream.listen((raw) {
      final m = jsonDecode(raw as String) as Map<String, dynamic>;
      sent.add(m);
      if (m['type'] == 'connection_init') push({'type': 'connection_ack'});
      final query = (m['payload'] as Map?)?['query'] as String?;
      if (query != null && query.startsWith('mutation')) {
        push({
          'id': m['id'],
          'type': 'next',
          'payload': {
            'data': {'sendCallSignal': true},
          },
        });
      }
    });
  }

  final sent = <Map<String, dynamic>>[];
  final _in = StreamController<dynamic>();
  final _out = StreamController<dynamic>();

  void push(Map<String, Object?> m) => _in.add(jsonEncode(m));

  void event(String field, Map<String, Object?> data) {
    final sub = sent.lastWhere(
      (m) => '${(m['payload'] as Map?)?['query']}'.contains(field),
    );
    push({
      'id': sub['id'],
      'type': 'next',
      'payload': {
        'data': {field: data},
      },
    });
  }

  List<String> get signals => [
    for (final m in sent)
      if ('${(m['payload'] as Map?)?['query']}'.contains('sendCallSignal'))
        ((m['payload'] as Map)['variables'] as Map)['k'] as String,
  ];

  @override
  Stream<dynamic> get stream => _in.stream;

  @override
  WebSocketSink get sink => _Sink(_out.sink);

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> get ready => Future.value();
}

class _Sink implements WebSocketSink {
  _Sink(this._sink);
  final StreamSink<dynamic> _sink;

  @override
  void add(dynamic data) => _sink.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => _sink.addStream(stream);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  Future<void> get done => _sink.done;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

Future<FtEngageChat> startChat(MessengerServer server, KeyValueStore store) =>
    FtEngageChat.start(
      chatKey: 'ck_test_key',
      endpoint: 'https://api.example.com',
      store: store,
      http: server,
    );
